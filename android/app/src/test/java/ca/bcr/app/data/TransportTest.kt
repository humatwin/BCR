package ca.bcr.app.data

import java.util.concurrent.TimeUnit
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import mockwebserver3.SocketEffect
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** Vraies connexions vers un serveur local : en-têtes, délais, coupures et redirections. */
class TransportTest {
    private val server = MockWebServer()
    private val body = JsonObject(mapOf("a" to JsonPrimitive("é")))

    @Before fun open() = server.start()
    @After fun close() = server.close()

    private fun transport(millis: Long = 5_000) =
        Transport(server.url("/"), "sb_publishable_essai", Transport.client(millis))

    private suspend fun failure(block: suspend () -> Unit): Failure = try {
        block()
        error("Un échec était attendu.")
    } catch (failure: Failure) {
        failure
    }

    @Test fun sendsTheKeyAndTheTokenOnlyWhenThereIsOne() = runBlocking {
        repeat(2) { server.enqueue(MockResponse(body = "{}")) }
        transport().send("rest/v1/rpc/bcr_me_v1", body)
        transport().send("auth/v1/token", body, query = "grant_type" to "password", bearer = "jeton")
        val guest = server.takeRequest()
        assertEquals("/rest/v1/rpc/bcr_me_v1", guest.url.encodedPath)
        assertEquals("sb_publishable_essai", guest.headers["apikey"])
        assertNull(guest.headers["Authorization"])
        assertEquals("""{"a":"é"}""", guest.body?.utf8())
        val signed = server.takeRequest()
        assertEquals("grant_type=password", signed.url.query)
        assertEquals("Bearer jeton", signed.headers["Authorization"])
    }

    @Test fun neverFollowsARedirectWithTheToken() = runBlocking {
        val other = MockWebServer().apply { start() }
        server.enqueue(MockResponse.Builder().code(307).addHeader("Location", other.url("/vol")).build())
        assertEquals(307, transport().send("x", body, bearer = "jeton").status)
        assertEquals(0, other.requestCount)
        other.close()
    }

    @Test fun aLostReplyIsSentOnceAndReportedAsPossiblyDone() = runBlocking {
        server.enqueue(MockResponse.Builder().onResponseStart(SocketEffect.CloseSocket()).build())
        val lost = failure { transport().send("x", body) }
        assertTrue((lost as Failure.Offline).mayHaveArrived)
        server.enqueue(MockResponse.Builder().headersDelay(3, TimeUnit.SECONDS).body("{}").build())
        val slow = failure { transport(300).send("x", body) }
        assertTrue((slow as Failure.Offline).mayHaveArrived)
        assertEquals(2, server.requestCount)
    }

    @Test fun anUnreachableServerIsKnownToHaveReceivedNothing() = runBlocking {
        val gone = transport()
        server.close()
        assertFalse((failure { gone.send("x", body) } as Failure.Offline).mayHaveArrived)
    }

    @Test fun leavingTheScreenCancelsTheCall() = runBlocking {
        server.enqueue(MockResponse.Builder().headersDelay(4, TimeUnit.SECONDS).body("{}").build())
        val call = async { transport().send("x", body) }
        delay(200)
        val start = System.nanoTime()
        call.cancelAndJoin()
        assertTrue(System.nanoTime() - start < 1_000_000_000)
    }

    @Test fun environmentsCannotBeMixedOrLeftEmpty() {
        val key = "sb_publishable_0123456789"
        assertEquals("https://abc.supabase.co/", Environment.resolve("staging", "https://abc.supabase.co", key)?.url)
        for ((name, url, bad) in listOf(
            Triple("production", "", ""),
            Triple("autre", "https://abc.supabase.co", key),
            Triple("staging", "http://abc.supabase.co", key),
            Triple("staging", "https://abc.supabase.co.exemple.ca", key),
            Triple("staging", "https://moi@abc.supabase.co", key),
            Triple("staging", "https://abc.supabase.co:8443", key),
            Triple("staging", "https://abc.supabase.co/rest", key),
            Triple("staging", "https://abc.supabase.co", "sb_" + "secret_0123456789abcdef"),
        )) assertNull("$name $url", Environment.resolve(name, url, bad))
    }
}
