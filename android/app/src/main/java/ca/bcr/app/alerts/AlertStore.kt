package ca.bcr.app.alerts

import ca.bcr.app.account.AccountState
import ca.bcr.app.account.AccountStore
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.BcrJson
import ca.bcr.app.data.Failure
import ca.bcr.app.data.Items
import ca.bcr.app.data.SecretStore
import ca.bcr.app.design.Format
import ca.bcr.app.home.Announcement
import ca.bcr.app.journal.JournalHome
import ca.bcr.app.players.AppearancePage
import ca.bcr.app.players.Pool
import ca.bcr.app.players.Position
import ca.bcr.app.players.profile
import ca.bcr.app.rankings.Board
import ca.bcr.app.rankings.RankingsPage
import ca.bcr.app.reels.Clip
import ca.bcr.app.reels.ClipsReply
import ca.bcr.app.widgets.SummaryStore
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive

/** Affichage et relevé périodique confiés au téléphone. */
internal interface AlertDevice {
    /** Faux si la personne a coupé les notifications de BCR. */
    fun allowed(): Boolean

    /** Refusé par la personne, et non simplement jamais demandé. */
    fun blocked(): Boolean
    /** La demande du téléphone vient de recevoir sa réponse. */
    fun answered()
    fun post(notice: Notice)
    fun cancel(topic: Topic)

    /** Le relevé périodique n’existe que s’il sert à quelque chose. */
    fun schedule(needed: Boolean)

    /** Langue de l’app, « fr » ou « en ». Le serveur sert les annonces dans une seule langue. */
    fun language(): String

    object None : AlertDevice {
        override fun allowed() = false
        override fun blocked() = false
        override fun answered() = Unit
        override fun post(notice: Notice) = Unit
        override fun cancel(topic: Topic) = Unit
        override fun schedule(needed: Boolean) = Unit
        override fun language() = "fr"
    }
}

internal data class AlertState(
    /** Compte ou « guest », vide tant que rien n’est lu. */
    val owner: String? = null,
    val alerts: Alerts = Alerts(),
) {
    val board: Board get() = alerts.board ?: Board.OM
}

/**
 * Alertes locales. L’app compare ce qu’elle lit à ce qu’elle a déjà vu : aucun jeton d’envoi, aucun
 * identifiant de l’appareil ne part vers BCR.
 */
