package ca.bcr.app.live

import androidx.lifecycle.ViewModel
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Diffusion de BCR sur YouTube, programmée ou en cours. Le pointage vient de la table, pas de l’app. */
@Serializable
internal data class Live(
    val id: String,
    val title: String,
    @SerialName("youtube_id") val youtube: String? = null,
    val status: String,
    @SerialName("player_a") val a: String = "",
    @SerialName("player_b") val b: String = "",
    @SerialName("score_a") val pointsA: Int = 0,
    @SerialName("score_b") val pointsB: Int = 0,
    @SerialName("games_a") val gamesA: Int = 0,
    @SerialName("games_b") val gamesB: Int = 0,
    /** `a` ou `b` : joueur au service. */
    val server: String? = null,
    /** Pointage affiché à l’antenne. */
    val board: Boolean = false,
) {
    /** Exactement onze caractères sûrs : cet identifiant entre dans une page web. */
    val video: String? get() = youtube?.takeIf(id11::matches)
    /** « En direct » seulement quand l’administrateur l’a déclaré. */
    val onAir: Boolean get() = status == "live"
    val watchable: Boolean get() = video != null && (onAir || status == "scheduled")
}

private val id11 = Regex("[A-Za-z0-9_-]{11}")

@Serializable
internal class LiveReply(val live: Live? = null)

internal data class LiveState(
    val live: Live? = null,
    /** Sans nouvelle récente du serveur, l’accueil n’annonce plus de direct. */
    val fresh: Boolean = false,
    /** Une première réponse est arrivée : sans live, il est alors vraiment terminé. */
    val known: Boolean = false,
    val hidden: String? = null,
) {
    val banner: Live? get() = live?.takeIf { fresh && it.id != hidden }
}

internal class LiveViewModel(private val client: BcrClient) : ViewModel() {
    private val current = MutableStateFlow(LiveState())
    val state = current.asStateFlow()

    /** Tant que l’écran est visible : chaque minute sur l’accueil, toutes les 15 secondes au direct. */
    suspend fun follow(period: Long): Nothing {
        while (true) {
            read()
            delay(period)
        }
    }

    private suspend fun read() {
        try {
            val live = client.call("bcr_live_v1", LiveReply.serializer()).live?.takeIf { it.watchable }
            current.update { it.copy(live = live, fresh = true, known = true) }
        } catch (_: Failure) {
            // Une coupure ne prouve pas la fin : la vidéo ouverte continue.
            current.update { it.copy(fresh = false) }
        }
    }

    fun hide() = current.update { it.copy(hidden = it.live?.id) }
}

/** Page du lecteur YouTube. Domaine sans témoin de suivi avant la lecture. */
internal object Player {
    fun page(video: String, origin: String): String {
        require(id11.matches(video))
        val source = "https://www.youtube-nocookie.com/embed/$video?playsinline=1&amp;autoplay=1&amp;rel=0&amp;origin=$origin"
        return """<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
            <style>html,body{margin:0;height:100%;background:#000}iframe{position:absolute;inset:0;width:100%;height:100%;border:0}</style>
            </head><body><iframe src="$source" allow="autoplay; encrypted-media; picture-in-picture; fullscreen"
            allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>"""
    }

    private val hosts = listOf("youtube-nocookie.com", "youtube.com", "googlevideo.com", "ytimg.com")

    /** Seuls hôtes ouverts dans la vue. Tout autre lien touché passe par le navigateur. */
    fun allows(host: String?): Boolean {
        val name = host?.lowercase() ?: return false
        return hosts.any { name == it || name.endsWith(".$it") }
    }
}
