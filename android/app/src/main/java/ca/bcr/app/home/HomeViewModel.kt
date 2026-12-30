package ca.bcr.app.home

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.data.Items
import ca.bcr.app.data.SecretStore
import ca.bcr.app.events.eventId
import ca.bcr.app.journal.JournalHome
import ca.bcr.app.players.isPlayerId
import ca.bcr.app.reels.Clip
import ca.bcr.app.reels.ClipsReply
import java.net.URI
import java.net.URISyntaxException
import java.util.Base64
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive

/** Annonce « à la une » publiée par l’administrateur, servie dans la langue demandée si elle existe. */
@Serializable
internal data class Announcement(
    val id: String,
    val title: String,
    val body: String? = null,
    val label: String? = null,
    val locale: String? = null,
    val link: Link? = null,
    @SerialName("photo_id") val photo: String? = null,
    @SerialName("starts_at") val startsAt: String? = null,
) {
    @Serializable
    data class Link(val kind: String? = null, val target: String? = null)

    /**
     * Page web à ouvrir, `https` seulement. Un lien inutilisable laisse l’annonce sans invitation.
     */
    val web: String?
        get() {
            val target = link?.takeIf { it.kind == "url" }?.target?.trim() ?: return null
            val uri = try { URI(target) } catch (_: URISyntaxException) { return null }
            return target.takeIf { uri.scheme == "https" && uri.host != null && uri.userInfo == null }
        }

    /** Fiche à ouvrir. */
    val player: String?
        get() = link?.takeIf { it.kind == "player" }?.target?.trim()?.takeIf(::isPlayerId)

    val event: String?
        get() = link?.takeIf { it.kind == "event" }?.let { eventId(it.target) }

    /** Faux pour une annonce qui offre une fonction absente d’Android. */
    val here: Boolean get() = id !in Elsewhere

    companion object {
        /** « Analyse IA » : l’Analyste n’existe que sur iPhone. À retirer quand Android l’aura. */
        const val Analyst = "c81639d3-e4b6-43aa-b899-43601c236964"
        private val Elsewhere = setOf(Analyst)
    }
}

internal data class HomeState(
    val announcements: List<Announcement> = emptyList(),
    val photos: Map<String, ByteArray> = emptyMap(),
    val journal: JournalHome = JournalHome(),
    val clips: List<Clip> = emptyList(),
    val refreshing: Boolean = false,
    /** Édition toute fraîche à ouvrir d’elle-même, une seule fois par appareil. */
    val opening: String? = null,
    /** Moment fort demandé par une alerte. */
    val clip: String? = null,
)

/** Sans réponse, l’accueil garde ce qu’il connaît ou présente BCR : il n’affiche jamais d’erreur. */
internal class HomeViewModel(
    private val client: BcrClient,
    private val secrets: SecretStore,
    private val disk: CoroutineDispatcher,
    private val now: () -> Long = System::currentTimeMillis,
) : ViewModel() {
    private val current = MutableStateFlow(HomeState())
    val state = current.asStateFlow()

    private var locale: String? = null
    private var newsAt: Long? = null
    private var journalAt: Long? = null
    private var clipsAt: Long? = null
    private var news: Job? = null
    private var journal: Job? = null
    private var clips: Job? = null
    private var pull: Job? = null
    private val asked = mutableSetOf<String>()

    /** À l’affichage et au changement de langue. Une réponse vaut cinq minutes pour sa langue. */
    fun show(locale: String) {
        if (this.locale != locale) {
            this.locale = locale
            news?.cancel()
            news = null
            newsAt = null
            current.update { it.copy(announcements = emptyList()) }
        }
        if (!fresh(newsAt)) loadNews(locale)
        if (!fresh(journalAt)) loadJournal()
        if (!fresh(clipsAt)) loadClips()
    }

    fun refresh() {
        val locale = locale ?: return
        if (pull?.isActive == true) return
        current.update { it.copy(refreshing = true) }
        pull = viewModelScope.launch {
            joinAll(loadNews(locale), loadJournal(), loadClips())
            current.update { it.copy(refreshing = false) }
        }
    }

    /**
     * Photo de l’annonce à l’écran. Le serveur ne sait pas encore les joindre à la liste : seule la
     * carte affichée demande la sienne, une fois.
     */
    fun showPhoto(id: String) {
        if (id in current.value.photos || !asked.add(id)) return
        viewModelScope.launch {
            try {
                val reply = client.call(
                    "bcr_announcement_photo_v1", Photo.serializer(), mapOf("p_photo" to JsonPrimitive(id)),
                )
                val bytes = Base64.getMimeDecoder().decode(reply.jpeg)
                current.update { it.copy(photos = it.photos + (id to bytes)) }
            } catch (_: Failure) {
            } catch (_: IllegalArgumentException) {
            } finally {
                asked -= id
            }
        }
    }

    fun opened() = current.update { it.copy(opening = null) }

    /** Une vidéo retirée depuis l’alerte laisse simplement l’accueil. */
    fun openClip(id: String) {
        viewModelScope.launch {
            if (current.value.clips.none { it.id == id }) loadClips().join()
            if (current.value.clips.any { it.id == id }) current.update { it.copy(clip = id) }
        }
    }

    fun clipOpened() = current.update { it.copy(clip = null) }

    private fun loadNews(locale: String): Job = news?.takeIf { it.isActive } ?: viewModelScope.launch {
        try {
            val items = client.call(
                "bcr_home_announcements_v1", Items.serializer(Announcement.serializer()),
                mapOf("p_locale" to JsonPrimitive(locale)),
            ).items.filter(Announcement::here).take(Limit)
            newsAt = now()
            val used = items.mapNotNull { it.photo }.toSet()
            current.update { it.copy(announcements = items, photos = it.photos.filterKeys(used::contains)) }
        } catch (_: Failure) {
        }
    }.also { news = it }

    private fun loadJournal(): Job = journal?.takeIf { it.isActive } ?: viewModelScope.launch {
        try {
            val home = client.call("bcr_journal_home_v1", JournalHome.serializer())
            journalAt = now()
            current.update { it.copy(journal = home) }
            val month = (home.card as? JournalHome.Card.Fresh)?.latest?.month ?: return@launch
            if (withContext(disk) { secrets.read(Opened) } == month) return@launch
            // Retenu avant l’ouverture : une panne de rangement ne doit pas la répéter sans fin.
            withContext(disk) { secrets.write(Opened, month) }
            current.update { it.copy(opening = month) }
        } catch (_: Failure) {
        }
    }.also { journal = it }

    private fun loadClips(): Job = clips?.takeIf { it.isActive } ?: viewModelScope.launch {
        try {
            val items = client.call("bcr_highlights_v1", ClipsReply.serializer(), mapOf("p_limit" to JsonPrimitive(4))).items
            clipsAt = now()
            current.update { it.copy(clips = items.filter(Clip::usable)) }
        } catch (_: Failure) {
        }
    }.also { clips = it }

    private fun fresh(at: Long?) = at != null && now() - at < Fresh

    @Serializable
    private class Photo(val jpeg: String)

    companion object {
        /** Dernière édition ouverte d’elle-même sur cet appareil. */
        const val Opened = "journal"
        private const val Limit = 10
        private const val Fresh = 5 * 60_000L
    }
}
