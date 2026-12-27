package ca.bcr.app.data

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** Une page lue. [head] porte ce qui vaut pour toute la liste : instantané, édition, règles. */
internal class Page<out T, out H>(val head: H, val items: List<T>, val next: Int?)

internal data class Listing<out T, out H>(
    val loading: Boolean = false,
    /** Échec de la première page : rien n’est affiché à la place des données. */
    val failure: Failure? = null,
    val head: H? = null,
    val items: List<T> = emptyList(),
    val next: Int? = null,
    val loadingMore: Boolean = false,
    /** Échec d’une page suivante : la liste reste et le bouton permet de réessayer. */
    val moreFailure: Failure? = null,
)

/**
 * Liste paginée, une demande par page. Une nouvelle recherche annule la précédente. Si les données
 * ont changé entre deux pages, la liste repart du début au lieu de mélanger deux classements.
 */
internal class Pager<T, H : Any>(private val scope: CoroutineScope, private val onPage: (List<T>) -> Unit = {}) {
    private val current = MutableStateFlow(Listing<T, H>())
    val state = current.asStateFlow()
    private var fetch: (suspend (Int, H?) -> Page<T, H>)? = null
    private var job: Job? = null

    fun load(fetch: suspend (offset: Int, head: H?) -> Page<T, H>) {
        this.fetch = fetch
        first(fetch)
    }

    fun clear() {
        job?.cancel()
        fetch = null
        current.value = Listing()
    }

    private fun first(fetch: suspend (Int, H?) -> Page<T, H>) {
        job?.cancel()
        current.value = Listing(loading = true)
        job = scope.launch {
            try {
                val page = fetch(0, null)
                current.value = Listing(head = page.head, items = page.items, next = page.next)
                onPage(page.items)
            } catch (failure: Failure) {
                current.value = Listing(failure = failure)
            }
        }
    }

    fun more() {
        val fetch = fetch ?: return
        val now = current.value
        val offset = now.next ?: return
        if (now.loading || now.loadingMore) return
        current.value = now.copy(loadingMore = true, moreFailure = null)
        job = scope.launch {
            try {
                val page = fetch(offset, now.head)
                current.update {
                    it.copy(items = it.items + page.items, next = page.next, loadingMore = false)
                }
                onPage(page.items)
            } catch (failure: Failure) {
                if (failure is Failure.Refused && failure.code == "conflict") first(fetch)
                else current.update { it.copy(loadingMore = false, moreFailure = failure) }
            }
        }
    }
}
