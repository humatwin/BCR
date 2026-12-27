package ca.bcr.app.players

import androidx.annotation.StringRes
import ca.bcr.app.R
import ca.bcr.app.data.Division
import ca.bcr.app.data.Lossy
import ca.bcr.app.data.Person
import java.time.LocalDate
import java.time.ZoneId
import kotlin.math.roundToInt
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull

/** Les années et les semaines suivent la date civile de Montréal, comme le serveur. */
internal fun montrealToday(): LocalDate = LocalDate.now(ZoneId.of("America/Toronto"))

internal enum class Pool(val code: String, @param:StringRes val title: Int) {
    Singles("singles", R.string.pool_singles),
    Doubles("doubles", R.string.pool_doubles),
    Mixed("mixed", R.string.pool_mixed);

    companion object {
        fun of(code: String?): Pool? = entries.firstOrNull { it.code == code }
    }
}

private val playerId = Regex("BCR-[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")

internal fun isPlayerId(text: String): Boolean = playerId.matches(text)

/** Pourcentage arrondi, `null` sans match. */
internal fun winRate(wins: Int, matches: Int): Int? =
    if (matches > 0) (wins * 100.0 / matches).roundToInt() else null

/** Cote d’une discipline. Provisoire sous 15 matchs, sans division. */
@Serializable
internal data class PlayerRating(
    val pool: String,
    val rating: Double,
    val uncertainty: Double? = null,
    val matches: Int = 0,
    val division: Division? = null,
    @SerialName("matches_to_division") val toDivision: Int? = null,
) {
    val provisional: Boolean get() = matches < Established

    /** Matchs qui manquent avant la première division. */
    val missing: Int get() = if (division != null) 0 else (toDivision ?: (Established - matches)).coerceAtLeast(0)
}

/** Matchs avant une cote établie et une division. */
private const val Established = 15

internal object PlayerRatings : Lossy<PlayerRating>(PlayerRating.serializer())

/** Fiche publique, `bcr_profile_v1`. */
@Serializable
internal data class Profile(
    @SerialName("id_bcr") val id: String,
    val name: String,
    val kind: String? = null,
    val fields: JsonObject? = null,
    @Serializable(with = PlayerRatings::class) val ratings: List<PlayerRating> = emptyList(),
    val revision: Int? = null,
) {
    val amateur: Boolean get() = kind == "amateur"
    val person: Person get() = Person(id, name)
    val declared: Declared get() = Declared.of(fields)

    fun rating(pool: Pool): PlayerRating? = ratings.firstOrNull { it.pool == pool.code }

    /** Discipline montrée d’abord : une division avant tout, puis le plus de matchs. */
    val mainPool: Pool
        get() = Pool.entries.filter { rating(it) != null }
            .maxWithOrNull(compareBy({ rating(it)?.division != null }, { rating(it)?.matches })) ?: Pool.Singles
}

/** Ce que le titulaire a écrit lui-même. Un champ inattendu est ignoré sans cacher la fiche. */
internal data class Declared(
    val bio: String? = null,
    val club: String? = null,
    val city: String? = null,
    val province: String? = null,
    val birthYear: Int? = null,
    val since: Int? = null,
    val idol: String? = null,
    val style: String? = null,
) {
    /** Club, ville et province. Aucun lieu n’est deviné. */
    val place: String? get() = listOfNotNull(club, city, province).joinToString(" · ").ifEmpty { null }

    companion object {
        fun of(fields: JsonObject?): Declared {
            fun text(name: String) =
                (fields?.get(name) as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull?.trim()?.ifEmpty { null }
            fun number(name: String) = (fields?.get(name) as? JsonPrimitive)?.intOrNull
            return Declared(
                text("bio"), text("club"), text("city"), text("province"), number("birth_year"),
                number("playing_since"), text("idol"), text("play_style"),
            )
        }
    }
}

/**
 * Questionnaire « À propos ». Le serveur garde l’année de naissance : l’âge reste juste d’une année
 * à l’autre. Les limites reprennent celles du serveur.
 */
internal data class About(
    val age: Int? = null,
    val city: String = "",
    val since: Int? = null,
    val idol: String = "",
    val style: String = "",
) {
    fun isValid(year: Int): Boolean =
        (age == null || age in Ages) && (since == null || since in FirstYear..year) &&
            clean(city).fits(TextLimit) && clean(idol).fits(IdolLimit) && clean(style).fits(TextLimit)

    /** Seulement les champs modifiés, `null` pour un champ vidé. */
    fun patch(from: About, year: Int): Map<String, JsonElement> = buildMap {
        fun text(name: String, new: String, old: String) {
            if (clean(new) != clean(old)) put(name, clean(new).let { if (it.isEmpty()) JsonNull else JsonPrimitive(it) })
        }
        if (age != from.age) put("birth_year", age?.let { JsonPrimitive(year - it) } ?: JsonNull)
        if (since != from.since) put("playing_since", since?.let { JsonPrimitive(it) } ?: JsonNull)
        text("city", city, from.city)
        text("idol", idol, from.idol)
        text("play_style", style, from.style)
    }

    companion object {
        val Ages = 5..100
        const val FirstYear = 1950
        private const val IdolLimit = 80
        private const val TextLimit = 120

        fun of(declared: Declared, year: Int) = About(
            declared.birthYear?.let { year - it }, declared.city.orEmpty(), declared.since,
            declared.idol.orEmpty(), declared.style.orEmpty(),
        )

        /** Le serveur refuse les espaces de bord et les caractères de contrôle. */
        private fun clean(text: String) = text.trim().replace(Regex("\\s+"), " ")

        private fun String.fits(limit: Int) =
            codePointCount(0, length) <= limit && none { it == '<' || it == '>' || it.isISOControl() }
    }
}
