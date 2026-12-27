package ca.bcr.app.players

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.R
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.data.Items
import ca.bcr.app.data.LocalizedName
import ca.bcr.app.data.Lossy
import ca.bcr.app.data.Page
import ca.bcr.app.data.Pager
import ca.bcr.app.people.PeopleStore
import ca.bcr.app.welcome.Message
import ca.bcr.app.welcome.message
import java.time.LocalDate
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.plus
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive

internal enum class Tab { Photos, Progress, Matches, HeadToHead, Ranks }

/** Édition du Journal où la fiche paraît. Le texte du badge vient du serveur. */
@Serializable
internal data class Appearance(val month: String, val badge: LocalizedName, val cover: Boolean? = null)

@Serializable
internal class AppearancePage(@Serializable(with = AppearanceList::class) val items: List<Appearance> = emptyList())

internal object AppearanceList : Lossy<Appearance>(Appearance.serializer())

internal data class PlayerState(
    val profile: Profile? = null,
    val failure: Message? = null,
    val refreshing: Boolean = false,
    /** Discipline touchée, sinon celle que la fiche propose. */
    val chosen: Pool? = null,
    val season: Season? = null,
    val badges: List<Appearance> = emptyList(),
    val history: History = History(),
    val reading: Boolean = false,
    val historyFailure: Message? = null,
    /** Nombre de matchs demandés à l’écran, tournois entiers compris. */
    val shown: Int = 0,
    val titles: Map<String, String> = emptyMap(),
    /** `null` avant la réponse. */
    val milestones: List<Milestone>? = null,
    val milestonesFailed: Boolean = false,
) {
    val pool: Pool get() = chosen ?: profile?.mainPool ?: Pool.Singles

    /** Tournois à montrer : jamais une moitié de tournoi. */
    val visible: List<Tournament>
        get() {
            var seen = 0
            return history.tournaments.takeWhile { group -> (seen < shown).also { seen += group.matches.size } }
        }
    val more: Boolean get() = !history.complete || visible.size < history.tournaments.size
}

@Serializable
private class EventTitle(val id: String, val title: String)

@Serializable
private class Media(@SerialName("media_id") val id: String? = null)

internal suspend fun BcrClient.profile(player: String): Profile =
    call("bcr_profile_v1", Profile.serializer(), mapOf("p_player" to JsonPrimitive(player)))

/** Une fiche inconnue, masquée ou suspendue répond « unavailable » : l’app a son propre texte. */
internal fun Failure.aboutPlayer(): Message =
    if (this is Failure.Refused && code == "unavailable") Message.Local(R.string.player_unavailable) else message()

