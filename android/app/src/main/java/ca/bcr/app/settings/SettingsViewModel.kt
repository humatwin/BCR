package ca.bcr.app.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.R
import ca.bcr.app.account.AccountStore
import ca.bcr.app.data.Failure
import ca.bcr.app.welcome.Message
import ca.bcr.app.welcome.message
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

internal enum class Ask { Switch, Erase, Delete }

internal data class SettingsState(
    val asking: Ask? = null,
    val deleting: Boolean = false,
    val working: Boolean = false,
    val error: Message? = null,
    /** L’erreur concerne la suppression du compte. */
    val deletionFailed: Boolean = false,
)

internal class SettingsViewModel(private val account: AccountStore) : ViewModel() {
    private val current = MutableStateFlow(SettingsState())
    val state = current.asStateFlow()

    fun ask(question: Ask?) = current.update { it.copy(asking = question) }
    fun dismissError() = current.update { it.copy(error = null, deletionFailed = false) }
    fun noMailApp(address: String) =
        current.update { it.copy(error = Message.Local(R.string.account_settings_contact_none, address)) }

    fun welcome() = work { account.showWelcome() }
    fun switchAccount() = work { account.signOut(erase = false) }
    fun erase() = work { account.signOut(erase = true) }

    /** Une seule demande par confirmation. Une réponse perdue n’est jamais relancée d’elle-même. */
    fun delete() = work(deleting = true) { account.deleteAccount() }

    private fun work(deleting: Boolean = false, block: suspend () -> Unit) {
        if (current.value.working) return
        current.value = SettingsState(working = true, deleting = deleting)
        viewModelScope.launch {
            val error = try {
                block()
                null
            } catch (failure: Failure) {
                when {
                    // L’accueil affiche déjà pourquoi la session s’est fermée.
                    failure.sessionEnded -> null
                    deleting && failure.outcomeUnknown -> Message.Local(R.string.account_settings_delete_unknown)
                    else -> failure.message()
                }
            }
            current.value = SettingsState(error = error, deletionFailed = deleting && error != null)
        }
    }
}
