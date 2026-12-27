package ca.bcr.app

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.ui.NavDisplay
import ca.bcr.app.account.AccountState
import ca.bcr.app.account.AccountStore
import ca.bcr.app.language.LanguageScreen
import ca.bcr.app.settings.SettingsScreen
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

/**
 * L’accueil tant qu’aucun mode n’est choisi, puis l’app. À cette étape, l’app se limite aux
 * Réglages : la barre à cinq onglets s’affichera avec les premiers écrans réels.
 */
@Composable
internal fun BcrRoot(
    store: AccountStore,
    welcome: WelcomeViewModel,
    settings: SettingsViewModel,
    language: String?,
    onLanguage: (String) -> Unit,
) {
    val account by store.state.collectAsStateWithLifecycle()
    val step by welcome.state.collectAsStateWithLifecycle()
    val options by settings.state.collectAsStateWithLifecycle()
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        when {
            !account.loaded -> Unit
            account.entry != null -> SettingsScreen(account, options, settings, language, onLanguage)
            else -> Welcome(account, step, welcome, language, onLanguage)
        }
    }
}

@Composable
private fun Welcome(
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
