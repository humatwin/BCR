package ca.bcr.app.welcome

import androidx.lifecycle.viewModelScope
import ca.bcr.app.FakeBcr
import ca.bcr.app.FakeSport
import ca.bcr.app.R
import ca.bcr.app.Rig
import ca.bcr.app.account.Entry
import ca.bcr.app.account.Mode
import java.io.IOException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class WelcomeViewModelTest {
    private val clock = TestCoroutineScheduler()
    private val server = FakeBcr()
    private val work = SupervisorJob()
    private val rig = Rig(server, CoroutineScope(work + Dispatchers.Default))
    private lateinit var model: WelcomeViewModel
    private val state get() = model.state.value

    @Before fun prepare() {
        Dispatchers.setMain(StandardTestDispatcher(clock))
        model = WelcomeViewModel(rig.store)
        model.foreground("fr")
        until { rig.store.state.value.loaded }
    }

    /** Plus rien ne doit revenir sur le fil principal au moment où il est rendu. */
    @After fun reset() {
        model.viewModelScope.cancel()
        runBlocking { work.cancelAndJoin() }
        Dispatchers.resetMain()
    }

    /** Le faux serveur répond sur un autre fil. Le temps virtuel n’avance pas ici. */
    private fun until(condition: () -> Boolean) {
        val limit = System.nanoTime() + 5_000_000_000
        do {
            clock.runCurrent()
            if (condition()) return
            Thread.sleep(2)
        } while (System.nanoTime() < limit)
        error("État attendu jamais atteint : $state ${state.error}")
    }

    private fun idle() = until { !state.working }

    /** Un joueur sans fiche passe par l’association, qu’il peut remettre à plus tard. */
    private fun skipClaim() {
        until { state.step == Step.Claim && !state.working }
        assertNull("L’app ne s’ouvre pas avant la réponse.", rig.store.state.value.entry)
        model.later()
    }

    private fun toCheckEmail(email: String = "a@exemple.ca") {
        model.openMode(Mode.Athlete)
        model.startSignUp()
        model.age("25")
        model.province("QC")
        model.understood(true)
        model.admit("fr")
        model.email(email)
        model.password("motdepasse")
        model.confirmation("motdepasse")
        model.signUp()
        until { state.step == Step.CheckEmail && !state.working }
    }

    @Test fun comingBackFromTheEmailOpensTheAccount() {
        toCheckEmail()
        assertEquals("", state.password)
        model.background()
        model.foreground("fr")
        until { server.names().last() == "token:password" }
        idle()
        assertNull("Le refus au retour reste silencieux.", state.error)
        model.confirmed("fr")
        until { state.error != null }
        assertEquals(Message.Local(R.string.account_auth_error_unconfirmed), state.error)
        server.users.single().confirmed = true
        model.background()
        model.foreground("fr")
        skipClaim()
        until { rig.store.state.value.entry == Entry.Account }
        until { state == WelcomeState() }
    }

    @Test fun rotationNeverTriesToSignIn() {
        toCheckEmail()
        model.foreground("fr")
        clock.runCurrent()
        assertFalse("token:password" in server.names())
    }

    @Test fun resendWaitsSixtySecondsEachTime() {
        toCheckEmail()
        model.resend()
        assertFalse(state.working)
        clock.advanceTimeBy(59_999)
        assertFalse(state.canResend)
        clock.advanceTimeBy(2)
        assertTrue(state.canResend)
        model.resend()
        until { state.resent && !state.working }
        assertFalse(state.canResend)
        assertEquals(1, server.names().count { it == "resend" })
    }

    @Test fun aDoubtfulAddressIsQuestionedOnce() {
        model.openMode(Mode.Athlete)
        model.startSignUp()
        model.age("25"); model.province("QC"); model.understood(true); model.admit("fr")
        model.email("a@gmial.com"); model.password("motdepasse"); model.confirmation("motdepasse")
        model.signUp()
        assertEquals(Message.Local(R.string.account_auth_email_suggest, "a@gmail.com"), state.error)
        assertEquals(emptyList<String>(), server.names())
        model.signUp()
        until { state.step == Step.CheckEmail }
    }

    @Test fun aDoubleTapSendsOneRequest() {
        server.user("a@exemple.ca", "motdepasse", true, "athlete")
        model.openMode(Mode.Athlete)
        model.haveAccount()
        model.email("a@exemple.ca"); model.password("motdepasse")
        model.signIn("fr"); model.signIn("fr")
        skipClaim()
        until { rig.store.state.value.entry == Entry.Account }
        assertEquals(1, server.names().count { it == "token:password" })
    }

    @Test fun goingBackCancelsAndErasesSecrets() {
        model.openMode(Mode.Athlete)
        model.haveAccount()
        model.email("a@exemple.ca"); model.password("motdepasse")
        model.signIn("fr")
        model.back()
        assertFalse(state.working)
        assertEquals("", state.password)
        assertEquals(Step.ModeDetail, state.step)
        clock.runCurrent()
        assertNull(state.error)
        model.useMode("fr")
        assertTrue("L’annulation ne libère pas l’opération suivante.", state.working)
    }

    private fun toRecovery() {
        server.user("a@exemple.ca", "ancienmot", true, "athlete")
        model.openMode(Mode.Athlete)
        model.haveAccount()
        model.forgot()
        model.email("a@exemple.ca")
        model.sendCode()
        until { state.sentTo != null && !state.working }
        model.code("12 34 56")
        model.password("nouveaumot"); model.confirmation("nouveaumot")
    }

    @Test fun aConsumedCodeIsNotAskedTwiceAndNeverOpensTheAccountAlone() {
        toRecovery()
        server.before = { if (it.name == "user") throw IOException() else null }
        model.changePassword("fr")
        until { state.error != null && !state.working }
        assertTrue(state.recovered)
        assertFalse("Session provisoire isolée.", rig.store.state.value.signedIn)
        assertNull(rig.secrets.read("session"))
        server.before = { null }
        model.changePassword("fr")
        skipClaim()
        until { rig.store.state.value.entry == Entry.Account }
        assertEquals(1, server.names().count { it == "verify" })
        assertEquals("nouveaumot", server.users.single().password)
        until { "logout" in server.names() }
    }

    @Test fun aLostPasswordReplyThenSamePasswordStillSignsIn() {
        toRecovery()
        server.after = { if (it.name == "user") throw IOException() }
        model.changePassword("fr")
        until { state.error != null && !state.working }
        server.after = {}
        model.changePassword("fr")
        skipClaim()
        until { rig.store.state.value.entry == Entry.Account }
    }

    @Test fun anExpiredRecoveryAsksForANewCode() {
        toRecovery()
        server.before = { if (it.name == "user") 403 to """{"error_code":"session_not_found"}""" else null }
        model.changePassword("fr")
        until { state.error != null && !state.working }
        assertFalse(state.recovered)
        assertEquals(Message.Local(R.string.account_auth_error_code), state.error)
        assertFalse(state.canChangePassword)
    }

    @Test fun aClaimedProfileIsPresentedThenTheAppOpens() {
        server.user("a@exemple.ca", "motdepasse", true, "athlete")
        model.openMode(Mode.Athlete)
        model.haveAccount()
        model.email("a@exemple.ca"); model.password("motdepasse")
        model.signIn("fr")
        until { state.step == Step.Claim && !state.working }
        runBlocking { rig.store.claim(FakeSport.name(7), "QC00006") }
        model.claimed()
        until { state.step == Step.About(FakeSport.id(7)) && !state.working }
        assertNull(rig.store.state.value.entry)
        model.later()
        until { rig.store.state.value.entry == Entry.Account }
        until { state == WelcomeState() }
        assertEquals(FakeSport.id(7), rig.store.state.value.ownProfile)
        // La prochaine connexion n’en parle plus.
        runBlocking { rig.store.signOut(false) }
        model.openMode(Mode.Athlete)
        model.haveAccount()
        model.email("a@exemple.ca"); model.password("motdepasse")
        model.signIn("fr")
        until { rig.store.state.value.entry == Entry.Account }
    }

    @Test fun aNewContractVersionMustBeReadAndAcceptedAgain() {
        server.user("a@exemple.ca", "motdepasse", true, "athlete")
        model.openMode(Mode.Photographer)
        model.haveAccount()
        model.email("a@exemple.ca"); model.password("motdepasse")
        model.signIn("fr")
        until { state.contract != null && !state.working }
        model.acceptContract(true)
        server.contract = "2026-2"
        model.signContract()
        until { state.error != null && !state.working }
        assertEquals("2026-2", state.contract?.version)
        assertFalse(state.contractAccepted)
        model.signContract()
        assertFalse(state.working)
        model.acceptContract(true)
        model.signContract()
        until { rig.store.state.value.entry == Entry.Account }
    }
}
