package ca.bcr.app.data

import java.util.Base64
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject

/** Jetons d’une session Supabase. `toString` ne les révèle jamais. */
@Serializable
internal data class Session(val access: String, val refresh: String, val expiresAt: Long) {
    /** Identité locale seulement. Le serveur revérifie toujours les droits. */
    val user: String? get() = claim("sub")
    val email: String? get() = claim("email")

    private fun claim(name: String): String? = try {
        val payload = String(Base64.getUrlDecoder().decode(access.split('.')[1]), Charsets.UTF_8)
        (BcrJson.parseToJsonElement(payload).jsonObject[name] as? JsonPrimitive)
            ?.contentOrNull?.takeIf { it.isNotBlank() }
    } catch (_: RuntimeException) {
        null
    }

    override fun toString() = "Session"
}
