package ca.bcr.app.rankings

import androidx.annotation.StringRes
import ca.bcr.app.R
import ca.bcr.app.data.Division
import ca.bcr.app.players.Pool
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** [pool] : discipline de la cote affichée, absente du Général. */
internal enum class Board(@param:StringRes val title: Int, val pool: Pool? = null) {
    OM(R.string.discipline_om), OW(R.string.discipline_ow),
    MS(R.string.discipline_ms, Pool.Singles), WS(R.string.discipline_ws, Pool.Singles),
    MD(R.string.discipline_md, Pool.Doubles), WD(R.string.discipline_wd, Pool.Doubles),
    XD(R.string.discipline_xd, Pool.Mixed),
}

/** La cote propre à BCR, ou le classement officiel de Badminton Canada repris tel quel. */
internal enum class Source(@param:StringRes val title: Int, val boards: List<Board>) {
    Bcr(R.string.rankings_source_bcr, Board.entries),
    Canada(R.string.rankings_source_canada, Board.entries - listOf(Board.OM, Board.OW)),
}

/** Liste demandée. Changer de source ou de liste annule les filtres qui n’en dépendent plus. */
internal data class Choice(
    val source: Source = Source.Bcr,
    val board: Board = Board.OM,
    val province: String? = null,
    val age: String? = null,
) {
    fun with(source: Source): Choice =
        if (source == this.source) this
        else Choice(source, if (board in source.boards) board else Board.MS)

    fun with(board: Board): Choice = when {
        board == this.board -> this
        // Les provinces et les âges proposés par la cote BCR dépendent de la liste.
        source == Source.Bcr -> Choice(source, board)
        else -> copy(board = board)
    }
}

@Serializable
internal data class RankedPlayer(
    @SerialName("id_bcr") val id: String,
    val name: String,
    val division: Division? = null,
)

/** Une ligne de `bcr_rankings_v1`, pour un joueur ou une paire. */
@Serializable
internal data class RankingItem(
    val rank: Int,
    @SerialName("previous_rank") val previous: Int? = null,
    val movement: String? = null,
    @SerialName("id_bcr") val id: String,
    val name: String,
    val province: String? = null,
    val rating: Double,
    val matches: Int? = null,
    /** Absente du Général et des paires. */
    val division: Division? = null,
    val players: List<RankedPlayer>? = null,
) {
    val members: List<RankedPlayer>
        get() = players?.takeIf { it.isNotEmpty() } ?: listOf(RankedPlayer(id, name, division))
    val pair: Boolean get() = members.size > 1
    val move: Move get() = Move.of(movement, rank, previous)
}

@Serializable
internal data class RankingRules(
    @SerialName("min_matches") val matches: Int = 15,
    @SerialName("inactive_after_months") val months: Int = 12,
)

@Serializable
internal class RankingsPage(
    val snapshot: String? = null,
    @SerialName("as_of") val asOf: String? = null,
    val rules: RankingRules? = null,
    @SerialName("next_offset") val next: Int? = null,
    val items: List<RankingItem>,
)

/** Ce qui vaut pour toute la liste affichée. */
internal data class RankingsHead(val snapshot: String?, val asOf: String?, val rules: RankingRules)

/** Seulement les listes non vides. */
@Serializable
internal data class RankingFilters(
    val provinces: List<InProvince> = emptyList(),
    val ages: List<OfAge> = emptyList(),
) {
    @Serializable data class InProvince(val province: String)
    @Serializable data class OfAge(val age: String)
}

/** Une ligne publiée par Badminton Canada. Sans [Player.id], aucun lien sûr avec une fiche BCR. */
@Serializable
internal data class NationalItem(
    val rank: Int,
    @SerialName("previous_rank") val previous: Int? = null,
    val movement: String? = null,
    val points: Double? = null,
    val tournaments: Int? = null,
    val players: List<Player> = emptyList(),
) {
    @Serializable
    data class Player(val name: String, val province: String? = null, @SerialName("id_bcr") val id: String? = null)

    val move: Move get() = Move.of(movement, rank, previous)
}

@Serializable
internal class NationalPage(
    val edition: Int? = null,
    val week: String? = null,
    @SerialName("next_offset") val next: Int? = null,
    val items: List<NationalItem>,
)

internal data class NationalHead(val edition: Int?, val week: String?)

/** Variation depuis la semaine précédente. Un écart nul ou inconnu ne s’affiche jamais. */
internal sealed interface Move {
    data class Up(val places: Int) : Move
    data class Down(val places: Int) : Move
    data object New : Move
    data object None : Move

    companion object {
        fun of(movement: String?, rank: Int, previous: Int?): Move {
            val places = previous?.let { kotlin.math.abs(it - rank) } ?: 0
            return when {
                movement == "new" -> New
                movement == "up" && places > 0 -> Up(places)
                movement == "down" && places > 0 -> Down(places)
                else -> None
            }
        }
    }
}

/** Podium seulement si les trois premiers ont bien les rangs 1, 2 et 3. Une égalité reste une liste. */
internal fun List<RankingItem>.podium(): List<RankingItem> =
    take(3).takeIf { top -> top.map { it.rank } == listOf(1, 2, 3) }.orEmpty()
