package ca.bcr.app.events

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.account.AccountState
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.data.Items
import ca.bcr.app.data.Lossy
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive

/**
 * Tournois rappelés sur l’accueil jusqu’à leur fin. Une intention du compte, jamais une inscription.
 * L’invité n’a pas de liste, et celle d’un compte disparaît avec lui.
 */
internal class MyEvents(
    private val client: BcrClient,
    account: Flow<AccountState>,
    private val scope: CoroutineScope,
    private val now: () -> Long,
) {
    @Serializable
    private class Reply(@Serializable(with = HomeEvents::class) val items: List<HomeEvent> = emptyList())

    private val current = MutableStateFlow(emptyList<HomeEvent>())
    val items = current.asStateFlow()
    private var user: String? = null
    private var readAt: Long? = null
    private var job: Job? = null

    init {
        scope.launch {
            account.map { state -> state.user.takeIf { state.signedIn } }.distinctUntilChanged().collect { next ->
                synchronized(this@MyEvents) {
                    user = next
                    job?.cancel()
                    current.value = emptyList()
                    readAt = null
                }
                if (next != null) refresh()
            }
        }
    }

    /** À chaque retour sur l’accueil, une minute au plus après la dernière lecture. */
    fun show() {
        if (readAt.let { it == null || now() - it >= Fresh }) refresh()
    }

    fun refresh(): Job? = synchronized(this) {
        val owner = user ?: return null
        job?.cancel()
        scope.launch {
            val found = try {
                client.call("bcr_home_events_v1", Reply.serializer(), account = true).items
            } catch (failure: Failure) {
                // Un refus vide la rangée. Une coupure garde ce qui est déjà affiché.
                if (failure is Failure.Refused) emptyList() else return@launch
            }
            synchronized(this@MyEvents) {
                if (user != owner || job != coroutineContext[Job]) return@launch
                readAt = now()
                current.value = found
            }
        }.also { job = it }
    }

    private companion object {
        const val Fresh = 60_000L
    }
}

private object HomeEvents : Lossy<HomeEvent>(HomeEvent.serializer())

/** [going] reste nul tant que l’état est inconnu : le bouton n’est alors pas proposé. */
internal data class PlanState(val going: Boolean? = null, val working: Boolean = false, val failure: Failure? = null)

/** « J’y participe » d’un tournoi à venir ou en cours. */
internal class PlanViewModel(private val client: BcrClient, private val mine: MyEvents, private val id: String) : ViewModel() {
    @Serializable
    private class Reply(val going: Boolean)

    private val current = MutableStateFlow(PlanState())
    val state = current.asStateFlow()

    init {
        viewModelScope.launch {
            try {
                val going = client.call("bcr_event_plan_v1", Reply.serializer(), mapOf("p_event" to JsonPrimitive(id)), account = true).going
                current.update { it.copy(going = going) }
            } catch (_: Failure) {
            }
        }
    }

    fun toggle() {
        val going = current.value.going ?: return
        if (current.value.working) return
        current.update { it.copy(working = true, failure = null) }
        viewModelScope.launch {
            try {
                val result = client.call(
                    "bcr_event_plan_set_v1", Reply.serializer(),
                    mapOf("p_event" to JsonPrimitive(id), "p_going" to JsonPrimitive(!going)), account = true,
                ).going
                current.value = PlanState(result)
                mine.refresh()
            } catch (failure: Failure) {
                current.value = PlanState(going, failure = failure)
            }
        }
    }
}
