package ca.bcr.app.account

import ca.bcr.app.FakeBcr
import ca.bcr.app.MemoryStore
import ca.bcr.app.Rig
import ca.bcr.app.data.AuthReason
import ca.bcr.app.data.Failure
import ca.bcr.app.lost
import java.io.File
import java.io.IOException
import java.net.UnknownHostException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class AccountStoreTest {
    @get:Rule val folder = TemporaryFolder()
    private val server = FakeBcr()
    private val secrets = MemoryStore()
    private var clock = 1_000_000_000L
    private val adult = Eligibility(25, "QC", true)
    private val mail = "a@exemple.ca"
    private val pass = "motdepasse"

    private fun rig() = Rig(
        server, CoroutineScope(SupervisorJob() + Dispatchers.Default), secrets, listOf(folder.root), { clock },
    )

    private suspend fun started() = rig().store.also { it.start() }
    private suspend fun AccountStore.signIn(mode: Mode = Mode.Athlete, follower: Follower = Follower.Parent) =
        signIn(mail, pass, mode, follower, "fr")

    private suspend fun failure(block: suspend () -> Unit): Failure = try {
        block()
        error("Un échec était attendu.")
    } catch (failure: Failure) {
        failure
    }

    @Test fun guestEntersWithoutAnyCallAndIsRemembered() = runBlocking {
        started().continueAsGuest()
        val again = started()
        again.refresh()
        assertEquals(Entry.Guest, again.state.value.entry)
        assertFalse(again.state.value.signedIn)
        assertEquals(emptyList<String>(), server.names())
    }

    @Test fun signUpThenConfirmationFinishesTheRegistrationAfterARestart() = runBlocking {
        started().signUp(mail, pass, Mode.Follower, Follower.Coach, adult)
        assertFalse(secrets.values.values.any { pass in it })
        val store = started()
        assertEquals(mail, store.pendingSignUp()?.email)
        assertEquals(AuthReason.Unconfirmed, (failure { store.signIn() } as Failure.Auth).reason)
        server.users.single().confirmed = true
        assertEquals(NextStep.Done, store.signIn(Mode.Follower, Follower.Coach))
        store.finish()
        val onboard = server.calls.single { it.name == "bcr_onboard_v1" }.body
        assertEquals("""["coach"]""", onboard["p_roles"].toString())
        assertEquals("fr", onboard.getValue("p_locale").jsonPrimitive.content)
        assertNull(secrets.values["pending"])
        val state = started().state.value
        assertEquals(Entry.Account, state.entry)
        assertEquals(Mode.Follower to Follower.Coach, state.mode to state.follower)
    }

    @Test fun anotherAddressOrAnOldFileAsksForTheAgeAgain() = runBlocking {
        server.user(mail, pass)
        val store = started()
        store.signUp("autre@exemple.ca", pass, Mode.Athlete, Follower.Parent, adult)
        assertEquals(NextStep.Eligibility, store.signIn())
        assertFalse("bcr_onboard_v1" in server.names())
        assertEquals(NextStep.Claim, store.onboard(adult, Mode.Athlete, Follower.Parent, "en"))

        store.signOut(erase = false)
        store.signUp("vieux@exemple.ca", pass, Mode.Athlete, Follower.Parent, adult)
        clock += 86_400_000
        assertNull(store.pendingSignUp())
        assertNull(secrets.values["pending"])
    }

    @Test fun aLostRegistrationReplyIsNotAnError() = runBlocking {
        server.user(mail, pass)
        val store = started()
        assertEquals(NextStep.Eligibility, store.signIn())
        server.after = lost("bcr_onboard_v1")
        assertTrue(failure { store.onboard(adult, Mode.Athlete, Follower.Parent, "fr") } is Failure.Offline)
        server.after = {}
        assertEquals(NextStep.Claim, store.onboard(adult, Mode.Athlete, Follower.Parent, "fr"))
    }

    @Test fun changingModeAddsTheRoleAndKeepsTheOldModeIfRefused() = runBlocking {
        server.user(mail, pass, true, "athlete")
        val store = started()
        store.signIn()
        store.finish()
        store.showWelcome()
        assertTrue(store.state.value.canReturn)
        server.before = { if (it.name == "bcr_add_role_v1") throw IOException() else null }
        failure { store.use(Mode.Follower, Follower.Parent, "fr") }
        assertEquals(Mode.Athlete, store.state.value.mode)
        server.before = { null }
        assertEquals(NextStep.Done, store.use(Mode.Follower, Follower.Parent, "fr"))
        assertEquals("parent", store.state.value.me?.activeRole)
        assertEquals(1, server.names().count { it == "token:password" })
    }

    @Test fun photographerSignsTheVersionShown() = runBlocking {
        server.user(mail, pass, true, "athlete")
        val store = started()
        assertEquals(NextStep.Contract, store.signIn(Mode.Photographer))
        assertFalse("bcr_add_role_v1" in server.names())
        val read = store.contract()
        server.contract = "2026-2"
        assertEquals("contract_changed", (failure { store.acceptContract(read.version) } as Failure.Refused).code)
        store.acceptContract(store.contract().version)
        assertTrue(store.state.value.me!!.contractAccepted)
        assertEquals("photographer", store.state.value.me?.activeRole)
    }

    @Test fun switchingAccountsNeverShowsTheFormerOne() = runBlocking {
        server.user(mail, pass, true, "athlete")
        server.user("b@exemple.ca", pass, true, "parent")
        val store = started()
        store.signIn()
        store.finish()
        val gate = CountDownLatch(1)
        server.before = { if (it.name == "bcr_me_v1") gate.await(5, TimeUnit.SECONDS); null }
        val late = async(Dispatchers.Default) { runCatching { store.refresh() } }
        withTimeout(5_000) { while (server.names().count { it == "bcr_me_v1" } < 2) delay(5) }
        store.signOut(erase = false)
        gate.countDown()
        late.await()
        assertNull(store.state.value.me)
        assertNull(store.state.value.user)
        assertNull(secrets.values["session"])
        store.signIn("b@exemple.ca", pass, Mode.Follower, Follower.Parent, "fr")
        assertEquals("parent", store.state.value.me?.activeRole)
        assertEquals(server.users[1].id, store.state.value.user)
    }

    @Test fun aRevokedSessionReturnsToWelcomeWithAReason() = runBlocking {
        server.user(mail, pass, true, "athlete")
        val store = started()
        store.signIn()
        store.finish()
        server.before = { if (it.name == "bcr_me_v1") 200 to """{"ok":false,"code":"session_required"}""" else null }
        store.refresh()
        assertNull(store.state.value.entry)
        assertEquals(Notice.SessionEnded, store.state.value.notice)
        assertNull(secrets.values["session"])
    }

    @Test fun offlineStartKeepsTheAccount() = runBlocking {
        server.user(mail, pass, true, "athlete")
        started().apply { signIn(); finish() }
        server.before = { throw UnknownHostException() }
        val store = started()
        store.refresh()
        assertEquals(Entry.Account, store.state.value.entry)
        assertNull(store.state.value.notice)
    }

    @Test fun erasingTheDeviceLeavesTheOnlineAccount() = runBlocking {
        server.user(mail, pass, true, "athlete")
        val store = started()
        store.signIn()
        store.finish()
        File(folder.newFolder("images"), "a.jpg").writeText("x")
        secrets.failDeletes = true
        assertTrue(failure { store.signOut(erase = true) } is Failure.Storage)
        assertNotNull(store.state.value.user)
        secrets.failDeletes = false
        store.signOut(erase = true)
        assertTrue(secrets.values.isEmpty())
        assertEquals(0, folder.root.list()!!.size)
        assertEquals(1, server.users.size)
        assertFalse("bcr_account_delete_v1" in server.names())
        assertNull(started().state.value.entry)
    }

    @Test fun deletionIsDeclaredOnlyWhenConfirmed() = runBlocking {
        server.user(mail, pass, true, "athlete")
        val store = started()
        store.signIn()
        store.finish()
        server.before = {
            if (it.name == "bcr_account_delete_v1") {
                200 to """{"ok":false,"code":"last_admin","message":{"fr":"Seul","en":"Only"}}"""
            } else null
        }
        assertEquals("last_admin", (failure { store.deleteAccount() } as Failure.Refused).code)
        assertTrue(store.state.value.signedIn)
        assertNull(secrets.values["deletion"])
        server.before = { null }
        store.deleteAccount()
        assertEquals(Notice.Deleted, store.state.value.notice)
        assertTrue(secrets.values.isEmpty())
    }

    /** L’app s’arrête ou le stockage échoue au milieu : le lancement suivant termine l’effacement. */
    @Test fun anInterruptedErasureEndsAtTheNextStart() = runBlocking {
        server.user(mail, pass, true, "athlete")
        val store = started()
        store.signIn()
        store.finish()
        val user = store.state.value.user!!
        secrets.values["favorites.$user"] = "[]"
        secrets.values["favorites.autre"] = "[]"
        secrets.failDeletes = true
        store.deleteAccount()
        assertEquals(Notice.Deleted, store.state.value.notice)
        assertTrue("favorites.$user" in secrets.values)
        secrets.failDeletes = false
        assertNull(started().state.value.user)
        assertEquals(setOf("favorites.autre"), secrets.values.keys)
    }

    @Test fun anErasureNeverTouchesTheNextAccount() = runBlocking {
        server.user(mail, pass, true, "athlete")
        secrets.values["erasing"] = "\"ancien\""
        secrets.values["favorites.ancien"] = "[]"
        val store = started()
        store.signIn()
        store.finish()
        val user = store.state.value.user
        secrets.values["erasing"] = "\"ancien\""
        secrets.values["favorites.ancien"] = "[]"
        val again = started().state.value
        assertEquals(user, again.user)
        assertEquals(Entry.Account, again.entry)
        assertFalse("erasing" in secrets.values || "favorites.ancien" in secrets.values)
    }

    @Test fun aLostDeletionReplyStaysUnknownAndIsNeverRepeated() = runBlocking {
        server.user(mail, pass, true, "athlete")
        val store = started()
        store.signIn()
        store.finish()
        server.after = lost("bcr_account_delete_v1")
        assertTrue(failure { store.deleteAccount() }.outcomeUnknown)
        assertTrue(store.state.value.signedIn)
        server.after = {}
        store.refresh()
        assertEquals(Notice.DeletionUnknown, store.state.value.notice)
        assertEquals(1, server.names().count { it == "bcr_account_delete_v1" })
        // Même après un arrêt de l’app.
        assertEquals(Notice.DeletionUnknown, started().state.value.notice)
    }

    @Test fun aLostDeletionRequestIsForgottenOnceTheAccountAnswers() = runBlocking {
        server.user(mail, pass, true, "athlete")
        val store = started()
        store.signIn()
        store.finish()
        // Demande perdue avant d’être exécutée : le compte existe toujours.
        server.before = { if (it.name == "bcr_account_delete_v1") throw java.io.IOException("perdu") else null }
        assertTrue(failure { store.deleteAccount() }.outcomeUnknown)
        server.before = { null }
        store.refresh()
        server.revokeAll()
        store.refresh()
        assertEquals(Notice.SessionEnded, store.state.value.notice)
    }

    @Test fun anExpiredSessionIsNotADeletion() = runBlocking {
        server.user(mail, pass, true, "athlete")
        val store = started()
        store.signIn()
        store.finish()
        server.revokeAll()
        assertTrue(failure { store.deleteAccount() }.sessionEnded)
        assertEquals(Notice.SessionEnded, store.state.value.notice)
        assertEquals(1, server.users.size)
    }

    @Test fun signInFailsCleanlyWhenTheSessionCannotBeProtected() = runBlocking {
        server.user(mail, pass, true, "athlete")
        val store = started()
        secrets.failWrites = true
        assertTrue(failure { store.signIn() } is Failure.Storage)
        assertFalse(store.state.value.signedIn)
        withTimeout(5_000) { while ("logout" !in server.names()) delay(5) }
    }
}
