package ca.bcr.app.players

import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import java.util.UUID
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/**
 * Aperçu filigrané d’une photo publiée. Le lien signé vaut 60 secondes et concerne une seule photo :
 * il est demandé quand la personne ouvre cette photo, jamais pour toute la grille.
 */
internal class PhotoLink(private val client: BcrClient, private val base: HttpUrl) {
    @Serializable
    private class Signed(val url: String)

    suspend fun open(id: String): String {
        val signed = client.edge(
            "bcr-web/bcr_media_url_v1", Signed.serializer(),
            mapOf("p_media" to JsonPrimitive(id), "p_size" to JsonPrimitive("large")),
        )
        return accept(signed.url, id) ?: throw Failure.Format()
    }

    /** Seulement un lien signé du dossier d’aperçus de ce projet, pour la photo demandée. */
    fun accept(address: String, id: String): String? = address.toHttpUrlOrNull()?.takeIf {
        it.isHttps && it.host == base.host && it.port == base.port && it.username.isEmpty() && it.password.isEmpty() &&
            it.encodedPath == "/storage/v1/object/sign/bcr-previews/$id/watermarked"
    }?.toString()

    companion object {
        fun isId(text: String): Boolean = try {
            UUID.fromString(text).toString() == text
        } catch (_: IllegalArgumentException) {
            false
        }
    }
}
