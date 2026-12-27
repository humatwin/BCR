package ca.bcr.app.players

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.data.Lossy
import ca.bcr.app.people.PeopleStore
import ca.bcr.app.rankings.Board
import ca.bcr.app.rankings.RankingItem
import ca.bcr.app.rankings.RankingsPage
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive

/** Rang dans une liste précise. Sans [area], tout le Canada. */
@Serializable
internal data class Spot(
    val board: String,
    val scope: String,
    val area: String? = null,
    val age: String? = null,
    val rank: Int,
    @SerialName("previous_rank") val previous: Int? = null,
    val of: Int? = null,
)

internal object Spots : Lossy<Spot>(Spot.serializer())

@Serializable
internal data class PoolBoard(val pool: String, val board: String? = null)

internal object PoolBoards : Lossy<PoolBoard>(PoolBoard.serializer())

/** Rang et points publiés par Badminton Canada, repris tels quels. */
@Serializable
internal data class NationalSpot(
    val board: String,
    val rank: Int,
    @SerialName("previous_rank") val previous: Int? = null,
    val points: Double? = null,
    val week: String? = null,
)

internal object NationalSpots : Lossy<NationalSpot>(NationalSpot.serializer())

/** Liste principale d’une discipline : la province si elle classe le joueur, sinon le Canada. */
internal data class Place(val board: Board, val province: String?, val spot: Spot)

/** Réponse de `bcr_ranking_position_v1` : toutes les listes où le joueur est classé. */
@Serializable
internal data class Position(
    val snapshot: String? = null,
    val province: String? = null,
    @Serializable(with = Spots::class) val positions: List<Spot> = emptyList(),
    @Serializable(with = PoolBoards::class) val pools: List<PoolBoard> = emptyList(),
    @Serializable(with = NationalSpots::class) val national: List<NationalSpot> = emptyList(),
    @SerialName("as_of") val asOf: String? = null,
) {
    fun place(pool: Pool): Place? {
        val code = pools.firstOrNull { it.pool == pool.code }?.board
        val board = Board.entries.firstOrNull { it.name == code } ?: return null
        province?.let { area -> spot(board, area, null)?.let { return Place(board, area, it) } }
        return spot(board, null, null)?.let { Place(board, null, it) }
    }

    fun spot(board: Board, province: String?, age: String?): Spot? = positions.firstOrNull {
        it.board == board.name && it.scope == (if (province == null) "canada" else "province") &&
            (province == null || it.area == province) && it.age == age
    }
}

/** Joueurs classés juste au-dessus et juste au-dessous, dans la province ou au Canada. */
internal data class Nearby(val board: Board, val province: String?, val items: List<RankingItem>)

internal data class Mine(
    val player: String? = null,
    val profile: Profile? = null,
    val position: Position? = null,
    val nearby: Nearby? = null,
)

/**
 * La cote du titulaire en contexte : accueil, classements et Plus. Chaque lecture vaut cinq minutes.
 * Une panne laisse simplement ces écrans sans elle.
 */
internal class MineViewModel(
    private val client: BcrClient,
    private val people: PeopleStore,
    private val now: () -> Long = System::currentTimeMillis,
    /** Résumé des widgets, tenu à jour par les lectures déjà faites pour l’écran. */
    private val onPlaces: suspend (Profile, Position) -> Unit = { _, _ -> },
) : ViewModel() {
    private val current = MutableStateFlow(Mine())
    val state = current.asStateFlow()
    private var jobs = emptyList<Job>()
    private val turn = Mutex()
    private var profileAt: Long? = null
    private var placesAt: Long? = null

    init {
        viewModelScope.launch { people.edits.collect { if (it == current.value.player) profileAt = null } }
    }

    /** [places] : lire aussi le rang et les joueurs voisins, seulement pour les écrans qui les montrent. */
    fun show(player: String?, places: Boolean = false) {
        if (player != current.value.player) {
            jobs.forEach { it.cancel() }
            profileAt = null
            placesAt = null
            current.value = Mine(player)
        }
        if (player == null || (profileAt.fresh && (!places || placesAt.fresh))) return
        jobs = jobs.filter { it.isActive } + viewModelScope.launch {
            // Deux écrans ouverts coup sur coup ne demandent pas deux fois la même chose.
            turn.withLock {
                try {
                    if (!profileAt.fresh) {
                        val profile = client.profile(player)
                        profileAt = now()
                        current.update { it.copy(profile = profile) }
                    }
                    if (places && !placesAt.fresh) readPlaces(player)
                } catch (_: Failure) {
                }
            }
        }
    }

    private suspend fun readPlaces(player: String) {
        val position = client.call(
            "bcr_ranking_position_v1", Position.serializer(), mapOf("p_player" to JsonPrimitive(player)),
        )
        placesAt = now()
        current.update { it.copy(position = position) }
        val profile = current.value.profile ?: return
        onPlaces(profile, position)
        val nearby = around(profile.mainPool, position)
        current.update { it.copy(nearby = nearby) }
        people.show(nearby?.items.orEmpty().flatMap { row -> row.members.map { it.id } })
    }

    private val Long?.fresh: Boolean get() = this != null && now() - this < Fresh

    private suspend fun around(pool: Pool, position: Position): Nearby? {
        val (board, province, spot) = position.place(pool) ?: return null
        // Le serveur refuse une page décalée sans l’instantané du rang.
        val snapshot = position.snapshot ?: return null
        val page = client.call(
            "bcr_rankings_v1", RankingsPage.serializer(),
            mapOf(
                "p_board" to JsonPrimitive(board.name),
                "p_scope" to JsonPrimitive(spot.scope),
                "p_area" to JsonPrimitive(province), "p_age" to JsonNull,
                "p_limit" to JsonPrimitive(Span), "p_offset" to JsonPrimitive(offset(spot)),
                "p_snapshot" to JsonPrimitive(snapshot),
            ),
        )
        return Nearby(board, province, page.items)
    }

    companion object {
        /** Trois au-dessus, soi-même, trois au-dessous. */
        const val Span = 7
        private const val Fresh = 5 * 60_000L

        /** La fenêtre se décale en haut ou en bas de liste pour garder sept lignes. */
        fun offset(spot: Spot): Int {
            val start = (spot.rank - 1 - Span / 2).coerceAtLeast(0)
            return spot.of?.let { minOf(start, (it - Span).coerceAtLeast(0)) } ?: start
        }
    }
}
