package ca.bcr.app

import java.time.LocalDate
import java.util.UUID
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive

/**
 * Fiches à la forme relevée sur staging. Tout est fictif et se calcule à partir de la date du jour,
 * pour que le bilan de l’année et la courbe restent réalistes en tout temps.
 */
internal object FakePlayers {
    const val Matches = 126
    /** Instantané servi. Le changer imite une mise à jour pendant la lecture. */
    @Volatile var snapshot = "chrono-1"

    fun media(n: Int): String = UUID.nameUUIDFromBytes("photo-$n".toByteArray()).toString()
    private fun event(n: Int): String = FakeEvents.event(n)
    private fun rank(player: String) = player.takeLast(12).trimStart('0').toInt()

    fun reply(call: FakeBcr.Call): String? {
        fun text(key: String) = call.body[key]?.jsonPrimitive?.contentOrNull
        fun number(key: String) = call.body.getValue(key).jsonPrimitive.int
        val player = text("p_player")
        return when (call.name) {
            "bcr_profile_v1" -> profile(rank(player!!))
            "bcr_profile_timeline_v1" -> timeline(number("p_offset"), number("p_limit"))
            "bcr_event_titles_v1" -> call.body.getValue("p_events").jsonArray.map { it.jsonPrimitive.content }
                .joinToString(",", """{"items":[""", "]}") { id ->
                    """{"id":"$id","title":"Omnium fictif ${(0..60).first { event(it) == id }}"}"""
                }
            "bcr_player_milestones_v1" -> milestones
            "bcr_head_to_head_v1" -> text("p_opponent")?.let { duel(rank(player!!), rank(it)) } ?: opponents(number("p_offset"))
            "bcr_ranking_position_v1" -> position(rank(player!!))
            "bcr_profile_card_v1" -> card(rank(player!!))
            "bcr_journal_player_v1" -> """{"items":[{"month":"2026-12-01","cover":true,"badge":{"fr":"Une de décembre","en":"December cover"}}]}"""
            "bcr_player_media_v1" -> (0 until if (number("p_offset") == 0) 7 else 0)
                .joinToString(",", """{"items":[""", "]}") { """{"media_id":"${media(it)}","published_at":"2026-12-01T12:00:00Z"}""" }
            "bcr_media_url_v1" -> """{"url":"https://essai.supabase.co/storage/v1/object/sign/bcr-previews/${text("p_media")}/watermarked?token=essai"}"""
            "bcr_journal_personal_v1" -> """{"month":"2026-12-01","month_name":{"fr":"décembre 2026","en":"December 2026"},
                "player":{"id_bcr":"$player","name":"${FakeSport.name(rank(player!!))}"},"in_journal":true,"best_highlight":${FakeClips.clip(4)},
                "headline":{"label":{"fr":"18 matchs","en":"18 matches"},"detail":{"fr":"Ton mois le plus actif","en":"Your busiest month"}},
                "stats":{"matches":18,"wins":12,"losses":6,"tournaments":2,"games_won":27,"games_lost":15},
                "ratings":[{"pool":"singles","rating":1768.2,"change":26.4,"provisional":false},{"pool":"mixed","rating":1512,"change":null,"provisional":true}]}"""
            else -> null
        }
    }

    private const val Or = """{"tier":3,"name":{"fr":"Or","en":"Gold"},"min_rating":1650,"rating":1768,
        "next":{"tier":4,"name":{"fr":"Platine","en":"Platinum"},"min_rating":1800,"points_to_go":32}}"""

    /** La fiche 99 est masquée. La fiche 3 n’a ni cote ni match. */
    private fun profile(n: Int): String = when (n) {
        99 -> """{"ok":false,"code":"unavailable","message":{"fr":"Indisponible","en":"Unavailable"}}"""
        3 -> """{"ok":true,"kind":"amateur","name":"${FakeSport.name(3)}","id_bcr":"${FakeSport.id(3)}","fields":{},"ratings":[],"can_edit":false,"revision":null}"""
        else -> """{"ok":true,"kind":"competition","name":"${FakeSport.name(n)}","id_bcr":"${FakeSport.id(n)}","can_edit":false,"revision":4,
            "fields":{"bio":"Fiche fictive.","city":"Sherbrooke","province":"QC","club":"Club fictif","hand":7,
              "birth_year":2006,"playing_since":2015,"idol":"Personne inventée","play_style":"Offensif"},
            "ratings":[{"pool":"singles","rating":${1768.4 - n},"matches":84,"uncertainty":38.6,"division":$Or,"matches_to_division":0},
              {"pool":"doubles","rating":1702.2,"matches":36,"uncertainty":51,"division":null,"matches_to_division":0},
              {"pool":"mixed","rating":1512,"matches":6,"uncertainty":120,"division":null,"matches_to_division":9}]}"""
    }

    /** Un tournoi toutes les quatre semaines : quatre simples et deux doubles, puis les cotes. */
    private val chronology by lazy {
        val monday = LocalDate.now().minusDays(LocalDate.now().dayOfWeek.value - 1L).minusWeeks(1)
        (0 until Matches / 6).flatMap { round ->
            val week = monday.minusWeeks(round * 4L)
            fun match(index: Int): String {
                val won = (round + index) % 3 != 0
                val single = index < 4
                val day = week.plusDays(if (index % 2 == 0) 6 else 5)
                val games = if (index == 1) "[[21,18],[17,21],[21,19]]" else "[[21,${12 + index}],[21,${10 + round % 9}]]"
                return """{"type":"match","day":"$day","won":${if (round == 1 && index == 5) null else won},"kind":"${if (single) "singles" else "doubles"}",
                    "side":"${if (won) "A" else "B"}","games":$games,"match":"m$round-$index","gender":"men","age":"U19","discipline":"SM U19",
                    "tournament":"${event(round)}"}"""
            }
            val rating = 1500 + (Matches / 6 - round) * 12.8 + if (round % 3 == 0) 0 else 14
            val provisional = round > Matches / 6 - 4
            (0 until 6).map(::match) + listOf(
                """{"type":"rating","week":"$week","pool":"singles","rating":$rating,"uncertainty":40,"played":4,"provisional":$provisional}""",
                """{"type":"rating","week":"$week","pool":"doubles","rating":${rating - 40},"uncertainty":55,"played":2,"provisional":$provisional}""",
            )
        }
    }

