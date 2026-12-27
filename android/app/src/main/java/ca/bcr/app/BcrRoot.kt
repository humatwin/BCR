package ca.bcr.app

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.ime
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.ui.NavDisplay
import ca.bcr.app.account.AccountState
import ca.bcr.app.language.LanguageScreen
import ca.bcr.app.main.BcrMain
import ca.bcr.app.players.AboutScreen
import ca.bcr.app.players.AboutViewModel
import ca.bcr.app.players.ClaimScreen
import ca.bcr.app.players.ClaimViewModel
import ca.bcr.app.settings.SettingsViewModel
import ca.bcr.app.welcome.AdmissionStep
import ca.bcr.app.welcome.CheckEmailStep
import ca.bcr.app.welcome.ContractStep
import ca.bcr.app.welcome.CredentialsStep
import ca.bcr.app.welcome.HomeStep
import ca.bcr.app.welcome.ModeStep
import ca.bcr.app.welcome.RecoverStep
import ca.bcr.app.welcome.Step
import ca.bcr.app.welcome.WelcomeState
import ca.bcr.app.welcome.WelcomeViewModel

/** Le choix du mode tant qu’il manque, puis l’app et ses cinq onglets. */
@Composable
internal fun BcrRoot(
    services: Services,
    welcome: WelcomeViewModel,
    settings: SettingsViewModel,
    language: String?,
    onLanguage: (String) -> Unit,
) {
    val account by services.account.state.collectAsStateWithLifecycle()
    val step by welcome.state.collectAsStateWithLifecycle()
    // Les écrans d’une session ne survivent pas à son départ : ni recherche, ni liste, ni position.
    val screens = viewModel<SessionScreens>()
    val key = account.entry?.let { account.user ?: "guest" }
    val session = remember(key) { screens.of(key) }
    // Suivi du clavier gardé d’un écran à l’autre. Sinon, avant Android 11, un clavier qui se ferme
    // pendant l’entrée dans l’app est encore cru ouvert, et la barre du bas reste cachée.
    WindowInsets.ime
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        when {
            !account.loaded -> Unit
            account.entry != null -> CompositionLocalProvider(LocalViewModelStoreOwner provides session) {
                BcrMain(services, account, settings, language, onLanguage)
            }
            else -> Welcome(services, account, step, welcome, language, onLanguage)
        }
    }
}

/** Garde les ViewModels d’une seule session, y compris après une rotation. */
internal class SessionScreens : ViewModel() {
    private class Owner(override val viewModelStore: ViewModelStore = ViewModelStore()) : ViewModelStoreOwner

    private var session: String? = null
    private var owner = Owner()

    fun of(session: String?): ViewModelStoreOwner {
        if (session != this.session) {
            owner.viewModelStore.clear()
            owner = Owner()
            this.session = session
        }
        return owner
    }

    override fun onCleared() = owner.viewModelStore.clear()
}

@Composable
private fun Welcome(
    services: Services,
    account: AccountState,
    state: WelcomeState,
    model: WelcomeViewModel,
    language: String?,
    onLanguage: (String) -> Unit,
) {
    // Langue réellement affichée. Le serveur ne connaît que « fr » et « en ».
    val locale = if (LocalConfiguration.current.locales[0].language == "en") "en" else "fr"
    // La navigation garde le contenu de chaque écran : il doit lire l’état courant, pas celui capturé.
    val now by rememberUpdatedState(Shown(account, state, language, locale))
    NavDisplay(
        backStack = state.path,
        onBack = model::back,
        entryProvider = { step ->
            NavEntry(step, contentKey = step.toString()) {
                val (account, state, language, locale) = now
                when (step) {
                    Step.Home ->
                        if (!account.signedIn && !state.languageChosen) {
                            LanguageScreen(language, account.notice) { tag ->
                                model.chooseLanguage()
                                onLanguage(tag)
                            }
                        } else {
                            HomeStep(account, model)
                        }
                    Step.ModeDetail -> ModeStep(state, account, model, locale)
                    is Step.Admission -> AdmissionStep(state, model, locale)
                    is Step.Credentials -> CredentialsStep(step.signUp, state, model, locale)
                    Step.CheckEmail -> CheckEmailStep(state, model, locale)
                    Step.Recover -> RecoverStep(state, model, locale)
                    Step.PhotographerContract -> ContractStep(state, model)
                    Step.Claim -> ClaimScreen(
                        viewModel(model.forms) { ClaimViewModel(services.account) }, model::claimed, model::back, model::later,
                    )
                    is Step.About -> AboutScreen(
                        // L’âge de l’inscription est proposé, jamais enregistré sans la personne.
                        viewModel(model.forms, step.player) {
                            AboutViewModel(services.client, services.people, step.player, state.eligibility.age)
                        },
                        model::later, model::back, model::later,
                    )
                }
            }
        },
    )
}

private data class Shown(
    val account: AccountState,
    val state: WelcomeState,
    val language: String?,
    val locale: String,
)
