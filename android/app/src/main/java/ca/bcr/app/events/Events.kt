package ca.bcr.app.events

import ca.bcr.app.data.LocalizedName
import ca.bcr.app.data.Person
import ca.bcr.app.players.SidePlayer
import ca.bcr.app.players.Sides
import java.time.LocalDate
import java.time.format.DateTimeParseException
import java.util.Locale
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

private val uuid = Regex("[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")

/** Identifiant de tournoi en minuscules, comme l’exige le serveur, sinon `null`. */
internal fun eventId(text: String?): String? = text?.trim()?.lowercase(Locale.ROOT)?.takeIf(uuid::matches)

/** Pas un direct : « en cours » décrit seulement les dates civiles du tournoi. */
internal enum class Timing { Upcoming, Ongoing, Finished, Unknown }

/** Titre public et dates civiles de Montréal, sans heure. */
@Serializable
internal data class EventSummary(
    val id: String,
    val title: String,
    @SerialName("starts_on") val start: String? = null,
    @SerialName("ends_on") val end: String? = null,
    /** `abc`, `rseq_university` ou `canada`, absent pour les autres tournois. */
    val circuit: String? = null,
    /** Tournoi lié au compte, servi avant les autres. */
    val relation: String? = null,
) {
    val first: LocalDate? get() = civil(start)

    /** Fin absente, inconnue (année 9999) ou avant le début : le tournoi dure un jour. */
    val last: LocalDate?
        get() = first?.let { first -> civil(end)?.takeIf { it >= first && it.year < 9999 } ?: first }

    fun timing(today: LocalDate): Timing {
        val first = first ?: return Timing.Unknown
        return when {
            today < first -> Timing.Upcoming
            today <= last -> Timing.Ongoing
            else -> Timing.Finished
        }
    }

    /** Les journées restent affichées jusqu’au 14e jour inclus après la fin, puis le palmarès. */
    fun over(today: LocalDate): Boolean = timing(today.minusDays(Window)) == Timing.Finished
}

/** Même durée avant et après : départs annoncés 14 jours d’avance, journées gardées 14 jours. */
private const val Window = 14L

private fun civil(day: String?): LocalDate? = try {
    day?.let { LocalDate.parse(it.take(10)) }
} catch (_: DateTimeParseException) {
    null
}

/** Le serveur donne les dates en ordre décroissant : le prochain départ passe ici en premier. */
internal class Calendar(items: List<EventSummary>, today: LocalDate) {
    val upcoming = items.filter { it.first?.let { day -> day > today && day <= today.plusDays(Window) } == true }
        .sortedBy { it.start }
    val remaining = items.filter { it.first?.let { day -> day > today } != true }

    companion object {
        /**
         * Les tournois du compte et les départs à venir précèdent les autres. Tant qu’une page se
         * termine par l’un d’eux, le prochain départ peut se trouver sur la suivante.
         */
        fun isPartial(page: List<EventSummary>, today: LocalDate) =
            page.lastOrNull()?.let { it.relation != null || it.first?.let { day -> day > today } == true } == true
    }
}

@Serializable
internal data class DayCounts(
    val validated: Int? = null,
    @SerialName("correction_pending") val correcting: Int? = null,
    val pending: Int? = null,
    @SerialName("no_result") val none: Int? = null,
    val special: Int? = null,
) {
    val total: Int get() = listOfNotNull(validated, correcting, pending, none, special).sum()
}

/** État de la lecture chez la source. Seules les lectures incomplètes demandent une explication. */
@Serializable
internal data class Collection(val state: String, @SerialName("checked_at") val at: String? = null)

@Serializable
internal class EventStatus(val snapshot: String? = null, val days: List<Day> = emptyList()) {
    @Serializable
    data class Day(val day: String, val counts: DayCounts? = null) {
        val total: Int get() = counts?.total ?: 0
    }
}

@Serializable
internal class DayPage(
    val snapshot: String? = null,
    val collection: Collection? = null,
    val items: List<DayMatch> = emptyList(),
    @SerialName("next_offset") val next: Int? = null,
)

