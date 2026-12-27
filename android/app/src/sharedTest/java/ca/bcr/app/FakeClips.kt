package ca.bcr.app

import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive

/** Moments forts fictifs. Aucun n’est publié tant qu’un test ne le demande pas. */
internal class FakeClips {
    var published = 0
    /** Retirés depuis la lecture de la liste : leur signature est refusée. */
    val removed = mutableSetOf<String>()

    fun reply(call: FakeBcr.Call): Pair<Int, String>? = when (call.name) {
        "bcr_highlights_v1" -> 200 to """{"ok":true,"items":[${(1..published).joinToString(",") { clip(it) }}],"next":null}"""
        "bcr_highlight_url_v1" -> {
            val id = call.body.getValue("p_clip").jsonPrimitive.contentOrNull
            val file = if (call.body.getValue("p_part").jsonPrimitive.contentOrNull == "poster") "poster.webp" else "clip.mp4"
            if (id in removed) 404 to """{"ok":false,"code":"highlight_unavailable"}"""
            else 200 to """{"ok":true,"url":"https://essai.supabase.co/storage/v1/object/sign/bcr-clips/$id/$file?token=essai","expires_in":60}"""
        }
        else -> null
    }

    companion object {
        fun id(n: Int) = "0a341806-b0fe-4c76-821b-6872a3fde9%02d".format(n)
        fun title(n: Int) = "Échange fictif $n"
        fun clip(n: Int) = """{"clip_id":"${id(n)}","title":{"fr":"${title(n)}","en":"Fictional rally $n"},"caption":"Joueur A et Joueur B","duration_ms":12000}"""
    }
}
