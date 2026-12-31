package ca.bcr.app.analyst

import ca.bcr.app.account.AccountState
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.BcrJson
import ca.bcr.app.data.Failure
import ca.bcr.app.data.SecretStore
import ca.bcr.app.shop.Rights
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive

/** Ce qui empêche une analyse d’aboutir. Aucun de ces cas ne coûte d’analyse. */
internal enum class Trouble { Account, Used, Unavailable, Storage, Unreadable, Insufficient, ShuttleLost, Unsupported }

internal class AnalystFailure(val trouble: Trouble) : Exception(trouble.name)

private val Rights.endless get() = unlimited || coach
private val Rights.included get() = endless || (member && plan == "monthly" && remaining > 0)
internal val Rights.canAnalyze: Boolean get() = included || free || credits > 0

/** Ce que l’app annonce avant le débit. Une analyse payée à l’unité n’est jamais prise sans ce mot. */
internal val Rights.source: String get() = if (included) "included" else if (free) "trial" else "credit"

/** Vrai si le rapport est trop incomplet pour être débité sans le dire. */
internal fun AnalystReport.needsConfirmation(rights: Rights): Boolean {
    if (rights.endless || shuttle == null) return false
    return shuttle.limited || RallyHighlights(shuttle, false).needsPreview(duration)
}

internal data class AnalystState(
    val rights: Rights? = null,
    /** Du plus récent au plus ancien. */
    val reports: List<AnalystReport> = emptyList(),
    /** Rapport calculé dont le débit n’a pas encore de réponse. */
    val pending: AnalystReport? = null,
    val busy: Boolean = false,
    val trouble: Trouble? = null,
)

/**
 * Droits et rapports de l’Analyste. Le serveur seul décide du débit et ne reçoit que l’identifiant du
 * rapport. Les rapports restent sur l’appareil, chiffrés, un rangement par compte.
 */
