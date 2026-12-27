package ca.bcr.app.players

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.events.MatchRef
import ca.bcr.app.people.PeopleStore
import ca.bcr.app.welcome.Message
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive

/** Bilan validé en simple. Le face-à-face ne compte que le simple. */
@Serializable
internal data class Career(val matches: Int, val wins: Int) {
    val rate: Int? get() = winRate(wins, matches)
}

@Serializable
internal data class Opponent(
    @SerialName("id_bcr") val id: String,
    val name: String,
    val matches: Int,
    val wins: Int,
    val losses: Int,
)

@Serializable
internal class OpponentsPage(
    val opponents: List<Opponent> = emptyList(),
    @SerialName("next_offset") val next: Int? = null,
)

/** Joueur d’un côté. Un joueur retiré n’a ni nom ni lien. */
@Serializable
internal data class SidePlayer(
    val name: String? = null,
    @SerialName("id_bcr") val id: String? = null,
    val hidden: Boolean? = null,
) {
    val shown: String? get() = name.takeIf { hidden != true }
}

@Serializable
internal data class Sides(@SerialName("A") val a: List<SidePlayer> = emptyList(), @SerialName("B") val b: List<SidePlayer> = emptyList())

@Serializable
internal data class HeadToHead(
    val career: Career? = null,
    @SerialName("opponent_career") val opponentCareer: Career? = null,
    val summary: Summary,
    val matches: List<Match> = emptyList(),
) {
    @Serializable
    data class Summary(val matches: Int, val wins: Int, val losses: Int)

    @Serializable
    data class Match(
        val title: String? = null,
        val day: String,
        val discipline: String? = null,
        val kind: String? = null,
        val gender: String? = null,
        val age: String? = null,
        /** Côté du joueur de la fiche. */
        val side: String? = null,
        val won: Boolean? = null,
        val games: List<List<Int>>? = null,
        val sides: Sides,
        val tournament: String? = null,
        val match: String? = null,
    ) {
        /** Rencontre publiée à ouvrir. */
        val ref: MatchRef? get() = MatchRef.of(tournament, day, match)

        /** Côté gagnant : le résultat publié, sinon les manches. */
        val winner: String?
            get() {
                if (won != null && side != null) return if ((side == "A") == won) "A" else "B"
                val pairs = games.orEmpty().filter { it.size == 2 }
                val a = pairs.count { it[0] > it[1] }
                val b = pairs.count { it[1] > it[0] }
                return if (a == b) null else if (a > b) "A" else "B"
            }
    }

    /** Discipline la plus jouée ensemble, pour choisir la cote comparée. */
    val pool: Pool get() = Pool.entries.maxBy { pool -> matches.count { it.kind == pool.code } }
}

internal sealed interface DuelState {
    data object Loading : DuelState
    data class Failed(val message: Message) : DuelState
    data class Ready(val duel: HeadToHead, val player: Profile, val opponent: Profile) : DuelState
}

internal class DuelViewModel(
    private val client: BcrClient,
    private val people: PeopleStore,
    private val player: String,
    private val opponent: String,
) : ViewModel() {
    private val current = MutableStateFlow<DuelState>(DuelState.Loading)
    val state = current.asStateFlow()
    private var job: Job? = null

    init { load() }

    fun load() {
        job?.cancel()
        current.value = DuelState.Loading
        job = viewModelScope.launch {
            current.value = try {
                coroutineScope {
                    val duel = async {
                        client.call(
                            "bcr_head_to_head_v1", HeadToHead.serializer(),
                            mapOf("p_player" to JsonPrimitive(player), "p_opponent" to JsonPrimitive(opponent)),
                        )
                    }
                    val left = async { client.profile(player) }
                    val right = async { client.profile(opponent) }
                    people.show(listOf(player, opponent))
                    DuelState.Ready(duel.await(), left.await(), right.await())
                }
            } catch (failure: Failure) {
                DuelState.Failed(failure.aboutPlayer())
            }
        }
    }
}
