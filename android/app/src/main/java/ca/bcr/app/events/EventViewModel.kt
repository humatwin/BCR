package ca.bcr.app.events

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.people.PeopleStore
import ca.bcr.app.players.montrealToday
import java.time.LocalDate
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive

internal data class EventState(
    /** Connu dès l’ouverture depuis une liste, lu en premier depuis un lien. */
    val event: EventSummary? = null,
    val loading: Boolean = true,
    val failure: Failure? = null,
    /** Palmarès, à partir du 15e jour après la fin. */
    val winners: List<Winner>? = null,
    val days: List<EventStatus.Day> = emptyList(),
    val selected: String? = null,
    val day: EventDay? = null,
    val dayFailure: Failure? = null,
)

/** Un tournoi : ses journées pendant et juste après, puis son palmarès. */
internal class EventViewModel(
    private val client: BcrClient,
    private val people: PeopleStore,
    private val id: String,
    known: EventSummary?,
    private val now: () -> Long = System::currentTimeMillis,
    private val today: () -> LocalDate = ::montrealToday,
) : ViewModel() {
    private val current = MutableStateFlow(EventState(known))
    val state = current.asStateFlow()

    private var job: Job? = null
    private var readAt: Long? = null
    private var readOn: LocalDate? = null
    private var snapshot: String? = null
    /** Journées déjà lues dans l’instantané affiché : revenir à l’une d’elles ne redemande rien. */
    private val read = mutableMapOf<String, EventDay>()

    /** À l’affichage et au retour dans l’app. Une lecture vaut cinq minutes, ou jusqu’à minuit. */
    fun show() {
        if (job?.isActive == true) return
        val at = readAt
        if (at == null || now() - at >= Fresh || readOn != today()) load(quiet = at != null)
    }

    /** [quiet] garde l’écran affiché jusqu’à la nouvelle réponse. */
    fun load(quiet: Boolean = false) {
        job?.cancel()
        if (!quiet) current.update { EventState(it.event, selected = it.selected) }
        job = viewModelScope.launch {
            try {
                read()
            } catch (failure: Failure) {
                if (!quiet) current.update { it.copy(loading = false, failure = failure) }
            }
        }
    }

    private suspend fun read() {
        val day = today()
        val known = current.value.event
        val detail = if (known == null || known.over(day)) detail() else null
        val event = known ?: checkNotNull(detail).event
        if (event.over(day)) {
            val winners = checkNotNull(detail).winners
            current.value = EventState(event, loading = false, winners = winners)
            people.show(winners.flatMap { it.players }.map { it.id })
        } else {
            val status = client.call("bcr_event_status_v1", EventStatus.serializer(), mapOf("p_event" to JsonPrimitive(id)))
            snapshot = status.snapshot
            read.clear()
            val days = status.days
            val selected = current.value.selected?.takeIf { selected -> days.any { it.day == selected } }
                ?: (days.lastOrNull { it.total > 0 } ?: days.firstOrNull())?.day
            current.update {
                EventState(event, loading = false, days = days, selected = selected, day = it.day.takeIf { day -> day?.day == selected })
            }
        }
        readAt = now()
        readOn = day
        if (current.value.winners == null) current.value.selected?.let { readDay(it) }
    }

    private suspend fun detail() =
        client.call("bcr_event_v1", EventDetail.serializer(), mapOf("p_event" to JsonPrimitive(id)))

    fun select(day: String) {
        if (day == current.value.selected && current.value.dayFailure == null) return
        job?.cancel()
        val known = read[day]
        current.update { it.copy(selected = day, day = known, dayFailure = null) }
        if (known == null) job = viewModelScope.launch { readDay(day) }
    }

    private suspend fun readDay(day: String) {
        try {
            val found = matches(day)
            read[day] = found
            current.update { if (it.selected == day) it.copy(day = found, dayFailure = null) else it }
        } catch (failure: Failure) {
            current.update { if (it.selected == day) it.copy(day = null, dayFailure = failure) else it }
        }
    }

    private suspend fun matches(day: String): EventDay {
        val all = mutableListOf<DayMatch>()
        var offset = 0
        var restarts = 0
        while (true) {
            val page = client.call(
                "bcr_event_day_v1", DayPage.serializer(),
                mapOf(
                    "p_event" to JsonPrimitive(id), "p_day" to JsonPrimitive(day), "p_status" to JsonNull,
                    "p_limit" to JsonPrimitive(100), "p_offset" to JsonPrimitive(offset),
                ),
            )
            // Une nouvelle collecte pendant la lecture : cette journée se relit en entier.
            if (offset > 0 && page.snapshot != snapshot && restarts++ < 3) {
                snapshot = page.snapshot
                all.clear()
                offset = 0
                continue
            }
            snapshot = page.snapshot
            all += page.items
            val next = page.next ?: return EventDay(day, page.collection, all)
            if (next <= offset || next > Most) throw Failure.Format()
            offset = next
        }
    }

    private companion object {
        const val Fresh = 5 * 60_000L
        const val Most = 10_000
    }
}

internal sealed interface MatchState {
    data object Loading : MatchState
    data class Failed(val failure: Failure) : MatchState
    data class Ready(val sheet: MatchSheet) : MatchState
}

internal class MatchViewModel(
    private val client: BcrClient,
    private val people: PeopleStore,
    private val ref: MatchRef,
) : ViewModel() {
    private val current = MutableStateFlow<MatchState>(MatchState.Loading)
    val state = current.asStateFlow()
    private var job: Job? = null

    init { load() }

    fun load() {
        job?.cancel()
        current.value = MatchState.Loading
        job = viewModelScope.launch {
            current.value = try {
                val sheet = client.call(
                    "bcr_match_v1", MatchSheet.serializer(),
                    mapOf("p_event" to JsonPrimitive(ref.event), "p_day" to JsonPrimitive(ref.day), "p_match" to JsonPrimitive(ref.match)),
                )
                people.show(sheet.players)
                MatchState.Ready(sheet)
            } catch (failure: Failure) {
                MatchState.Failed(failure)
            }
        }
    }
}