internal class AnalystStore(
    private val client: BcrClient,
    private val account: StateFlow<AccountState>,
    private val secrets: SecretStore,
    /** Trajectoires du volant gardées pour un compte. */
    private val tracks: (user: String) -> ShuttleTrack,
    private val scope: CoroutineScope,
    private val disk: CoroutineDispatcher,
) {
    @Serializable
    private data class Archive(val reports: List<AnalystReport> = emptyList(), val pending: AnalystReport? = null)

    /** Vidéo du dernier rapport calculé, pour le relire tout de suite. Jamais écrite sur l’appareil. */
    class Replay(val user: String, val report: String, val uri: String)

    @Volatile var replay: Replay? = null

    private val current = MutableStateFlow(AnalystState())
    val state = current.asStateFlow()

    /** Un seul débit à la fois, et aucune écriture en même temps. */
    private val turn = Mutex()
    private val files = Mutex()

    /** Effacements demandés, pour ne pas réécrire un rapport en cours de débit. */
    private val erased = ConcurrentHashMap<String, Int>()

    init {
        scope.launch {
            account.map { it.user }.distinctUntilChanged().collectLatest {
                current.value = AnalystState()
            }
        }
    }

    /** À l’ouverture de l’écran, au retour dans l’app et pour « Réessayer ». */
    fun load() {
        val before = current.value
        if (account.value.user == null || before.busy) return
        if (current.compareAndSet(before, before.copy(busy = true, trouble = null))) scope.launch {
            work { user ->
                val kept = read(user)
                show(user) { copy(reports = kept.reports, pending = kept.pending) }
                val rights = wallet()
                show(user) { copy(rights = rights) }
            }
        }
    }

    /**
     * Débite puis range un rapport. Il est écrit avant le débit : après une coupure, le même identifiant
     * repart et n’est jamais débité deux fois. Quitter l’écran n’arrête pas un débit commencé.
     * Vrai si le rapport est ouvert.
     */
    suspend fun unlock(user: String, report: AnalystReport, dots: List<ShuttleDot>): Boolean =
        scope.async { debit(user, report, dots) }.await()

    private suspend fun debit(user: String, report: AnalystReport, dots: List<ShuttleDot>): Boolean {
        var opened = false
        show(user) { copy(busy = true, trouble = null) }
        work {
            if (it != user) throw AnalystFailure(Trouble.Account)
            val start = erased[user]
            save(user, start) { copy(pending = report) }
            withContext(disk) { runCatching { tracks(user).save(dots, report.id) } }
            val rights = try {
                wallet("p_report" to report.id, "p_source" to (current.value.rights?.source ?: "included"))
            } catch (failure: Failure.Refused) {
                if (failure.code != "exhausted") throw failure
                save(user, start) { copy(pending = null) }
                withContext(disk) { tracks(user).remove(report.id) }
                val left = wallet()
                show(user) { copy(rights = left) }
                throw AnalystFailure(Trouble.Used)
            }
            save(user, start) { copy(reports = listOf(report) + reports.filter { it.id != report.id }, pending = null) }
            show(user) { copy(rights = rights) }
            opened = true
        }
        return opened && account.value.user == user
    }

    /** Reprend le débit resté sans réponse. */
    suspend fun recover(): AnalystReport? {
        val user = account.value.user ?: return null
        val report = current.value.pending ?: return null
        val dots = track(report.id)
        return report.takeIf { unlock(user, it, dots) }
    }

    fun remove(id: String) {
        val user = account.value.user ?: return
        scope.launch {
            try {
                save(user, erased[user]) { copy(reports = reports.filter { it.id != id }) }
                withContext(disk) { tracks(user).remove(id) }
            } catch (failure: AnalystFailure) {
                show(user) { copy(trouble = failure.trouble) }
            }
        }
    }

    suspend fun track(id: String): List<ShuttleDot> {
        val user = account.value.user ?: return emptyList()
        return withContext(disk) { tracks(user).load(id) }
    }

    suspend fun erase(user: String?) {
        if (user == null) return
        erased.merge(user, 1, Int::plus)
        files.withLock {
            withContext(disk) {
                secrets.delete(name(user))
                tracks(user).erase()
            }
        }
        show(user) { AnalystState(rights) }
    }

    private suspend fun wallet(vararg params: Pair<String, String>): Rights =
        client.call("bcr_analyst_wallet_v1", Rights.serializer(), params.toMap().mapValues { JsonPrimitive(it.value) }, account = true)

    private suspend fun work(block: suspend (String) -> Unit) = turn.withLock {
        val user = account.value.user ?: return@withLock
        try {
            block(user)
        } catch (failure: AnalystFailure) {
            show(user) { copy(trouble = failure.trouble) }
        } catch (failure: Failure) {
            // Une session fermée est déjà annoncée à l’accueil.
            if (!failure.sessionEnded) show(user) { copy(trouble = if (failure is Failure.Storage) Trouble.Storage else Trouble.Unavailable) }
        } finally {
            show(user) { copy(busy = false) }
        }
    }

    private suspend fun save(user: String, start: Int?, change: Archive.() -> Archive) = files.withLock {
        // Effacé depuis le début de l’opération : ne rien réécrire.
        if (erased[user] != start) throw AnalystFailure(Trouble.Account)
        val next = read(user).change()
        try {
            withContext(disk) { secrets.write(name(user), BcrJson.encodeToString(Archive.serializer(), next)) }
        } catch (_: Failure.Storage) {
            throw AnalystFailure(Trouble.Storage)
        }
        show(user) { copy(reports = next.reports, pending = next.pending) }
    }

    private suspend fun read(user: String): Archive = withContext(disk) {
        secrets.read(name(user))?.let {
            try { BcrJson.decodeFromString(Archive.serializer(), it) } catch (_: IllegalArgumentException) { null }
        } ?: Archive()
    }

    /** Une réponse tardive n’écrit jamais dans l’état d’un autre compte. */
    private fun show(user: String, change: AnalystState.() -> AnalystState) =
        current.update { if (account.value.user == user) it.change() else it }

    private fun name(user: String) = "analyst.$user"

    companion object {
        fun id(): String = UUID.randomUUID().toString()

        /** Secondes depuis le 1er janvier 2001, comme dans les rapports de l’iPhone. */
        fun date(milliseconds: Long): Double = milliseconds / 1000.0 - Epoch
        fun milliseconds(date: Double): Long = ((date + Epoch) * 1000).toLong()
        private const val Epoch = 978_307_200.0
    }
}
