package ca.bcr.app.design

import java.text.NumberFormat
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.time.format.FormatStyle
import java.util.Locale

/** Mise en forme des noms, nombres et dates civiles reçus du serveur. */
internal object Format {
    /** « 20 déc. 2026 ». Le jour est une date civile de Montréal, sans heure ni conversion. */
    fun day(day: String, locale: Locale): String = try {
        LocalDate.parse(day.take(10)).format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(locale))
    } catch (_: DateTimeParseException) {
        day
    }

    /** « dim. 13 décembre 2026 ». */
    fun longDay(day: String, locale: Locale): String = pattern(day, locale, "EEE d MMMM yyyy", "EEE, MMMM d, yyyy")

    /** « 13 déc. ». */
    fun shortDay(day: String, locale: Locale): String = pattern(day, locale, "d MMM", "MMM d")

    private fun pattern(day: String, locale: Locale, french: String, english: String): String = try {
        LocalDate.parse(day.take(10)).format(DateTimeFormatter.ofPattern(if (locale.language == "fr") french else english, locale))
    } catch (_: DateTimeParseException) {
        day
    }

    /** Instant du serveur, à l’heure de l’appareil. */
    fun moment(instant: String?, locale: Locale, zone: ZoneId = ZoneId.systemDefault()): String? = try {
        instant?.let {
            OffsetDateTime.parse(it).atZoneSameInstant(zone)
                .format(DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT).withLocale(locale))
        }
    } catch (_: DateTimeParseException) {
        null
    }

    /** Du premier au dernier jour : « 12–14 déc. » ou « Dec 12–14 ». */
    fun range(first: String, last: String, locale: Locale): String = try {
        val from = LocalDate.parse(first.take(10))
        val to = LocalDate.parse(last.take(10))
        val french = locale.language == "fr"
        val full = DateTimeFormatter.ofPattern(if (french) "d MMM" else "MMM d", locale)
        when {
            from == to -> from.format(full)
            from.month == to.month && french -> "${from.dayOfMonth}–${to.format(full)}"
            from.month == to.month -> "${from.format(full)}–${to.dayOfMonth}"
            else -> "${from.format(full)} – ${to.format(full)}"
        }
    } catch (_: DateTimeParseException) {
        first
    }

    /** « +18 », « −4 » ou « 0 », avec le vrai signe moins. */
    fun change(value: Double): String = Math.round(value).let { if (it > 0) "+$it" else if (it < 0) "−${-it}" else "0" }

    /** Arrondi à l’unité, avec le séparateur de milliers de la langue. */
    fun whole(value: Double, locale: Locale): String =
        NumberFormat.getIntegerInstance(locale).format(Math.round(value))

    /** Prénom et nom de famille. « Nom, Prénom » est aussi reconnu. */
    fun name(full: String): Pair<String, String> {
        val clean = full.trim().replace(Regex("\\s+"), " ")
        val comma = clean.indexOf(',')
        if (comma >= 0) return clean.substring(comma + 1).trim() to clean.substring(0, comma).trim()
        val space = clean.lastIndexOf(' ')
        return if (space < 0) "" to clean else clean.substring(0, space) to clean.substring(space + 1)
    }

    /** Manches telles que publiées : « 21-18 · 19-21 · 21-15 ». */
    fun games(games: List<List<Int>>): String =
        games.filter { it.size == 2 }.joinToString(" · ") { "${it[0]}-${it[1]}" }
}
