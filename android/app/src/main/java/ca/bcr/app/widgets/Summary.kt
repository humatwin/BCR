package ca.bcr.app.widgets

import ca.bcr.app.account.AccountState
import ca.bcr.app.data.BcrJson
import ca.bcr.app.data.Failure
import ca.bcr.app.data.SecretStore
import ca.bcr.app.players.Pool
import ca.bcr.app.players.Position
import ca.bcr.app.players.Profile
import ca.bcr.app.rankings.Board
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable

/** Dernier classement connu du titulaire, seul contenu des widgets. Jamais le numéro de membre ni le nom. */
@Serializable
internal data class Summary(
    val player: String,
    val updated: Long,
    val bcr: List<Row>,
    val national: List<Row>,
) {
    /** Valeurs brutes : le widget les écrit dans la langue de l’app. */
    @Serializable
    data class Row(
        /** Discipline pour BCR, liste pour Badminton Canada. */
        val pool: Pool? = null,
        val board: Board? = null,
        val province: String? = null,
        val rank: Int? = null,
        val previous: Int? = null,
        val value: Double? = null,
        val provisional: Boolean = false,
        /** Jour du classement BCR ou semaine de l’édition nationale. */
        val edition: String? = null,
    )

    companion object {
        /** La cote BCR et les points nationaux ne se mélangent jamais. */
        fun of(profile: Profile, position: Position, now: Long): Summary {
            val first = profile.mainPool
            return Summary(
                profile.id, now,
                (listOf(first) + (Pool.entries - first)).mapNotNull { pool ->
                    val rating = profile.rating(pool) ?: return@mapNotNull null
                    val place = position.place(pool)
                    Row(pool, null, place?.province, place?.spot?.rank, place?.spot?.previous, rating.rating, rating.provisional, position.asOf)
                },
                position.national.sortedBy { it.rank }.mapNotNull { spot ->
                    val board = Board.entries.firstOrNull { it.name == spot.board } ?: return@mapNotNull null
                    Row(null, board, null, spot.rank, spot.previous, spot.points, edition = spot.week)
                },
            )
        }
    }
}

/** Widgets posés sur l’écran d’accueil du téléphone. */
internal interface WidgetDevice {
    fun placed(): Boolean
    fun redraw()

    object None : WidgetDevice {
        override fun placed() = false
        override fun redraw() = Unit
    }
}

/** Le résumé suit le compte ouvert : il part avec lui. */
internal class SummaryStore(
    private val secrets: SecretStore,
    account: Flow<AccountState>,
    scope: CoroutineScope,
    private val now: () -> Long,
    private val disk: CoroutineDispatcher,
    private val device: WidgetDevice,
) {
    private val turn = Mutex()
    @Volatile private var own: String? = null

    init {
        scope.launch {
            account.collectLatest { state ->
                own = state.ownProfile
                // Au lancement, la fiche d’un compte ouvert n’est pas encore connue.
                val unknown = !state.loaded || (state.signedIn && state.me == null)
                if (!unknown && read()?.player.let { it != null && it != state.ownProfile }) save(null)
            }
        }
    }

    fun placed(): Boolean = device.placed()

    /** La langue de l’app a changé. */
    fun redraw() = device.redraw()

    suspend fun publish(profile: Profile, position: Position) {
        if (profile.id == own) save(Summary.of(profile, position, now()))
    }

    suspend fun read(): Summary? = withContext(disk) {
        secrets.read(Name)?.let {
            try { BcrJson.decodeFromString(Summary.serializer(), it) } catch (_: IllegalArgumentException) { null }
        }
    }

    suspend fun save(summary: Summary?) {
        turn.withLock {
            try {
                withContext(disk) {
                    if (summary == null) secrets.delete(Name) else secrets.write(Name, BcrJson.encodeToString(Summary.serializer(), summary))
                }
            } catch (_: Failure.Storage) {
                return
            }
        }
        device.redraw()
    }

    private companion object {
        const val Name = "widget"
    }
}
