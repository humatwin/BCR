package ca.bcr.app.players

import ca.bcr.app.data.BcrJson
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.format.DateTimeParseException
import java.time.temporal.TemporalAdjusters
import kotlin.math.roundToInt
import kotlinx.serialization.DeserializationStrategy
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** Un match validé, vu du côté du joueur de la fiche. */
@Serializable
internal data class Played(
    val day: String,
    val tournament: String? = null,
    val discipline: String? = null,
    val kind: String? = null,
    val gender: String? = null,
    val age: String? = null,
    /** `null` si la source ne donne pas de gagnant : ni victoire ni défaite. */
    val won: Boolean? = null,
    val side: String? = null,
    val games: List<List<Int>>? = null,
) {
    /** Manches `[joueur, adversaires]`. */
    val own: List<List<Int>>
        get() = games.orEmpty().filter { it.size == 2 }.map { if (side == "B") it.reversed() else it }
}

/** Cote d’une discipline à la fin d’une semaine, du lundi au dimanche. */
@Serializable
internal data class WeekRating(
    val week: String,
    val pool: String,
    val rating: Double,
    val provisional: Boolean = false,
)

@Serializable
internal class TimelinePage(
    val snapshot: String? = null,
    val items: List<JsonObject>,
    @SerialName("next_offset") val next: Int? = null,
)

/**
 * Ce qui est lu de la chronologie, du plus récent au plus ancien. Les Matchs, le bilan de l’année et
 * la Progression partagent cette lecture : aucune page n’est demandée deux fois.
 */
internal data class History(
    val matches: List<Played> = emptyList(),
    val weeks: List<WeekRating> = emptyList(),
    val snapshot: String? = null,
    val next: Int? = 0,
    /** Jour le plus ancien atteint. */
    val reached: String? = null,
) {
    val complete: Boolean get() = next == null

    /** Ajoute une page. Un autre instantané ne se mélange jamais au premier : la lecture repart. */
    operator fun plus(page: TimelinePage): History {
        if (snapshot != null && page.snapshot != null && snapshot != page.snapshot) return History()
        val days = page.items.mapNotNull { it.text("day") ?: it.text("week") }
        return History(
            matches + page.items.read("match", Played.serializer()),
            weeks + page.items.read("rating", WeekRating.serializer()),
            snapshot ?: page.snapshot, page.next, listOfNotNull(reached, days.minOrNull()).minOrNull(),
        )
    }

    /** Vrai si tout ce qui suit [day] est lu. */
    fun covers(day: String): Boolean = complete || reached?.let { it < day } == true

    /** Cote d’une discipline, une valeur par semaine, de la plus ancienne à la plus récente. */
    fun curve(pool: Pool): List<WeekRating> =
        weeks.filter { it.pool == pool.code }.distinctBy { it.week }.sortedBy { it.week }

    /**
     * Tournois entièrement lus. Le dernier groupe d’une lecture partielle attend la page suivante :
     * son bilan serait faux.
     */
    val tournaments: List<Tournament>
        get() {
            val groups = mutableListOf<MutableList<Played>>()
            for (match in matches) {
                if (groups.isEmpty() || groups.last().last().tournament != match.tournament) groups += mutableListOf(match)
                else groups.last() += match
            }
            return groups.map { Tournament(it.first().tournament, it) }.let { if (complete) it else it.dropLast(1) }
        }

    private companion object {
        fun JsonObject.text(name: String) = (get(name) as? JsonPrimitive)?.contentOrNull

        /** Une entrée illisible n’efface pas les autres. */
        fun <T> List<JsonObject>.read(type: String, item: DeserializationStrategy<T>): List<T> =
            filter { it.text("type") == type }.mapNotNull {
                try { BcrJson.decodeFromJsonElement(item, it) } catch (_: SerializationException) { null }
            }
    }
}

/** Matchs qui se suivent dans un même tournoi. */
internal data class Tournament(val id: String?, val matches: List<Played>) {
    val wins: Int get() = matches.count { it.won == true }
    val losses: Int get() = matches.count { it.won == false }
    val first: String get() = matches.minOf { it.day }
    val last: String get() = matches.maxOf { it.day }

    /** Effet de la ou des semaines du tournoi, seulement si la cote d’avant et celle d’après sont lues. */
    fun effects(history: History): List<WeekEffect> {
        val from = monday(first) ?: return emptyList()
        val to = monday(last) ?: return emptyList()
        return Pool.entries.filter { pool -> matches.any { it.kind == pool.code } }.mapNotNull { pool ->
            val curve = history.curve(pool)
            val after = curve.lastOrNull { it.week in from..to } ?: return@mapNotNull null
            val before = curve.lastOrNull { it.week < from } ?: return@mapNotNull null
            WeekEffect(pool, before.rating, after.rating)
        }
    }
}

/** La cote se calcule par semaine : l’écart couvre la semaine, jamais un match seul. */
internal data class WeekEffect(val pool: Pool, val before: Double, val after: Double) {
    val change: Int get() = after.roundToInt() - before.roundToInt()
}

internal fun monday(day: String): String? = try {
    LocalDate.parse(day.take(10)).with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)).toString()
} catch (_: DateTimeParseException) {
    null
}

/** Matchs avec un résultat depuis le 1er janvier. */
internal data class Season(val year: Int, val matches: Int, val wins: Int) {
    val rate: Int? get() = winRate(wins, matches)

    companion object {
        fun of(matches: List<Played>, year: Int): Season {
            val played = matches.filter { it.won != null && it.day >= "$year-01-01" && it.day < "${year + 1}-01-01" }
            return Season(year, played.size, played.count { it.won == true })
        }
    }
}
