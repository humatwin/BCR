package ca.bcr.app.players

import ca.bcr.app.data.LocalizedName
import ca.bcr.app.data.Lossy
import ca.bcr.app.data.Division
import kotlinx.serialization.Serializable

/** Jalon réel, calculé une seule fois par le serveur. */
@Serializable
internal data class Milestone(
    val pool: String,
    val kind: String,
    val week: String,
    val title: LocalizedName,
    val division: Division? = null,
    val rating: Double? = null,
    val rank: Int? = null,
    val board: String? = null,
)

internal object MilestoneList : Lossy<Milestone>(Milestone.serializer())

@Serializable
internal class MilestonesPage(@Serializable(with = MilestoneList::class) val items: List<Milestone> = emptyList())

private val ranks = listOf("number_1", "top_10", "top_50", "top_100")

/**
 * Une même semaine peut franchir plusieurs seuils de rang d’un coup : seul le meilleur reste, par
 * discipline, liste et semaine. L’ordre du serveur est gardé.
 */
internal fun List<Milestone>.collapsed(): List<Milestone> {
    fun Milestone.place() = Triple(pool, board, week)
    val best = filter { it.kind in ranks }.groupBy { it.place() }
        .mapValues { (_, same) -> same.minOf { ranks.indexOf(it.kind) } }
    return filter { it.kind !in ranks || ranks.indexOf(it.kind) == best[it.place()] }
}
