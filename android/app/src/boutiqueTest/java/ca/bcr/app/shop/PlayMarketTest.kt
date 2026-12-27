package ca.bcr.app.shop

import android.content.pm.PackageManager
import android.util.Log
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Vraie bibliothèque de Google, sans produit ni compte : elle doit répondre ou refuser, jamais bloquer ni fermer l’app. */
class PlayMarketTest {
    private val market = market(InstrumentationRegistry.getInstrumentation().targetContext)!!

    private val play = try {
        InstrumentationRegistry.getInstrumentation().targetContext.packageManager.getPackageInfo("com.android.vending", 0)
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    private fun <T> ask(name: String, question: suspend () -> List<T>) = runBlocking {
        try {
            withTimeout(30_000) { assertTrue(question().isEmpty()) }
            Log.i("PlayMarketTest", "$name: vide")
        } catch (failure: MarketFailure) {
            Log.i("PlayMarketTest", "$name: ${failure.reason}")
            if (!play) assertEquals("Sans Google Play, le message le dit.", MarketReason.Unavailable, failure.reason)
        }
    }

    @Test fun aPhoneWithoutProductsAnswersCleanly() {
        ask("offres", market::offers)
        ask("achats", market::owned)
    }
}
