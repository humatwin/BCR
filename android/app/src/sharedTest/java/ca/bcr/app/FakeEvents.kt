package ca.bcr.app

import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonPrimitive

/**
 * Tournois à la forme relevée sur staging, placés autour de la date du jour. Tout est fictif.
 * 0 dans 20 jours, 1 dans 9 jours, 2 en cours, 3 terminé depuis 6 jours, 4 depuis 40 jours, puis d’autres.
 */
internal object FakeEvents {
    val today: LocalDate get() = LocalDate.now(ZoneId.of("America/Toronto"))
    fun event(n: Int): String = UUID.nameUUIDFromBytes("tournoi-$n".toByteArray()).toString()

    /** Diffusion servie, ou `null`. */
    @Volatile var live: String? = null
    const val OnAir = """{"id":"11111111-0000-4000-8000-000000000001","title":"Finale fictive du dimanche","youtube_id":"abcDEF_12-3","status":"live",
        "player_a":"Joueur A","player_b":"Joueur B","score_a":14,"score_b":6,"games_a":1,"games_b":0,"server":"a","board":true,"revision":1}"""

    private const val Count = 64
    private class Event(val title: String, val from: Long, val to: Long, val circuit: String?)

    private fun get(n: Int) = when (n) {
        0 -> Event("Omnium fictif lointain", 20, 22, "canada")
        1 -> Event("Circuit fictif de janvier", 9, 11, "abc")
        2 -> Event("Championnat universitaire fictif", -1, 1, "rseq_university")
        3 -> Event("Omnium fictif 3", -8, -6, "canada")
        4 -> Event("Classique fictive", -42, -40, "abc")
        else -> Event("Omnium fictif $n", -40L - n * 3, -39L - n * 3, null)
    }

    private fun json(n: Int): String = get(n).let {
        """{"id":"${event(n)}","title":"${it.title}","starts_on":"${today.plusDays(it.from)}","ends_on":"${today.plusDays(it.to)}",
            "circuit":${it.circuit?.let { code -> "\"$code\"" }},"relation":null,"favorites":[],"favorites_count":0}"""
    }

    fun home(plans: List<String>): String = plans.mapNotNull { id -> (0..4).firstOrNull { event(it) == id } }.sortedBy { get(it).from }
        .joinToString(",", """{"ok":true,"today":"$today","items":[""", "]}") { n ->
            val days = maxOf(0, get(n).from)
            """{"id":"${event(n)}","title":"${get(n).title}","starts_on":"${today.plusDays(get(n).from)}","ends_on":"${today.plusDays(get(n).to)}",
                "city":"Sherbrooke","source":"plan","days_until":$days,
                "label":{"fr":"${if (days == 0L) "En cours, jour 2" else "Dans $days jours"}","en":"${if (days == 0L) "In progress, day 2" else "In $days days"}"}}"""
        }

    fun reply(call: FakeBcr.Call): String? {
        fun text(key: String) = call.body[key]?.jsonPrimitive?.contentOrNull
        fun number(key: String) = call.body.getValue(key).jsonPrimitive.int
        val n = text("p_event")?.let { id -> (0 until Count).firstOrNull { event(it) == id } ?: return Missing.takeIf { call.name in Reads } }
        return when (call.name) {
            "bcr_find_events_v3" -> {
                val term = text("p_query")
                val found = (0 until Count).filter { (term == null || term.lowercase() in get(it).title.lowercase()) && (text("p_scope") == "all" || get(it).circuit != null) }
                """{"ok":true,"scope":"${text("p_scope")}","horizon_days":14,"priority_days":14,"items":[${
                    found.drop(number("p_offset")).take(number("p_limit")).joinToString(",", transform = ::json)}]}"""
            }
            "bcr_event_status_v1" -> status(n!!)
            "bcr_event_day_v1" -> day(n!!, text("p_day")!!, number("p_offset"))
            "bcr_match_v1" -> match(n!!, text("p_day")!!, text("p_match")!!)
            "bcr_event_v1" -> detail(n!!)
            "bcr_live_v1" -> """{"ok":true,"live":$live}"""
            else -> null
        }
    }

    private val Reads = listOf("bcr_event_status_v1", "bcr_event_day_v1", "bcr_match_v1", "bcr_event_v1")
    private const val Missing = """{"ok":false,"code":"event_unavailable","message":{"fr":"Tournoi introuvable.","en":"Tournament not found."}}"""

    private fun days(n: Int) = if (n < 2) emptyList() else (get(n).from..get(n).to).map { today.plusDays(it).toString() }

