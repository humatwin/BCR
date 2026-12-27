package ca.bcr.app.events

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Items
import ca.bcr.app.data.Page
import ca.bcr.app.data.Pager
import ca.bcr.app.players.montrealToday
import java.time.LocalDate
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive

/** Circuits principaux d’abord, ou tous les tournois. */
internal enum class Scope(val code: String) { Main("main"), All("all") }

/** Calendrier et recherche. Les favoris viennent de l’appareil et ne demandent rien au serveur. */
internal class EventsViewModel(
    private val client: BcrClient,
    private val today: () -> LocalDate = ::montrealToday,
) : ViewModel() {
    private val typed = MutableStateFlow("")
    val query = typed.asStateFlow()
    private val chosen = MutableStateFlow(Scope.Main)
    val scope = chosen.asStateFlow()
    private val starred = MutableStateFlow(false)
    val favorites = starred.asStateFlow()
    private val pager = Pager<EventSummary, LocalDate>(viewModelScope)
    /** L’en-tête est la date du calendrier lu : « à venir » se compte à partir d’elle. */
    val results = pager.state
    private var asked: Request? = null
    private var pause: Job? = null

    private data class Request(val term: String?, val scope: Scope, val today: LocalDate)

    /** À l’affichage, puis au retour dans l’app : un nouveau jour déplace les tournois à venir. */
    fun show() = ask()

    fun type(text: String) {
        typed.value = text
        ask(wait = text.isNotEmpty())
    }

    fun choose(scope: Scope) {
        chosen.value = scope
        ask()
    }

    fun star() {
        starred.value = !starred.value
        ask()
    }

    fun load() {
        asked = null
        ask()
    }

    fun more() = pager.more()

    private fun ask(wait: Boolean = false) {
        if (starred.value) return
        val request = Request(term(typed.value), chosen.value, today())
        if (request == asked) return
        asked = request
        pause?.cancel()
        pause = viewModelScope.launch {
            if (wait) delay(350)
            search(request)
        }
    }

    private fun search(request: Request) = pager.load { offset, _ ->
        val items = mutableListOf<EventSummary>()
        do {
            val page = client.call(
                "bcr_find_events_v3", Items.serializer(EventSummary.serializer()),
                mapOf(
                    "p_query" to (request.term?.let(::JsonPrimitive) ?: JsonNull), "p_scope" to JsonPrimitive(request.scope.code),
                    "p_limit" to JsonPrimitive(Size), "p_offset" to JsonPrimitive(offset + items.size),
                ),
            ).items
            items += page
        } while (page.size == Size && items.size < Most && Calendar.isPartial(page, request.today))
        Page(request.today, items, if (items.size % Size == 0 && items.isNotEmpty()) offset + items.size else null)
    }

    companion object {
        private const val Size = 50
        private const val Most = 1_000

        /** Deux caractères au minimum, comme le serveur. En dessous, le calendrier entier. */
        fun term(text: String): String? = text.trim().takeIf { it.codePointCount(0, it.length) >= 2 }
    }
}
