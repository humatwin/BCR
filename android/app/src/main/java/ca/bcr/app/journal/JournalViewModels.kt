package ca.bcr.app.journal

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.data.Items
import ca.bcr.app.data.Page
import ca.bcr.app.data.Pager
import ca.bcr.app.people.PeopleStore
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonPrimitive

internal sealed interface EditionState {
    data object Loading : EditionState
    /** Pas encore parue ou retirée : un état normal, pas une panne. */
    data object Missing : EditionState
    data class Failed(val failure: Failure) : EditionState
    data class Ready(val edition: JournalEdition) : EditionState
}

internal class EditionViewModel(
    private val client: BcrClient,
    private val people: PeopleStore,
    private val month: String,
) : ViewModel() {
    private val current = MutableStateFlow<EditionState>(EditionState.Loading)
    val state = current.asStateFlow()
    private var job: Job? = null

    init { load() }

    fun load() {
        job?.cancel()
        current.value = EditionState.Loading
        job = viewModelScope.launch {
            current.value = try {
                val edition = client.call(
                    "bcr_journal_edition_v1", JournalEditionReply.serializer(), mapOf("p_month" to JsonPrimitive(month)),
                ).edition
                people.show(listOf(edition.cover?.player?.id) + edition.mentions.flatMap { it.players }.map { it.id })
                EditionState.Ready(edition)
            } catch (failure: Failure) {
                if (failure.unpublished) EditionState.Missing else EditionState.Failed(failure)
            }
        }
    }
}

/** Édition pas encore parue, retirée ou mois refusé. */
internal val Failure.unpublished: Boolean
    get() = this is Failure.Refused && (code == "not_found" || code == "invalid_input")

internal class ArchiveViewModel(private val client: BcrClient, people: PeopleStore) : ViewModel() {
    private val pager = Pager<JournalIssue, Unit>(viewModelScope) { page -> people.show(page.map { it.cover?.player?.id }) }
    val issues = pager.state

    init { load() }

    fun more() = pager.more()

    fun load() = pager.load { offset, _ ->
        val items = client.call(
            "bcr_journal_archive_v1", Items.serializer(JournalIssue.serializer()),
            mapOf("p_limit" to JsonPrimitive(Size), "p_offset" to JsonPrimitive(offset)),
        ).items
        Page(Unit, items, if (items.size == Size) offset + Size else null)
    }

    private companion object {
        const val Size = 24
    }
}
