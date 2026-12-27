package ca.bcr.app.players

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.R
import ca.bcr.app.account.AccountStore
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.people.PeopleStore
import ca.bcr.app.welcome.Message
import ca.bcr.app.welcome.message
import java.time.LocalDate
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Le nom et le numéro ne quittent jamais la mémoire, sauf vers le serveur. */
internal data class ClaimState(
    val name: String = "",
    val member: String = "",
    val working: Boolean = false,
    val error: Message? = null,
    val done: Boolean = false,
) {
    /** Même forme que le serveur : deux ou trois lettres, puis des chiffres, zéros de tête compris. */
    val code: String get() = member.trim().uppercase()
    val ready: Boolean
        get() = name.trim().let { it.codePointCount(0, it.length) in 2..150 } && code.matches(Regex("[A-Z]{2,3}[0-9]{1,12}"))

    override fun toString() = "ClaimState"
}

internal class ClaimViewModel(private val account: AccountStore) : ViewModel() {
    private val current = MutableStateFlow(ClaimState())
    val state = current.asStateFlow()

    fun name(text: String) = current.update { it.copy(name = text) }
    fun member(text: String) = current.update { it.copy(member = text) }

    fun submit() {
        val now = current.value
        if (now.working || !now.ready) return
        current.update { it.copy(working = true, error = null) }
        viewModelScope.launch {
            try {
                account.claim(now.name.trim(), now.code)
                current.value = ClaimState(done = true)
            } catch (failure: Failure) {
                // Le serveur ne dit pas ce qui ne correspond pas : l’app explique quoi vérifier.
                val vague = failure is Failure.Refused && failure.code == "unavailable"
                current.update {
                    it.copy(working = false, error = if (vague) Message.Local(R.string.claim_error) else failure.message())
                }
            }
        }
    }
}

internal data class AboutState(
    val draft: About = About(),
    val ready: Boolean = false,
    val failure: Message? = null,
    val saving: Boolean = false,
    val error: Message? = null,
    val changed: Boolean = false,
    val valid: Boolean = true,
    val saved: Boolean = false,
)

/** Questionnaire de sa propre fiche. [suggested] est l’âge donné à l’inscription. */
internal class AboutViewModel(
    private val client: BcrClient,
    private val people: PeopleStore,
    private val player: String,
    private val suggested: Int? = null,
    private val today: () -> LocalDate = ::montrealToday,
) : ViewModel() {
    @Serializable
    private class Updated(val revision: Int? = null)

    private val current = MutableStateFlow(AboutState())
    val state = current.asStateFlow()
    val year: Int get() = today().year

    private var original = About()
    private var revision = 0
    private var job: Job? = null

    init { load() }

    fun load() {
        job?.cancel()
        current.value = AboutState()
        job = viewModelScope.launch {
            try {
                read()
                show(original.copy(age = original.age ?: suggested?.takeIf { it in About.Ages }))
                current.update { it.copy(ready = true) }
            } catch (failure: Failure) {
                current.update { it.copy(failure = failure.aboutPlayer()) }
            }
        }
    }

    fun edit(draft: About) = show(draft)

    private fun show(draft: About) = current.update {
        it.copy(draft = draft, changed = draft.patch(original, year).isNotEmpty(), valid = draft.isValid(year))
    }

    private suspend fun read() {
        val profile = client.profile(player)
        revision = profile.revision ?: 0
        original = About.of(profile.declared, year)
    }

    fun save() {
        val now = current.value
        val patch = now.draft.patch(original, year)
        if (!now.ready || now.saving || !now.valid || patch.isEmpty()) return
        current.update { it.copy(saving = true, error = null) }
        job = viewModelScope.launch {
            try {
                client.call(
                    "bcr_update_profile_v1", Updated.serializer(),
                    mapOf(
                        "p_player" to JsonPrimitive(player), "p_patch" to JsonObject(patch),
                        "p_revision" to JsonPrimitive(revision),
                    ),
                    account = true,
                )
                people.edited(player)
                current.update { it.copy(saving = false, saved = true) }
            } catch (failure: Failure) {
                if (failure is Failure.Refused && failure.code == "conflict") {
                    // Modifiée ailleurs entre-temps : la fiche est relue et la saisie reste.
                    try { read() } catch (_: Failure) {}
                    show(current.value.draft)
                }
                current.update { it.copy(saving = false, error = failure.message()) }
            }
        }
    }
}
