package ca.bcr.app

import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive

/**
 * Lectures publiques à la forme relevée sur staging. Tous les noms sont fictifs. L’identifiant 7
 * est le même joueur partout, pour vérifier la mise en évidence Élite d’une liste à l’autre.
 */
internal object FakeSport {
    private val first = listOf("Alix", "Camille", "Noa", "Sacha", "Charlie", "Dominique", "Maxime", "Morgan", "Eden", "Andréa")
    private val last = listOf("Exemple", "Tremblay-Essai", "Modèle", "Démo", "Fictif", "Spécimen", "Brouillon")
    private val provinces = listOf("QC", "ON", "BC", "AB")

    fun name(n: Int) = "${first[n % first.size]} ${last[n % last.size]}"
    fun id(n: Int) = "BCR-00000000-0000-4000-8000-%012d".format(n)

    fun reply(call: FakeBcr.Call): String? {
        fun text(key: String) = call.body[key]?.jsonPrimitive?.contentOrNull
        fun number(key: String) = call.body.getValue(key).jsonPrimitive.int
        return when (call.name) {
            "bcr_home_announcements_v1" -> if (text("p_locale") == "en") {
                """{"locale":"en","items":[{"id":"a1","title":"Season opener","body":"The first BCR tournament opens soon.",
                    "label":"News","locale":"en","link":{"kind":"url","target":"https://exemple.ca/tournoi"},"photo_id":null,"pinned":true}]}"""
            } else {
                """{"locale":"fr","items":[{"id":"a1","title":"Ouverture de la saison","body":"Le premier tournoi BCR ouvre bientôt.",
                    "label":"Nouvelle","locale":"fr","link":{"kind":"url","target":"https://exemple.ca/tournoi"},"photo_id":null,"pinned":true},
                    {"id":"a2","title":"Deuxième annonce","body":null,"label":null,"locale":"fr","link":null,"photo_id":null,"pinned":false}]}"""
            }
            "bcr_journal_home_v1" -> """{"next":{"month":"2027-01-01","days_left":5,
                "countdown":{"fr":"Le Journal de janvier paraît dans 5 jours","en":"The January Journal is out in 5 days"}},
                "latest":{"month":"2026-12-01","title":{"fr":"Un mois serré","en":"A tight month"},"fresh":false}}"""
            "bcr_journal_edition_v1" -> if (text("p_month") == "2026-12-01") edition else
                """{"ok":false,"code":"not_found","message":{"fr":"Introuvable","en":"Not found"}}"""
            "bcr_journal_archive_v1" -> if (number("p_offset") > 0) """{"items":[]}""" else """{"items":[
                {"month":"2026-12-01","month_name":{"fr":"décembre 2026","en":"December 2026"},"title":{"fr":"Un mois serré","en":"A tight month"},
                 "cover":{"player":{"id_bcr":"${id(7)}","name":"${name(7)}"}}},
                {"month":"2026-11-01","month_name":{"fr":"novembre 2026","en":"November 2026"},"title":{"fr":"Premiers titres","en":"First titles"},"cover":null}]}"""
            "bcr_ranking_filters_v1" -> """{"provinces":[{"province":"QC"},{"province":"ON"}],"ages":[{"age":"U15"},{"age":"U19"}]}"""
            "bcr_rankings_v1" -> rankings(text("p_board")!!, number("p_offset"), number("p_limit"), text("p_province"))
            "bcr_national_rankings_v1" -> national(number("p_offset"), number("p_limit"), text("p_province"))
            "bcr_find_profiles_v1" -> if (text("p_query") == "zzz") """{"items":[]}""" else players(number("p_offset"), number("p_limit"))
            "bcr_avatars_v1" -> """{"items":[{"id_bcr":"${id(1)}","avatar_url":null}]}"""
            "bcr_elite_players_v1" -> """{"items":[${
                call.body.getValue("p_players").jsonArray.map { it.jsonPrimitive.content }.filter { it == id(7) || it == id(1) }
                    .joinToString(",") { "\"$it\"" }
            }]}"""
            else -> null
        }
    }

    private const val TOTAL = 120

