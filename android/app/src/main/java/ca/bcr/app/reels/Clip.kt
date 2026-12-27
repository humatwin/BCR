package ca.bcr.app.reels

import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.data.LocalizedName
import ca.bcr.app.data.Lossy
import ca.bcr.app.players.PhotoLink
import java.util.concurrent.ConcurrentHashMap
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** Moment fort publié. Seule une réponse du serveur permet de l’afficher, même déjà gardé sur l’appareil. */
@Serializable
internal data class Clip(
    @SerialName("clip_id") val id: String,
    val title: LocalizedName,
    val caption: String? = null,
) {
    /** L’identifiant sert de nom de fichier et de lien : rien d’autre qu’un UUID n’est accepté. */
    val usable: Boolean get() = PhotoLink.isId(id)
}

internal object Clips : Lossy<Clip>(Clip.serializer())

@Serializable
internal class ClipsReply(@Serializable(with = Clips::class) val items: List<Clip> = emptyList())

internal enum class ClipPart(val code: String, val file: String) {
    Video("clip", "clip.mp4"),
    Poster("poster", "poster.webp"),
}

/**
 * Lien signé d’une partie d’un moment fort. Il vaut 60 secondes et n’est demandé que pour la vidéo
 * ouverte ou celles qui la suivent, jamais pour toute une rangée.
 */
internal class ClipLink(
    private val client: BcrClient,
    private val base: HttpUrl,
    private val now: () -> Long = System::currentTimeMillis,
) {
    @Serializable
    private class Reply(val url: String)

    private class Signed(val url: String, val at: Long)

    private val signed = ConcurrentHashMap<String, Signed>()

    suspend fun sign(id: String, part: ClipPart): String {
        if (!PhotoLink.isId(id)) throw Failure.Format()
        val key = "$id/${part.file}"
        signed[key]?.takeIf { now() - it.at < Fresh }?.let { return it.url }
        signed.values.removeIf { now() - it.at >= Fresh }
        val reply = client.edge(
            "bcr-media/bcr_highlight_url_v1", Reply.serializer(),
            mapOf("p_clip" to JsonPrimitive(id), "p_part" to JsonPrimitive(part.code)),
        )
        val url = accept(reply.url, id, part) ?: throw Failure.Format()
        signed[key] = Signed(url, now())
        return url
    }

    /** Seulement un lien signé du dossier des moments forts de ce projet, pour la partie demandée. */
    fun accept(address: String, id: String, part: ClipPart): String? = address.toHttpUrlOrNull()?.takeIf {
        it.isHttps && it.host == base.host && it.port == base.port && it.username.isEmpty() && it.password.isEmpty() &&
            it.encodedPath == path(id, part)
    }?.toString()

    /** Adresse sans signature : elle nomme l’affiche gardée sur l’appareil et n’ouvre rien à elle seule. */
    fun plain(id: String, part: ClipPart): String = base.newBuilder().encodedPath(path(id, part)).build().toString()

    private fun path(id: String, part: ClipPart) = "/storage/v1/object/sign/bcr-clips/$id/${part.file}"

    private companion object {
        /** Marge avant les 60 secondes du serveur. */
        const val Fresh = 45_000L
    }
}