/** Une fiche. Chaque onglet lit ses données la première fois qu’il s’ouvre. */
internal class PlayerViewModel(
    private val client: BcrClient,
    private val people: PeopleStore,
    val player: String,
    private val today: () -> LocalDate = ::montrealToday,
) : ViewModel() {
    private val current = MutableStateFlow(PlayerState())
    val state = current.asStateFlow()

    private val album = Pager<String, Unit>(viewModelScope)
    val photos = album.state
    private val rivals = Pager<Opponent, Unit>(viewModelScope) { page -> people.show(page.map { it.id }) }
    val opponents = rivals.state

    private val id = mapOf("p_player" to JsonPrimitive(player))
    private var round: CoroutineScope = viewModelScope + SupervisorJob(viewModelScope.coroutineContext.job)
    private var loading: Job? = null
    private var tab: Tab? = null
    private val opened = mutableSetOf<Tab>()
    private var turn = Mutex()

    init {
        load()
        // « À propos » enregistré ailleurs : la fiche relit ses champs.
        viewModelScope.launch { people.edits.collect { if (it == player) load() } }
    }

    /** Relit tout. Une panne pendant l’actualisation garde ce qui est déjà à l’écran. */
    fun load() {
        loading?.cancel()
        current.update { if (it.profile == null) PlayerState() else it.copy(refreshing = true) }
        loading = viewModelScope.launch {
            val profile = try {
                client.profile(player)
            } catch (failure: Failure) {
                current.update {
                    // Une fiche retirée ne reste pas affichée.
                    if (it.profile == null || failure is Failure.Refused) PlayerState(failure = failure.aboutPlayer())
                    else it.copy(refreshing = false)
                }
                return@launch
            }
            round.cancel()
            round = viewModelScope + SupervisorJob(viewModelScope.coroutineContext.job)
            turn = Mutex()
            opened.clear()
            current.update { PlayerState(profile = profile, chosen = it.chosen) }
            people.show(listOf(player))
            tab?.let(::open)
            round.launch { loadBadges() }
            loadSeason()
        }
    }

    fun choose(pool: Pool) = current.update { it.copy(chosen = pool) }

    fun open(tab: Tab) {
        this.tab = tab
        if (current.value.profile == null || !opened.add(tab)) return
        when (tab) {
            Tab.Photos -> loadPhotos()
            Tab.Progress -> {
                readAll()
                loadMilestones()
            }
            Tab.Matches -> moreMatches()
            Tab.HeadToHead -> loadOpponents()
            Tab.Ranks -> Unit
        }
    }

    // Chronologie

    /** Vingt matchs de plus : d’abord ceux qui sont déjà lus. */
    fun moreMatches() {
        val now = current.value
        if (now.reading && now.shown > 0) return
        // Après un échec, le même toucher réessaie sans sauter de matchs.
        val target = if (now.shown > 0 && now.visible.sumOf { it.matches.size } < now.shown) now.shown else now.shown + Step
        current.update { it.copy(shown = target) }
        read({ history -> history.tournaments.sumOf { it.matches.size } >= target }) { loadTitles() }
    }

    fun readAll() = read({ false })

    private fun loadSeason() {
        val year = today().year
        val start = "$year-01-01"
        read({ it.covers(start) }) {
            // Un bilan partiel tromperait : rien si le 1er janvier n’est pas atteint.
            current.update { if (it.history.covers(start)) it.copy(season = Season.of(it.history.matches, year)) else it }
        }
    }

    /** Une lecture à la fois, par pages de 50, jusqu’à [enough] ou 20 pages. */
    private fun read(enough: (History) -> Boolean, then: suspend () -> Unit = {}) {
        val turn = turn
        round.launch {
            val failure = turn.withLock {
                current.update { it.copy(reading = true, historyFailure = null) }
                val failure = try { scan(enough); null } catch (failure: Failure) { failure }
                current.update { it.copy(reading = false, historyFailure = failure?.message()) }
                failure
            }
            if (failure == null) then()
        }
    }

    private suspend fun scan(enough: (History) -> Boolean) {
        repeat(Pages) {
            val history = current.value.history
            val next = history.next
            if (next == null || enough(history)) return
            val read = try {
                history + client.call(
                    "bcr_profile_timeline_v1", TimelinePage.serializer(),
                    id + mapOf(
                        "p_limit" to JsonPrimitive(PageSize), "p_offset" to JsonPrimitive(next),
                        "p_snapshot" to JsonPrimitive(history.snapshot),
                    ),
                )
            } catch (failure: Failure) {
                // Les données ont changé entre deux pages : la lecture repart du début.
                if (history.snapshot == null || !failure.outdated) throw failure
                History()
            }
            current.update { it.copy(history = read) }
        }
    }

    private val Failure.outdated: Boolean
        get() = (this is Failure.Refused && code == "conflict") || (this is Failure.Http && status == 409)

    /** Noms des tournois à l’écran, 100 au plus par appel. Sans réponse, « Tournoi » reste affiché. */
    private suspend fun loadTitles() {
        val now = current.value
        now.visible.mapNotNull { it.id }.distinct().filter { it !in now.titles }.chunked(TitlesLimit).forEach { batch ->
            try {
                val found = client.call(
                    "bcr_event_titles_v1", Items.serializer(EventTitle.serializer()),
                    mapOf("p_events" to JsonArray(batch.map(::JsonPrimitive))),
                ).items.associate { it.id to it.title }
                current.update { it.copy(titles = it.titles + found) }
            } catch (_: Failure) {
            }
        }
    }

    // Lectures secondaires : leur échec ne cache pas la fiche.

    private suspend fun loadBadges() {
        try {
            val badges = client.call("bcr_journal_player_v1", AppearancePage.serializer(), id).items
            current.update { it.copy(badges = badges) }
        } catch (_: Failure) {
        }
    }

    private fun loadMilestones() {
        round.launch {
            try {
                val items = client.call(
                    "bcr_player_milestones_v1", MilestonesPage.serializer(),
                    id + mapOf("p_limit" to JsonPrimitive(PageSize), "p_offset" to JsonPrimitive(0)),
                ).items.collapsed()
                current.update { it.copy(milestones = items, milestonesFailed = false) }
            } catch (_: Failure) {
                current.update { it.copy(milestonesFailed = true) }
            }
        }
    }

    fun loadPhotos() = album.load { offset, _ ->
        val items = client.call(
            "bcr_player_media_v1", Items.serializer(Media.serializer()),
            id + mapOf("p_limit" to JsonPrimitive(PageSize), "p_offset" to JsonPrimitive(offset)),
        ).items
        Page(Unit, items.mapNotNull { it.id }.filter(PhotoLink::isId), if (items.size == PageSize) offset + PageSize else null)
    }

    fun morePhotos() = album.more()

    fun loadOpponents() = rivals.load { offset, _ ->
        val page = client.call(
            "bcr_head_to_head_v1", OpponentsPage.serializer(),
            id + mapOf("p_limit" to JsonPrimitive(OpponentsSize), "p_offset" to JsonPrimitive(offset)),
        )
        Page(Unit, page.opponents, page.next)
    }

    fun moreOpponents() = rivals.more()

    private companion object {
        const val PageSize = 50
        const val Pages = 20
        const val Step = 20
        const val TitlesLimit = 100
        const val OpponentsSize = 30
    }
}
