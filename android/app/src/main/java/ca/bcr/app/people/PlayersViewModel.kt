package ca.bcr.app.people

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Items
import ca.bcr.app.data.Page
import ca.bcr.app.data.Pager
import ca.bcr.app.data.Person
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive

/** Résultat de `bcr_find_profiles_v1`. Le serveur classe déjà les mieux cotés en premier. */
@Serializable
internal data class PlayerHit(
    @SerialName("id_bcr") val id: String,
    val name: String,
    val kind: String? = null,
    @SerialName("best_rating") val rating: Double? = null,
    @SerialName("best_pool") val pool: String? = null,
    val tournaments: Int? = null,
) {
    val amateur: Boolean get() = kind == "amateur"
    val person: Person get() = Person(id, name)
}

/** Recherche dans le répertoire public. Les termes saisis ne sont ni gardés ni mesurés. */
internal class PlayersViewModel(private val client: BcrClient, people: PeopleStore) : ViewModel() {
    private val typed = MutableStateFlow("")
    val query = typed.asStateFlow()
    private val pager = Pager<PlayerHit, Unit>(viewModelScope) { page -> people.show(page.map { it.id }) }
    val results = pager.state
    private var asked = ""
    private var pause: Job? = null

    fun type(text: String) {
        typed.value = text
        val term = text.term
        if (term == asked) return
        asked = term
        pause?.cancel()
        if (!isSearch(text)) return pager.clear()
        pause = viewModelScope.launch {
            delay(300)
            search(term)
        }
    }

    fun retry() = search(asked)
    fun more() = pager.more()

    private fun search(term: String) = pager.load { offset, _ ->
        val items = client.call(
            "bcr_find_profiles_v1", Items.serializer(PlayerHit.serializer()),
            mapOf("p_query" to JsonPrimitive(term), "p_limit" to JsonPrimitive(Size), "p_offset" to JsonPrimitive(offset)),
        ).items
        Page(Unit, items, if (items.size == Size) offset + Size else null)
    }

    companion object {
        private const val Size = 30
        private val String.term get() = trim()

        /** Deux caractères au minimum, comme le serveur. */
        fun isSearch(text: String) = text.term.let { it.codePointCount(0, it.length) >= 2 }
    }
}