    private fun timeline(offset: Int, limit: Int): String {
        val next = (offset + limit).takeIf { it < chronology.size }
        return """{"snapshot":"$snapshot","next_offset":$next,"items":[${chronology.drop(offset).take(limit).joinToString(",")}]}"""
    }

    private val milestones: String
        get() {
            fun top(kind: String, rank: Int) = """{"kind":"$kind","pool":"singles","rank":$rank,"week":"2026-12-07","board":"MS",
                "title":{"fr":"Top ${if (kind == "top_10") 10 else 50}","en":"Top ${if (kind == "top_10") 10 else 50}"},"rating":null,"division":null}"""
            return """{"total":4,"next_offset":null,"items":[${top("top_10", 8)},${top("top_50", 8)},
                {"kind":"division_up","pool":"singles","rank":null,"week":"2026-11-09","board":null,"title":{"fr":"Division Or","en":"Gold division"},
                 "rating":1652.3,"division":{"tier":3,"name":{"fr":"Or","en":"Gold"}}},
                {"kind":"personal_best","pool":"singles","rank":null,"week":"2026-12-14","board":null,"title":{"fr":"Record personnel","en":"Personal best"},"rating":1768.4,"division":null}]}"""
        }

    private fun opponents(offset: Int): String {
        val rows = (offset + 1..minOf(offset + 30, 34)).joinToString(",") {
            """{"name":"${FakeSport.name(it + 1)}","id_bcr":"${FakeSport.id(it + 1)}","matches":${36 - it},"wins":${(36 - it) / 2},"losses":${36 - it - (36 - it) / 2},"last_day":"2026-12-06"}"""
        }
        return """{"total":34,"career":{"wins":50,"matches":84},"next_offset":${if (offset == 0) 30 else null},"opponents":[$rows]}"""
    }

    private fun duel(player: Int, opponent: Int): String {
        fun side(n: Int) = """[{"name":"${FakeSport.name(n)}","id_bcr":"${FakeSport.id(n)}"}]"""
        fun match(day: String, won: Boolean, other: String) = """{"title":${if (won) "\"Omnium fictif\"" else null},"day":"$day","discipline":"SM U19",
            "kind":"singles","gender":"men","age":"U19","side":"A","won":$won,"games":${if (won) "[[21,15],[18,21],[21,19]]" else "[[12,21],[17,21]]"},
            "sides":{"A":${side(player)},"B":$other},"match":"m1","tournament":"${FakeEvents.event(3)}"}"""
        return """{"career":{"wins":50,"matches":84},"opponent_career":{"wins":31,"matches":72},"summary":{"matches":3,"wins":2,"losses":1},
            "matches":[${match("2026-12-06", true, side(opponent))},${match("2026-10-11", false, """[{"name":null,"id_bcr":null,"hidden":true}]""")}]}"""
    }

    private fun position(n: Int): String {
        fun spot(board: String, scope: String, area: String?, rank: Int, of: Int) =
            """{"board":"$board","scope":"$scope","area":${area?.let { "\"$it\"" }},"age":null,"rank":$rank,"previous_rank":${rank + 2},"movement":"up","of":$of}"""
        return """{"as_of":"2026-12-20","snapshot":"essai-1","province":"QC","pools":[{"pool":"singles","board":"MS","state":"ranked"},{"pool":"doubles","board":"MD","state":"ranked"}],
            "positions":[${spot("MS", "canada", null, n, 120)},${spot("OM", "canada", null, n + 2, 120)},${spot("MS", "province", "QC", 12, 60)}],"national":[{"board":"MD","rank":41,"previous_rank":38,"points":2350.0,"week":"2026-51"},{"board":"MS","rank":18,"previous_rank":21,"points":4120.0,"week":"2026-51"}]}"""
    }

    /** La fiche 3 n’a ni cote ni match. La fiche 7 est Élite. */
    private fun card(n: Int): String {
        val who = """"ok":true,"id_bcr":"${FakeSport.id(n)}","name":"${FakeSport.name(n)}""""
        if (n == 3) return """{$who,"club":null,"city":null,"province":null,"ratings":[],"season":{"matches":0,"wins":0},"headline":null}"""
        val division = if (n == 7) """{"tier":6,"name":{"fr":"Élite","en":"Elite"}}""" else """{"tier":3,"name":{"fr":"Or","en":"Gold"}}"""
        return """{$who,"club":"Club fictif","city":"Sherbrooke","province":"QC",
            "ratings":[{"pool":"singles","rating":${1768.4 - n},"matches":84,"provisional":false,"division":$division},
              {"pool":"doubles","rating":1702.2,"matches":36,"provisional":false,"division":null},
              {"pool":"mixed","rating":1512,"matches":6,"provisional":true,"division":null}],
            "season":{"matches":52,"wins":34},
            "headline":{"label":{"fr":"#$n au Canada","en":"#$n in Canada"},"detail":{"fr":"Simple messieurs · Classement BCR","en":"Men’s singles · BCR ranking"}}}"""
    }
}