    private fun rankings(board: String, offset: Int, limit: Int, province: String?): String {
        val pair = board in listOf("MD", "WD", "XD")
        val general = board in listOf("OM", "OW")
        val rows = (offset + 1..minOf(offset + limit, TOTAL)).joinToString(",") { rank ->
            val movement = when (rank % 5) { 0 -> "new" to null; 1 -> "same" to rank; 2 -> "up" to rank + 3; 3 -> "down" to rank - 1; else -> "up" to rank + 1 }
            val rating = 1912.4 - rank * 6.3
            val division = """{"tier":${maxOf(1, 6 - rank / 20)},"name":{"fr":"Élite","en":"Elite"}}"""
            val people = if (pair) listOf(rank, rank + 200) else listOf(rank)
            """{"kind":"${if (pair) "pair" else "player"}","rank":$rank,"previous_rank":${movement.second},"movement":"${movement.first}",
                "id_bcr":"${id(rank)}","name":"${people.joinToString(" / ") { name(it) }}","province":"${province ?: provinces[rank % 4]}","rating":$rating,
                "matches":${15 + rank},"division":${if (pair || general) null else division},
                "players":${if (!pair) null else people.joinToString(",", "[", "]") { """{"id_bcr":"${id(it)}","name":"${name(it)}","rating":$rating,"division":$division}""" }}}"""
        }
        val next = if (offset + limit < TOTAL) offset + limit else null
        return """{"board":"$board","snapshot":"essai-1","as_of":"2026-12-20","rules":{"min_matches":15,"inactive_after_months":12},
            "total":$TOTAL,"next_offset":$next,"items":[$rows]}"""
    }

    private fun national(offset: Int, limit: Int, province: String?): String {
        val rows = (offset + 1..minOf(offset + limit, 60)).filter { province == null || it % 4 == 0 }.joinToString(",") { rank ->
            """{"rank":$rank,"previous_rank":$rank,"movement":"same","points":${42000 - rank * 310.5},"tournaments":${3 + rank % 6},
                "players":[{"name":"${name(rank)}","province":"${provinces[rank % 4]}","id_bcr":${if (rank % 2 == 0) null else "\"${id(rank)}\""}}]}"""
        }
        return """{"edition":901,"week":"51-2026","next_offset":${if (offset + limit < 60) offset + limit else null},"items":[$rows]}"""
    }

    private fun players(offset: Int, limit: Int): String {
        val rows = (offset + 1..minOf(offset + limit, 34)).joinToString(",") { n ->
            """{"kind":"${if (n == 3) "amateur" else "competition"}","name":"${name(n)}","id_bcr":"${id(n)}",
                "best_pool":${if (n == 3) null else "\"singles\""},"best_rating":${if (n == 3) null else 1820.6 - n},"tournaments":${if (n == 3) 0 else n}}"""
        }
        return """{"items":[$rows]}"""
    }

    private fun ranks(count: Int) = (1..count).joinToString(",", "[", "]") {
        """{"rank":$it,"previous_rank":${it + 1},"movement":"up","id_bcr":"${id(it)}","name":"${name(it)}","province":"${provinces[it % 4]}"}"""
    }

    private val edition get() = """{"ok":true,"edition":{"month":"2026-12-01","month_name":{"fr":"décembre 2026","en":"December 2026"},
        "title":{"fr":"Un mois serré","en":"A tight month"},"intro":{"fr":"Trois tournois et beaucoup de matchs en trois manches.","en":"Three tournaments and many three-game matches."},
        "matches":412,"cover":{"player":{"id_bcr":"${id(7)}","name":"${name(7)}"},"caption":{"fr":"Première place après sept victoires de suite.","en":"First place after seven wins in a row."},"clip":${FakeClips.clip(3)}},
        "mentions":[
          {"type":"most_active","title":{"fr":"Joueur le plus actif","en":"Most active player"},"rank":1,"players":[{"id_bcr":"${id(7)}","name":"${name(7)}"}],"detail":{"fr":"18 matchs","en":"18 matches"}},
          {"type":"most_active","title":{"fr":"Joueur le plus actif","en":"Most active player"},"rank":2,"players":[{"id_bcr":"${id(8)}","name":"${name(8)}"}],"detail":{"fr":"16 matchs","en":"16 matches"}},
          {"type":"closest_match","title":{"fr":"Match le plus serré","en":"Closest match"},"rank":1,
           "players":[{"id_bcr":"${id(2)}","name":"${name(2)}"},{"id_bcr":"${id(5)}","name":"${name(5)}"}],
           "games":[[21,19],[19,21],[24,22]],"winner":"A","match":{"event":"${FakeEvents.event(3)}","event_title":"Tournoi fictif","day":"2026-12-06","match":"m1","draw":"SM A"}}],
        "highlights":[{"id":"h1","clip":${FakeClips.clip(1)},"caption":{"fr":"La finale fictive","en":"The fictional final"}},{"id":"h2","clip":null},{"id":"h3","clip":${FakeClips.clip(2)}}],
        "rankings":{"elite":[{"board":"MS","board_name":{"fr":"Simple masculin","en":"Men's singles"},"total":120,"items":${ranks(5)}}],
          "provinces":[{"area":"QC","lists":[{"board":"MS","board_name":{"fr":"Simple masculin","en":"Men's singles"},"total":60,"items":${ranks(3)}}]}],
          "ages":[{"age":"U19","lists":[{"board":"WS","board_name":{"fr":"Simple féminin","en":"Women's singles"},"total":20,"items":${ranks(3)}}]}]}}}"""
}