@Serializable
internal data class DayMatch(
    val match: String,
    val status: String,
    /** Tableau tel que publié, avec son groupe : « SM A ». */
    val discipline: String? = null,
    val round: String? = null,
    val slot: String? = null,
    val kind: String? = null,
    val gender: String? = null,
    val age: String? = null,
) {
    /** Les autres rencontres n’ont pas de fiche publique. */
    val opens: Boolean get() = status == "validated" || status == "correction_pending"
    val details: String get() = listOfNotNull(discipline, round, slot).filter { it.isNotBlank() }.joinToString(" · ")
}

/** Une journée entière : la source la publie d’un bloc. */
internal data class EventDay(val day: String, val collection: Collection?, val matches: List<DayMatch>) {
    val draws: List<String> = matches.mapNotNull { it.discipline?.takeIf(String::isNotBlank) }.distinct().sortedWith(Natural)
}

/** « U9 » avant « U11 », comme l’iPhone. */
internal object Natural : Comparator<String> {
    private val parts = Regex("\\d+|\\D+")

    override fun compare(a: String, b: String): Int {
        val left = parts.findAll(a.lowercase(Locale.ROOT)).map { it.value }.toList()
        val right = parts.findAll(b.lowercase(Locale.ROOT)).map { it.value }.toList()
        for ((x, y) in left.zip(right)) {
            val numbers = x.toBigIntegerOrNull() to y.toBigIntegerOrNull()
            val order = if (numbers.first != null && numbers.second != null) numbers.first!!.compareTo(numbers.second!!) else x.compareTo(y)
            if (order != 0) return order
        }
        return left.size - right.size
    }
}

/** Réponse de `bcr_event_v1` : dates exactes, tableaux et gagnants des finales. */
@Serializable
internal class EventDetail(val event: EventSummary, val draws: List<Draw> = emptyList()) {
    @Serializable
    class Draw(val draw: String, val kind: String? = null, val champions: List<SidePlayer?>? = null)

    /**
     * Le serveur ne nomme des gagnants que pour une finale unique et validée. Une équipe
     * incomplète, par exemple après le retrait d’une fiche, n’est pas affichée à moitié.
     */
    val winners: List<Winner>
        get() = draws.mapNotNull { draw ->
            val team = draw.champions?.map { it?.id?.let { id -> it.shown?.let { name -> Person(id, name) } } }.orEmpty()
            val complete = team.filterNotNull().distinctBy { it.id }
            Winner(draw.draw, complete).takeIf { complete.size == team.size && team.size == if (draw.kind == "singles") 1 else 2 }
        }.sortedWith(compareBy(Natural) { it.draw })
}

internal data class Winner(val draw: String, val players: List<Person>)

/** Rencontre à ouvrir. Trois clés publiques, sans nom ni score. */
@Serializable
internal data class MatchRef(val event: String, val day: String, val match: String) {
    companion object {
        fun of(event: String?, day: String?, match: String?): MatchRef? =
            eventId(event)?.let { if (day.isNullOrEmpty() || match.isNullOrEmpty()) null else MatchRef(it, day, match) }
    }
}

@Serializable
internal data class MatchSheet(
    val event: Title,
    val day: String,
    val round: String? = null,
    val discipline: String? = null,
    val kind: String? = null,
    val gender: String? = null,
    val age: String? = null,
    /** Manches `[A, B]`, dans l’ordre publié. */
    val games: List<List<Int>>? = null,
    val winner: String? = null,
    val sides: Sides = Sides(),
    @SerialName("source_status") val status: String? = null,
) {
    @Serializable
    data class Title(val id: String, val title: String)

    val correcting: Boolean get() = status == "correction_pending"
    val players: List<String> get() = (sides.a + sides.b).filter { it.shown != null }.mapNotNull { it.id }
}

/** Tournoi rappelé sur l’accueil, avec une échéance rédigée par le serveur. */
@Serializable
internal data class HomeEvent(
    val id: String,
    val title: String,
    @SerialName("starts_on") val start: String? = null,
    @SerialName("ends_on") val end: String? = null,
    val city: String? = null,
    /** `plan` (« J’y participe ») ou `playing` (un match publié cette semaine). */
    val source: String? = null,
    val label: LocalizedName? = null,
    @SerialName("days_until") val days: Int? = null,
) {
    val playing: Boolean get() = source == "playing"
    val now: Boolean get() = playing || days == 0
    val summary: EventSummary get() = EventSummary(id, title, start, end)
}
