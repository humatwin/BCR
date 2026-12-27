package ca.bcr.app.rankings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.data.Page
import ca.bcr.app.data.Pager
import ca.bcr.app.people.PeopleStore
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive

internal class RankingsViewModel(
    private val client: BcrClient,
    people: PeopleStore,
    private val now: () -> Long = System::currentTimeMillis,
) : ViewModel() {
    private val chosen = MutableStateFlow(Choice())
    val choice = chosen.asStateFlow()

    private val available = MutableStateFlow(RankingFilters())
    val filters = available.asStateFlow()

    private val bcr = Pager<RankingItem, RankingsHead>(viewModelScope) { page ->
        people.show(page.flatMap { row -> row.members.map { it.id } })
    }
    private val canada = Pager<NationalItem, NationalHead>(viewModelScope) { page ->
        people.show(page.flatMap { row -> row.players.map { it.id } })
    }
    val rating = bcr.state
    val national = canada.state

    private var filtersOf: Board? = null
    private var filtersJob: Job? = null
    private var loadedAt: Long? = null

    /** À l’affichage : première lecture, puis relecture si la liste a plus de 30 minutes. */
    fun show() {
        if (loadedAt?.let { now() - it < Fresh } != true) load()
    }

    /** Liste BCR demandée par une alerte. */
    fun open(board: Board) = choose(Choice(Source.Bcr, board))
    fun choose(source: Source) = choose(chosen.value.with(source))
    fun choose(board: Board) = choose(chosen.value.with(board))
    fun chooseProvince(code: String?) = choose(chosen.value.copy(province = code))
    fun chooseAge(age: String?) = choose(chosen.value.copy(age = age))

    private fun choose(next: Choice) {
        if (next == chosen.value) return
        chosen.value = next
        load()
    }

    fun load() {
        loadedAt = now()
        val query = chosen.value
        when (query.source) {
            Source.Bcr -> {
                canada.clear()
                loadFilters(query.board)
                bcr.load { offset, head -> rating(query, offset, head) }
            }
            Source.Canada -> {
                bcr.clear()
                canada.load { offset, head -> national(query, offset, head) }
            }
        }
    }

    fun more() = if (chosen.value.source == Source.Bcr) bcr.more() else canada.more()

    /** Lus en même temps que la liste et une seule fois par discipline. Leur échec ne la bloque pas. */
    private fun loadFilters(board: Board) {
        if (filtersOf == board) return
        filtersJob?.cancel()
        filtersOf = board
        available.value = RankingFilters()
        filtersJob = viewModelScope.launch {
            try {
                available.value = client.call(
                    "bcr_ranking_filters_v1", RankingFilters.serializer(), mapOf("p_board" to JsonPrimitive(board.name)),
                )
            } catch (_: Failure) {
                filtersOf = null
            }
        }
    }

    private suspend fun rating(query: Choice, offset: Int, head: RankingsHead?): Page<RankingItem, RankingsHead> {
        val page = client.call(
            "bcr_rankings_v1", RankingsPage.serializer(),
            mapOf(
                "p_board" to JsonPrimitive(query.board.name),
                "p_scope" to JsonPrimitive(if (query.province == null) "canada" else "province"),
                "p_area" to JsonPrimitive(query.province),
                "p_age" to JsonPrimitive(query.age),
                "p_limit" to JsonPrimitive(Size),
                "p_offset" to JsonPrimitive(offset),
                "p_snapshot" to JsonPrimitive(head?.snapshot),
            ),
        )
        return Page(RankingsHead(page.snapshot, page.asOf, page.rules ?: RankingRules()), page.items, page.next)
    }

    private suspend fun national(query: Choice, offset: Int, head: NationalHead?): Page<NationalItem, NationalHead> {
        val page = client.call(
            "bcr_national_rankings_v1", NationalPage.serializer(),
            mapOf(
                "p_board" to JsonPrimitive(query.board.name),
                "p_province" to JsonPrimitive(query.province),
                "p_limit" to JsonPrimitive(Size),
                "p_offset" to JsonPrimitive(offset),
                "p_edition" to (head?.edition?.let { JsonPrimitive(it) } ?: JsonNull),
            ),
        )
        return Page(NationalHead(page.edition, page.week), page.items, page.next)
    }

    private companion object {
        const val Size = 50
        const val Fresh = 30 * 60_000L
    }
}
