package ca.bcr.app.welcome

import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewModelScope
import ca.bcr.app.R
import ca.bcr.app.account.AccountStore
import ca.bcr.app.account.Contract
import ca.bcr.app.account.Eligibility
import ca.bcr.app.account.EmailRule
import ca.bcr.app.account.Follower
import ca.bcr.app.account.Mode
import ca.bcr.app.account.NextStep
import ca.bcr.app.account.PasswordRule
import ca.bcr.app.account.RecoveryCode
import ca.bcr.app.data.AuthReason
import ca.bcr.app.data.Failure
import ca.bcr.app.data.Session
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

internal sealed interface Step {
    data object Home : Step
    data object ModeDetail : Step
    data class Admission(val afterSignIn: Boolean) : Step
    data class Credentials(val signUp: Boolean) : Step
    data object CheckEmail : Step
    data object Recover : Step
    data object PhotographerContract : Step
    data object Claim : Step
    data class About(val player: String) : Step
}

/** Les champs secrets restent en mémoire : ni sauvegarde d’écran, ni fichier, ni journal. */
internal data class WelcomeState(
    val languageChosen: Boolean = false,
    val path: List<Step> = listOf(Step.Home),
    val mode: Mode = Mode.Athlete,
    val follower: Follower = Follower.Parent,
    val eligibility: Eligibility = Eligibility(),
    val email: String = "",
    val password: String = "",
    val confirmation: String = "",
    val code: String = "",
    /** Adresse du dernier code demandé. `null` tant que rien n’est parti. */
    val sentTo: String? = null,
    /** Le code est accepté et consommé : il ne reste qu’à changer le mot de passe. */
    val recovered: Boolean = false,
    val canResend: Boolean = false,
    val resent: Boolean = false,
    val contract: Contract? = null,
    val contractUnavailable: Boolean = false,
    val contractAccepted: Boolean = false,
    val working: Boolean = false,
    val error: Message? = null,
) {
    val step: Step get() = path.last()
    private val newPasswordReady: Boolean get() = PasswordRule.isValid(password) && password == confirmation
    val mismatch: Boolean get() = confirmation.isNotEmpty() && confirmation.length >= password.length &&
        confirmation != password

    val canSignUp: Boolean get() = EmailRule.isPlausible(email) && newPasswordReady
    val canSignIn: Boolean get() = EmailRule.isPlausible(email) && password.isNotEmpty()
    val canChangePassword: Boolean get() = (recovered || RecoveryCode.isComplete(code)) && newPasswordReady

    override fun toString() = "WelcomeState($step)"
}

internal class WelcomeViewModel(private val account: AccountStore) : ViewModel() {
    private val current = MutableStateFlow(WelcomeState())
    val state = current.asStateFlow()

    private var job: Job? = null
    private var turns = 0
    private var resendDelay: Job? = null
    private var questioned: String? = null
    private var signUpPassword: String? = null
    private var recovery: Session? = null
    private var away = true

    /** Formulaires de la fiche. Leur saisie disparaît quand la personne revient ou entre dans l’app. */
    val forms = object : ViewModelStoreOwner {
        override val viewModelStore = ViewModelStore()
    }

    override fun onCleared() = forms.viewModelStore.clear()

    /**
     * L’app a été fermée avant la confirmation : retour à « Vérifie ta boîte courriel ».
     * Le mot de passe n’a pas été gardé, il sera redemandé.
     */
    private suspend fun resume() {
        val pending = account.pendingSignUp() ?: return
        if (current.value.path.size > 1 || account.state.value.entry != null) return
        current.update {
            it.copy(
                mode = pending.mode, follower = pending.follower, eligibility = pending.eligibility,
                email = pending.email,
                path = listOf(
                    Step.Home, Step.ModeDetail, Step.Admission(false), Step.Credentials(true), Step.CheckEmail,
                ),
            )
        }
        waitBeforeResend()
    }

    // Saisie

    fun chooseLanguage() = current.update { it.copy(languageChosen = true) }
    fun changeLanguage() = current.update { it.copy(languageChosen = false) }
    fun follower(value: Follower) = current.update { it.copy(follower = value) }
    fun age(text: String) = eligibility { it.copy(age = text.filter { c -> c in '0'..'9' }.take(3).toIntOrNull()) }
    fun province(code: String) = eligibility { it.copy(province = code) }
    fun understood(value: Boolean) = eligibility { it.copy(understood = value) }
    fun email(text: String) = current.update { it.copy(email = text) }
    fun password(text: String) = current.update { it.copy(password = text) }
    fun confirmation(text: String) = current.update { it.copy(confirmation = text) }
    fun code(text: String) = current.update { it.copy(code = RecoveryCode.clean(text)) }
    fun acceptContract(value: Boolean) = current.update { it.copy(contractAccepted = value) }