    private fun status(n: Int): String = days(n).withIndex().joinToString(",", """{"ok":true,"snapshot":"tournoi-1",
        "event":{"id":"${event(n)}","title":"${get(n).title}"},"days":[""", "]}") { (index, day) ->
        // Le dernier jour du tournoi en cours n’a encore aucune rencontre.
        val matches = if (n == 2 && index == 2) 0 else if (index == 0) 120 else 6
        """{"day":"$day","counts":{"pending":0,"special":0,"no_result":0,"validated":$matches,"correction_pending":0},"collection":{"state":"ok","checked_at":"${day}T23:10:00.123456+00:00"}}"""
    }

    private fun day(n: Int, day: String, offset: Int): String {
        val index = days(n).indexOf(day)
        val total = if (n == 2 && index == 2) 0 else if (index == 0) 120 else 6
        val rows = (offset until minOf(offset + 100, total)).joinToString(",") { i ->
            val (status, round) = if (index == 0) "validated" to "Ronde 1" else when (i) {
                0 -> "validated" to "Finale"; 1 -> "correction_pending" to "Demi-finale"; 2 -> "no_result" to "Demi-finale"
                3 -> "special" to "Quart de finale"; 4 -> "pending" to null; else -> "validated" to "Finale"
            }
            val pair = i % 6 == 5
            """{"match":"r$index-$i","status":"$status","discipline":"${if (pair) "DX U11 A" else if (i % 2 == 0) "SM U9 A" else "SM U19 A"}",
                "round":${round?.let { "\"$it\"" }},"slot":"9:${10 + i % 50}","kind":"${if (pair) "mixed" else "singles"}","gender":${if (pair) null else "\"men\""},
                "age":"${if (pair) "U11" else if (i % 2 == 0) "U9" else "U19"}","observed_at":"${day}T20:00:00+00:00"}"""
        }
        return """{"ok":true,"snapshot":"tournoi-1","day":"$day","event":{"id":"${event(n)}","title":"${get(n).title}"},
            "collection":{"state":"${if (n == 2 && index == 1) "error" else "ok"}","checked_at":"${day}T23:10:00.123456+00:00"},
            "next_offset":${if (offset + 100 < total) offset + 100 else null},"items":[$rows]}"""
    }

    private fun person(n: Int) = """{"id_bcr":"${FakeSport.id(n)}","name":"${FakeSport.name(n)}"}"""

    /** `…-1` est en correction et `…-5` un double mixte dont une fiche est retirée. */
    private fun match(n: Int, day: String, id: String): String {
        val index = id.substringAfter('-').toIntOrNull() ?: 0
        val pair = index % 6 == 5
        val hidden = """{"id_bcr":null,"name":null,"hidden":true}"""
        return """{"ok":true,"event":{"id":"${event(n)}","title":"${get(n).title}"},"day":"$day","match":"$id","round":"Finale",
            "discipline":"${if (pair) "DX U11 A" else "SM U19 A"}","kind":"${if (pair) "mixed" else "singles"}","gender":${if (pair) null else "\"men\""},"age":"${if (pair) "U11" else "U19"}",
            "games":[[18,21],[21,19],[14,21]],"winner":"B","source_status":"${if (index == 1) "correction_pending" else "validated"}",
            "sides":{"A":[${person(7)}${if (pair) ",$hidden" else ""}],"B":[${person(2)}${if (pair) ",${person(12)}" else ""}]}}"""
    }

    /** Une catégorie complète par genre, une sans finale et une équipe dont une fiche est retirée. */
    private fun detail(n: Int): String = """{"ok":true,"snapshot":"tournoi-1","has_draws":true,
        "event":{"id":"${event(n)}","title":"${get(n).title}","starts_on":"${today.plusDays(get(n).from)}","ends_on":"${today.plusDays(get(n).to)}",
          "city":"Sherbrooke","state":"finished","organizer":"Organisateur fictif","links":{"draws":"https://exemple.ca","tournament":"https://exemple.ca"}},
        "draws":[{"draw":"SM U19 A","event_label":"SM U19","kind":"singles","gender":"men","age":"U19","matches":12,"champions":[${person(7)}]},
          {"draw":"SM U9 A","event_label":"SM U9","kind":"singles","gender":"men","age":"U9","matches":12,"champions":[${person(3)}]},
          {"draw":"DX U11 A","event_label":"DX U11","kind":"mixed","gender":null,"age":"U11","matches":12,"champions":[${person(2)},${person(12)}]},
          {"draw":"DM U13 A","event_label":"DM U13","kind":"doubles","gender":"men","age":"U13","matches":12,"champions":[${person(4)},{"id_bcr":null,"name":null}]},
          {"draw":"SF U15 A","event_label":"SF U15","kind":"singles","gender":"women","age":"U15","matches":12,"champions":null}]}"""
}
