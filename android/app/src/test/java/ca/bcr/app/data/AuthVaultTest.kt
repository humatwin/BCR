package ca.bcr.app.data

import ca.bcr.app.FakeBcr
import ca.bcr.app.MemoryStore
import ca.bcr.app.Rig
import java.io.IOException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class AuthVaultTest {
    private val server = FakeBcr()
    private val secrets = MemoryStore()
    private var clock = 1_000_000_000L
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private fun rig() = Rig(server, scope, secrets, now = { clock })
    private val refreshes get() = server.names().count { it == "token:refresh_token" }

    private suspend fun Rig.open(): Session {
        server.user("a@exemple.ca", "motdepasse")
        return auth.signIn("a@exemple.ca", "motdepasse").also { vault.adopt(it) }
    }

    @Test fun parallelCallsShareOneRenewalAndTheNewTokensSurviveARestart() = runBlocking {
        val rig = rig()
        val old = rig.open()
        assertEquals(old.access, rig.vault.token())
        clock += 3_545_000
        val tokens = List(8) { async(Dispatchers.Default) { rig.vault.token() } }.awaitAll()
        assertEquals(1, tokens.toSet().size)
        assertNotEquals(old.access, tokens.first())
        assertEquals(1, refreshes)
        assertEquals(tokens.first(), rig().vault.token())
        assertEquals(1, refreshes)
    }

    @Test fun leavingTheScreenDuringARenewalKeepsTheRotatedTokens() = runBlocking {
        val rig = rig()
        val old = rig.open()
        clock += 3_600_000
        val gate = CountDownLatch(1)
        server.before = { if (it.name == "token:refresh_token") gate.await(5, TimeUnit.SECONDS); null }
        val screen = async(Dispatchers.Default) { rig.vault.token() }
        withTimeout(5_000) { while (refreshes == 0) delay(5) }
        screen.cancelAndJoin()
        gate.countDown()
        assertNotEquals(old.access, rig.vault.token())
        assertEquals(1, refreshes)
    }

    @Test fun anOutageKeepsTheSessionButARefusalErasesIt() = runBlocking {
        val rig = rig()
        rig.open()
        var ended = 0
        rig.vault.onEnded = { ended++ }
        clock += 3_600_000
        server.before = { if (it.name == "token:refresh_token") throw IOException() else null }
        try { rig.vault.token(); fail() } catch (failure: Failure.Offline) {
            // L’appel lui-même n’est jamais parti : une suppression ne serait pas ambiguë.
            assertFalse(failure.mayHaveArrived)
        }
        server.before = { if (it.name == "token:refresh_token") 503 to "panne" else null }
        try { rig.vault.token(); fail() } catch (failure: Failure) { assertFalse(failure.outcomeUnknown) }
        assertNotNull(secrets.values["session"])
        assertEquals(0, ended)

        server.before = { null }
        server.revokeAll()
        try { rig.vault.token(); fail() } catch (failure: Failure) { assertTrue(failure.sessionEnded) }
        assertNull(secrets.values["session"])
        assertNull(rig.vault.token())
        assertEquals(1, ended)
    }

    @Test fun aLateRenewalNeverReopensTheAccountJustLeft() = runBlocking {
        val rig = rig()
        rig.open()
        clock += 3_600_000
        val gate = CountDownLatch(1)
        server.before = { if (it.name == "token:refresh_token") gate.await(5, TimeUnit.SECONDS); null }
        val late = async(Dispatchers.Default) { runCatching { rig.vault.token() } }
        withTimeout(5_000) { while (refreshes == 0) delay(5) }
        rig.vault.clear()
        gate.countDown()
        assertTrue(late.await().isFailure)
        assertNull(rig.vault.current())
        assertNull(secrets.values["session"])
        // Les deux sessions, l’ancienne et la tardive, sont fermées sur le serveur.
        withTimeout(5_000) { while (server.names().count { it == "logout" } < 2) delay(5) }
    }

    @Test fun aWrongDeviceClockIsRepairedOnceWithoutAskingToSignIn() = runBlocking {
        val rig = rig()
        val old = rig.open()
        server.expireAccess()
        val me = rig.client.call("bcr_me_v1", ca.bcr.app.account.Me.serializer(), account = true)
        assertEquals("onboarding", me.state)
        assertNotEquals(old.access, rig.vault.token())
        assertEquals(1, refreshes)
    }

    @Test fun corruptedOrMissingValuesMeanNoSession() = runBlocking {
        secrets.values["session"] = "{illisible"
        assertNull(rig().vault.current())
        assertNull(Session("abc", "r", 0).user)
        assertNull(Session("a.%%%.c", "r", 0).user)
        assertFalse(Session("secret", "aussi", 0).toString().contains("secret"))
    }
}