    private fun eligibility(change: (Eligibility) -> Eligibility) =
        current.update { it.copy(eligibility = change(it.eligibility)) }

    // Navigation

    fun openMode(mode: Mode) {
        current.update { it.copy(mode = mode) }
        push(Step.ModeDetail)
    }

    fun guest() = work {
        account.continueAsGuest()
        enter()
    }

    fun returnToApp() = work { go(NextStep.Done) }
    fun startSignUp() = push(Step.Admission(afterSignIn = false))
    fun haveAccount() = push(Step.Credentials(signUp = false))
    fun forgot() = push(Step.Recover)

    private fun push(step: Step) {
        if (current.value.step == step) return
        current.update { it.copy(path = it.path + step).blank() }
    }

    fun back() {
        if (current.value.path.size == 1) return
        job?.cancel()
        turns++
        abandonRecovery()
        current.update { it.copy(path = it.path.dropLast(1), working = false, sentTo = null).blank() }
        if (current.value.path.size == 1) signUpPassword = null
        forms.viewModelStore.clear()
    }

    /** Efface la saisie secrète et l’erreur de l’étape quittée. */
    private fun WelcomeState.blank() =
        copy(password = "", confirmation = "", code = "", recovered = false, error = null, resent = false)

    private suspend fun go(next: NextStep) {
        signUpPassword = null
        when (next) {
            NextStep.Done -> {
                account.finish()
                enter()
            }
            // Le compte est ouvert : le retour ramène au choix du mode, plus au formulaire.
            NextStep.Eligibility -> arrive(Step.Admission(afterSignIn = true))
            NextStep.Contract -> {
                arrive(Step.PhotographerContract)
                readContract()
            }
            NextStep.Claim -> arrive(Step.Claim)
        }
    }

    /** L’app s’ouvre : plus rien de la saisie ne reste en mémoire. */
    private fun enter() {
        resendDelay?.cancel()
        questioned = null
        forms.viewModelStore.clear()
        current.value = WelcomeState()
    }

    private fun arrive(step: Step) = current.update { it.copy(path = listOf(Step.Home, step)).blank() }

    // Compte

    fun useMode(locale: String) = work { state -> go(account.use(state.mode, state.follower, locale)) }

    fun admit(locale: String) {
        val state = current.value
        if (!state.eligibility.isValid) return
        if (state.step == Step.Admission(afterSignIn = true)) {
            work { go(account.onboard(it.eligibility, it.mode, it.follower, locale)) }
        } else {
            push(Step.Credentials(signUp = true))
        }
    }

    fun signUp() {
        val state = current.value
        if (!state.canSignUp) return
        val email = state.email.trim()
        val suggestion = EmailRule.suggestion(email)
        if (suggestion != null && questioned != email) {
            // Un deuxième toucher accepte l’adresse telle quelle.
            questioned = email
            current.update { it.copy(error = Message.Local(R.string.account_auth_email_suggest, suggestion)) }
            return
        }
        work {
            account.signUp(email, state.password, state.mode, state.follower, state.eligibility)
            signUpPassword = state.password
            push(Step.CheckEmail)
            waitBeforeResend()
        }
    }

    fun signIn(locale: String) {
        if (!current.value.canSignIn) return
        work { go(account.signIn(it.email.trim(), it.password, it.mode, it.follower, locale)) }
    }

    // Confirmation de l’adresse

    fun background() {
        away = true
    }

    /** Lancement ou retour au premier plan. Une simple rotation ne relit rien. */
    fun foreground(locale: String) {
        if (!away) return
        away = false
        if (current.value.step == Step.CheckEmail && signUpPassword != null) {
            confirmed(locale, asked = false)
            return
        }
        viewModelScope.launch {
            val first = !account.state.value.loaded
            account.start()
            if (first) resume()
            account.refresh()
        }
    }

