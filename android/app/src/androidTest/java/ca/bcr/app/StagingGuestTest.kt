package ca.bcr.app

import androidx.test.platform.app.InstrumentationRegistry
import ca.bcr.app.account.Me
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * Vrai serveur de staging, seulement sur demande :
 * `-Pandroid.testInstrumentationRunnerArguments.staging=oui`. Une lecture d’invité, rien n’est écrit.
 */
class StagingGuestTest {
    @Test fun theAppReachesStagingAsAGuest() {
        val tools = InstrumentationRegistry.getInstrumentation()
        assumeTrue(InstrumentationRegistry.getArguments().getString("staging") == "oui")
        assertEquals("staging", BuildConfig.BCR_ENVIRONMENT)
        val app = tools.targetContext.applicationContext as BcrApp
        assertEquals("guest", runBlocking { app.services.client.call("bcr_me_v1", Me.serializer()) }.state)
    }
}