internal class AlertStore(
    private val client: BcrClient,
    private val account: AccountStore,
    private val secrets: SecretStore,
    private val summary: SummaryStore,
    private val device: AlertDevice,
    private val scope: CoroutineScope,
    private val now: () -> Long,
    private val disk: CoroutineDispatcher,
) {
    private val current = MutableStateFlow(AlertState())
    val state = current.asStateFlow()

    private val wanted = MutableStateFlow<Target?>(null)
    /** Écran demandé depuis l’extérieur, gardé jusqu’à ce que l’app puisse l’ouvrir. */
    val target = wanted.asStateFlow()

    /** Un seul relevé ou changement à la fois : deux passages ne peuvent pas annoncer la même nouveauté. */
    private val turn = Mutex()
    /** Relevé en cours, abandonné dès que le compte change ou s’efface. */
    @Volatile private var running: Job? = null

    init {
        scope.launch {
            account.state.map { it.owner }.distinctUntilChanged().collect { owner ->
                // Le lancement n’est pas un changement de compte : les alertes affichées restent.
                val left = current.value.owner.let { it != null && it != owner }
                if (left) {
                    running?.cancel()
                    Topic.entries.forEach(device::cancel)
                }
                turn.withLock {
                    if (owner != null) load(owner)
                    else if (left) {
                        current.value = AlertState()
                        schedule()
                    }
                }
            }
        }
    }

    fun open(target: Target?) {
        wanted.value = target
    }

    fun set(topic: Topic, on: Boolean, board: Board? = null) = change { alerts ->
        if (!on) device.cancel(topic)
        alerts.with(topic, on).let { if (topic == Topic.Leader && it.board == null) it.copy(board = board) else it }
    }

    fun choose(board: Board) = change { alerts ->
        device.cancel(Topic.Leader)
        alerts.copy(board = board, leader = null)
    }

    private fun change(edit: (Alerts) -> Alerts) {
        // Un relevé en cours ne fait pas attendre l’interrupteur : celui-ci en relance un complet.
        running?.cancel()
        // Lancé sur place : deux touchers rapides s’appliquent dans l’ordre.
        scope.launch(start = CoroutineStart.UNDISPATCHED) {
            alone {
                val owner = current.value.owner ?: return@alone
                withContext(NonCancellable) { keep(owner, edit(current.value.alerts)) }
                schedule()
                // Le point de départ se prend tout de suite, pas au prochain relevé.
                read(owner)
            }
        }
    }

    /** Au retour dans l’app, seulement si le téléphone n’a pas laissé passer les relevés périodiques. */
    fun opened() {
        scope.launch { check(Every) }
    }

    /** Relevé périodique, ou de rattrapage si le dernier a au moins [age]. */
    suspend fun check(age: Long) = alone {
        val owner = account.state.value.owner ?: return@alone
        if (current.value.owner != owner) load(owner)
        val last = current.value.alerts.checkedAt
        // Un widget qu’on vient de poser n’attend pas le prochain passage.
        val empty = account.state.value.signedIn && summary.placed() && summary.read() == null
        if (last != null && now() - last in 0 until age && !empty) return@alone
        read(owner)
    }

    private suspend fun alone(block: suspend () -> Unit) = turn.withLock {
        try {
            coroutineScope {
                running = coroutineContext.job
                block()
            }
        } catch (_: CancellationException) {
            // Le compte a changé pendant le relevé. L’arrêt de l’appelant, lui, se propage.
            currentCoroutineContext().ensureActive()
        } finally {
            running = null
        }
    }

    /** Efface les choix et les repères d’un compte, ou de l’invité si [user] est nul. */
    suspend fun erase(user: String?) {
        running?.cancel()
        turn.withLock { forget(user ?: Guest) }
    }

    private suspend fun forget(owner: String) {
        Topic.entries.forEach(device::cancel)
        current.update { if (it.owner == owner) it.copy(alerts = Alerts()) else it }
        withContext(disk) { secrets.delete(name(owner)) }
        schedule()
    }

    /** Un relevé vérifie aussi qu’il sert encore : le dernier widget a pu être retiré. */
    fun schedule() = device.schedule(current.value.alerts.enabled.isNotEmpty() || (account.state.value.signedIn && summary.placed()))

    private suspend fun read(owner: String) {
        val alerts = current.value.alerts
        val quiet = Alerts.quiet(now())
        val able = alerts.enabled.isNotEmpty() && device.allowed()
        // La nuit, seul un thème jamais relevé prend son point de départ : il n’annoncera rien.
        val topics = if (able) alerts.enabled.filter { !quiet || !alerts.started(it) }.toSet() else emptySet()
        val widgets = summary.placed() && !quiet
        if (topics.isEmpty() && !widgets) return
        if (account.state.value.signedIn && account.state.value.me == null) account.refresh()
        val own = account.state.value.ownProfile
        if (own != null && (widgets || Topic.Progress in topics)) attempt { readPlaces(owner, own, widgets, Topic.Progress in topics) }
        if (Topic.Leader in topics) attempt { readLeader(owner) }
        if (Topic.Video in topics) attempt { readVideos(owner, own) }
        if (Topic.News in topics) {
            // Le Journal passe en dernier : les deux partagent la même alerte.
            attempt { readNews(owner) }
            attempt { readJournal(owner, own) }
        }
        keep(owner, current.value.alerts.copy(checkedAt = now()))
    }

    /** Un thème illisible n’empêche pas les autres. Son repère ne bouge pas. */
    private suspend fun attempt(block: suspend () -> Unit) = try { block() } catch (_: Failure) {}

    private suspend fun readPlaces(owner: String, own: String, widgets: Boolean, progress: Boolean) {
        val position = client.call("bcr_ranking_position_v1", Position.serializer(), mapOf("p_player" to JsonPrimitive(own)))
        if (widgets) summary.publish(client.profile(own), position)
        if (!progress) return
        val (next, better) = current.value.alerts.climb(own, Pool.entries.mapNotNull(position::place))
        tell(owner, next) { better?.let { Notice.Climb(firstName(own), it) } }
    }

    private suspend fun readLeader(owner: String) {
        val board = current.value.board
        val first = client.call(
            "bcr_rankings_v1", RankingsPage.serializer(),
            mapOf(
                "p_board" to JsonPrimitive(board.name), "p_scope" to JsonPrimitive("canada"), "p_area" to JsonNull,
                "p_age" to JsonNull, "p_limit" to JsonPrimitive(1), "p_offset" to JsonPrimitive(0), "p_snapshot" to JsonNull,
            ),
        ).items.firstOrNull()?.takeIf { it.rank == 1 } ?: return
        val (next, changed) = current.value.alerts.leads(first.id)
        tell(owner, next) { if (changed) Notice.Leader(board, first.rating) else null }
    }

    private suspend fun readVideos(owner: String, own: String?) {
        val ids = client.call("bcr_highlights_v1", ClipsReply.serializer(), mapOf("p_limit" to JsonPrimitive(4)))
            .items.filter(Clip::usable).map { it.id }
        val (next, new) = current.value.alerts.sawVideos(ids)
        tell(owner, next) { new?.let { Notice.Video(firstName(own), it) } }
    }

    private suspend fun readNews(owner: String) {
        val ids = client.call(
            "bcr_home_announcements_v1", Items.serializer(Announcement.serializer()), mapOf("p_locale" to JsonPrimitive(device.language())),
        ).items.filter(Announcement::here).sortedByDescending { it.startsAt.orEmpty() }.map { it.id }
        val (next, new) = current.value.alerts.sawNews(ids)
        tell(owner, next) { new?.let(Notice::News) }
    }

    private suspend fun readJournal(owner: String, own: String?) {
        val latest = client.call("bcr_journal_home_v1", JournalHome.serializer()).latest
        val (next, month) = current.value.alerts.sawJournal(latest)
        if (month == null || latest == null) return tell(owner, next) { null }
        val featured = own != null && try {
            client.call("bcr_journal_player_v1", AppearancePage.serializer(), mapOf("p_player" to JsonPrimitive(own))).items.any { it.month == month }
        } catch (_: Failure) {
            false
        }
        tell(owner, next) { Notice.Journal(if (featured) firstName(own) else "", month, latest, featured) }
    }

    /** Le repère est gardé avant l’affichage : une app arrêtée entre les deux n’annonce jamais deux fois. */
    private suspend fun tell(owner: String, next: Alerts, notice: suspend () -> Notice?) {
        val text = notice()
        // Repère incomplet la nuit : la nouveauté reste à annoncer le matin.
        if (text != null && Alerts.quiet(now())) return
        // Le compte a pu être quitté pendant la lecture.
        if (keep(owner, next) && text != null && account.state.value.owner == owner) device.post(text)
    }

    /** Lu seulement quand une alerte part. Sans réponse, elle part sans prénom. */
    private suspend fun firstName(own: String?): String = try {
        own?.let { Format.name(client.profile(it).name).first }.orEmpty()
    } catch (_: Failure) {
        ""
    }

    private suspend fun load(owner: String) {
        val saved = withContext(disk) {
            secrets.read(name(owner))?.let {
                try { BcrJson.decodeFromString(Alerts.serializer(), it) } catch (_: IllegalArgumentException) { null }
            }
        }
        current.value = AlertState(owner, saved ?: Alerts())
        schedule()
    }

    /** Sans rangement, rien ne change à l’écran et rien n’est annoncé. */
    private suspend fun keep(owner: String, alerts: Alerts): Boolean {
        if (current.value.owner != owner) return false
        try {
            withContext(disk) { secrets.write(name(owner), BcrJson.encodeToString(Alerts.serializer(), alerts)) }
        } catch (_: Failure.Storage) {
            return false
        }
        current.update { if (it.owner == owner) it.copy(alerts = alerts) else it }
        return true
    }

    private fun name(owner: String) = "alerts.$owner"

    private val AccountState.owner: String? get() = entry?.let { user ?: Guest }

    companion object {
        /** Quelques relevés par jour suffisent : les classements changent une fois par semaine. */
        const val Every = 3 * 60 * 60_000L
        private const val Guest = "guest"
    }
}