    /** Au retour du courriel, un refus reste silencieux : l’adresse n’est peut-être pas confirmée. */
    fun confirmed(locale: String, asked: Boolean = true) {
        val password = signUpPassword
        if (password == null) {
            if (asked) push(Step.Credentials(signUp = false))
            return
        }
        work(report = asked) {
            try {
                go(account.signIn(it.email.trim(), password, it.mode, it.follower, locale))
            } catch (failure: Failure.Auth) {
                if (failure.reason != AuthReason.Credentials) throw failure
                // Adresse déjà inscrite avec un autre mot de passe : à la personne de l’entrer.
                signUpPassword = null
                if (asked) push(Step.Credentials(signUp = false))
            }
        }
    }

    fun resend() {
        if (!current.value.canResend) return
        work {
            account.resend(it.email.trim())
            current.update { state -> state.copy(resent = true) }
            waitBeforeResend()
        }
    }

    private fun waitBeforeResend() {
        resendDelay?.cancel()
        current.update { it.copy(canResend = false) }
        resendDelay = viewModelScope.launch {
            delay(ResendMillis)
            current.update { it.copy(canResend = true) }
        }
    }

    // Mot de passe oublié

    fun sendCode() {
        if (!EmailRule.isPlausible(current.value.email)) return
        work {
            val email = it.email.trim()
            account.recover(email)
            current.update { state -> state.copy(sentTo = email).blank() }
        }
    }

    fun restartRecovery() {
        abandonRecovery()
        current.update { it.copy(sentTo = null).blank() }
    }

    fun changePassword(locale: String) {
        val email = current.value.sentTo ?: return
        if (!current.value.canChangePassword) return
        work {
            // Le code ne sert qu’une fois : la session obtenue est gardée si la suite échoue.
            val session = recovery ?: account.verifyRecovery(email, it.code).also { new ->
                recovery = new
                current.update { state -> state.copy(recovered = true, code = "") }
            }
            try {
                account.changePassword(it.password, session)
            } catch (failure: Failure) {
                if (!failure.sessionEnded) throw failure
                recovery = null
                current.update { state -> state.copy(recovered = false) }
                throw Failure.Auth(AuthReason.InvalidCode)
            }
            val next = account.signIn(email, it.password, it.mode, it.follower, locale)
            abandonRecovery()
            go(next)
        }
    }

    private fun abandonRecovery() {
        recovery?.let(account::discard)
        recovery = null
    }

    // Contrat photographe

    fun loadContract() = work { readContract() }

    private suspend fun readContract() {
        current.update { state -> state.copy(contract = null, contractUnavailable = false, contractAccepted = false) }
        try {
            val contract = account.contract()
            current.update { state -> state.copy(contract = contract) }
        } catch (refusal: Failure.Refused) {
            if (refusal.code != "contract_unavailable") throw refusal
            current.update { state -> state.copy(contractUnavailable = true) }
        }
    }

    fun signContract() {
        val shown = current.value.contract ?: return
        if (!current.value.contractAccepted) return
        work {
            try {
                account.acceptContract(shown.version)
                go(NextStep.Done)
            } catch (refusal: Failure.Refused) {
                if (refusal.code == "contract_changed") {
                    // Une version acceptée est toujours une version lue.
                    val fresh = account.contract()
                    current.update { state -> state.copy(contract = fresh, contractAccepted = false) }
                }
                throw refusal
            }
        }
    }

    /** « Plus tard » : le compte s’ouvre sans l’accès photographe, sans fiche ou sans présentation. */
    fun later() = work { go(NextStep.Done) }

    /** La fiche est associée : elle peut se présenter tout de suite. */
    fun claimed() = work {
        val player = account.state.value.me?.athleteId
        if (player == null) go(NextStep.Done) else arrive(Step.About(player))
    }

    /** Une seule opération à la fois. Quitter l’étape l’annule. */
    private fun work(report: Boolean = true, block: suspend (WelcomeState) -> Unit) {
        if (current.value.working) return
        current.update { it.copy(working = true, error = null) }
        val turn = ++turns
        job = viewModelScope.launch {
            try {
                block(current.value)
            } catch (failure: Failure) {
                if (report) current.update { it.copy(error = failure.message()) }
            } finally {
                // Une opération annulée ne doit pas libérer celle qui l’a remplacée.
                if (turn == turns) current.update { it.copy(working = false) }
            }
        }
    }

    private companion object {
        /** Délai du serveur entre deux courriels vers la même adresse. */
        const val ResendMillis = 60_000L
    }
}
