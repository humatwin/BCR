package ca.bcr.app.shop

import android.app.Activity
import ca.bcr.app.FakeMarket
import ca.bcr.app.Loop
import ca.bcr.app.R
import ca.bcr.app.account.Follower
import ca.bcr.app.account.Mode
import ca.bcr.app.lost
import ca.bcr.app.welcome.Message
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

/** Argent réel derrière ces règles : chaque cas dit ce qui est livré, confirmé à Google, ou retenu. */
class ShopTest {
    private val market = FakeMarket()
    @get:Rule internal val loop = Loop(market)
    private val server get() = loop.server
    private val wallet get() = server.wallet
    private val shop get() = loop.services.shop
    private val state get() = shop.state.value
    private val account get() = loop.services.account
    private val screen = Activity()

    private fun signIn(email: String = "jo@exemple.ca"): String = runBlocking {
        val user = server.users.firstOrNull { it.email == email } ?: server.user(email, "motdepasse", true, "athlete")
        account.start()
        account.signIn(email, "motdepasse", Mode.Athlete, Follower.Parent, "fr")
        account.finish()
        ready()
        user.id
    }

    private fun ready() = loop.until { state.rights != null && !state.busy }
    private fun load() { shop.load(); ready() }
    private fun buy(product: Product) { shop.buy(screen, product) }
    private fun sent() = server.count("purchases")
    private fun error() = (state.error as Message.Local).id
    private fun receipt(product: Product, account: String?, token: String = "ailleurs") = Receipt(product, token, account)

    @Test fun nothingIsSoldWithoutTheServersSignal() {
        wallet.play = false
        signIn()
        assertFalse("Le champ de l’App Store ne suffit pas.", state.open)
        assertTrue(Product.entries.none(state::sells))
        assertEquals("Aucun prix demandé à Google.", 0, market.asked.get())
        buy(Product.Monthly)
        loop.settle()
        assertTrue(market.opened.isEmpty())
    }

    @Test fun aGuestAsksNothing() {
        runBlocking { account.start(); account.continueAsGuest() }
        shop.load()
        loop.settle()
        assertEquals(0, server.count("bcr_analyst_wallet_v1"))
        assertFalse(state.open)
    }

    @Test fun aSubscriptionIsVerifiedThenConfirmed() {
        val user = signIn()
        assertEquals(listOf(Product.Monthly, Product.Coach, Product.Single), state.offers.map { it.product })
        buy(Product.Monthly)
        loop.until { market.finished.isNotEmpty() && !state.busy }
        assertEquals("Google ne reçoit que le jeton aléatoire.", listOf(Product.Monthly to wallet.token(user)), market.opened.toList())
        assertEquals("monthly", state.rights?.plan)
        assertTrue(state.thanks)
        assertEquals(listOf("preuve-1"), market.finished.toList())
        assertEquals(1, sent())
        assertTrue("Aucun second abonnement.", Product.entries.none(state::sells))
        load()
        assertEquals("Un abonnement confirmé ne repart pas.", 1, sent())
    }

    @Test fun aSingleAnalysisCanBeBoughtAgain() {
        signIn()
        repeat(2) { round ->
            buy(Product.Single)
            loop.until { market.finished.size == round + 1 && !state.busy }
        }
        assertEquals(2, state.rights?.credits)
        assertTrue(market.bought.isEmpty())
    }

    @Test fun aDoubleTapOpensOneWindow() {
        signIn()
        buy(Product.Coach); buy(Product.Coach)
        loop.until { market.finished.isNotEmpty() && !state.busy }
        assertEquals(1, market.opened.size)
    }

    @Test fun aLostAnswerNeverConfirmsAndIsTakenUpAgain() {
        signIn()
        server.after = lost("purchases")
        buy(Product.Single)
        loop.until { state.error != null && !state.busy }
        assertEquals(R.string.shop_unconfirmed, error())
        assertTrue("Rien n’est confirmé sans réponse.", market.finished.isEmpty())
        assertTrue("Aucun second paiement avant la réponse.", Product.entries.none(state::sells))
        buy(Product.Coach)
        loop.settle()
        assertEquals(1, market.opened.size)
        server.after = {}
        load()
        assertEquals("Livré une seule fois malgré deux envois.", 1, state.rights?.credits)
        assertEquals(listOf("preuve-1"), market.finished.toList())
        assertNull(state.error)
        assertTrue(state.sells(Product.Coach))
    }

    @Test fun aRefusedProofIsNotConfirmed() {
        signIn()
        wallet.refuses = true
        buy(Product.Monthly)
        loop.until { state.error != null && !state.busy }
        assertEquals(R.string.shop_unconfirmed, error())
        assertFalse(state.thanks)
        assertTrue(Product.entries.none(state::sells))
        assertTrue(market.finished.isEmpty())
        assertEquals(false, state.rights?.member)
    }

    @Test fun aPurchaseGoogleForgotToCloseIsRetried() {
        signIn()
        market.failFinish = true
        buy(Product.Single)
        loop.until { state.thanks && !state.busy }
        market.failFinish = false
        load()
        assertEquals(listOf("preuve-1"), market.finished.toList())
        assertEquals(1, state.rights?.credits)
    }

    @Test fun aPendingPaymentGivesNothingUntilItIsAccepted() {
        val user = signIn()
        market.answer = { Outcome.Bought(listOf(it.copy(pending = true))) }
        buy(Product.Monthly)
        loop.until { state.pending && !state.busy }
        assertEquals(0, sent())
        assertTrue(Product.entries.none(state::sells))
        // Acceptée plus tard, l’app ouverte.
        val paid = Receipt(Product.Monthly, "preuve-1", wallet.token(user))
        market.bought += paid
        market.send(Outcome.Bought(listOf(paid)))
        loop.until { state.rights?.member == true && !state.busy }
        assertFalse(state.pending)
        assertEquals(listOf("preuve-1"), market.finished.toList())
    }

    @Test fun aPurchaseMadeWhileTheAppWasClosedArrivesAtSignIn() {
        market.bought += receipt(Product.Coach, account = null)
        signIn()
        loop.until { market.finished.isNotEmpty() && !state.busy }
        assertTrue(state.rights!!.coach)
    }

    @Test fun anotherAccountsPurchaseIsLeftAlone() {
        market.bought += receipt(Product.Monthly, account = "un-autre-compte")
        signIn()
        load()
        assertEquals(0, sent())
        assertTrue(market.finished.isEmpty())
        market.answer = { Outcome.AlreadyOwned }
        buy(Product.Monthly)
        loop.until { state.error != null && !state.busy }
        assertEquals(R.string.shop_error_other, error())
    }

    @Test fun aSuspendedSubscriptionGivesNoRightAndSellsNothing() {
        val user = signIn()
        market.bought += Receipt(Product.Monthly, "ancien", wallet.token(user), suspended = true, finished = true)
        load()
        assertTrue(state.suspended)
        assertEquals(0, sent())
        assertTrue(state.open && Product.entries.none(state::sells))
    }

    @Test fun anIphoneSubscriptionCountsButIsManagedElsewhere() {
        wallet.plan = "monthly"; wallet.apple = true
        signIn()
        assertEquals(true, state.rights?.member)
        assertEquals(false, state.rights?.playMember)
        assertTrue(Product.entries.none(state::sells))
        wallet.remaining = 0
        load()
        assertEquals("Une unité s’ajoute quand le mois est épuisé.", listOf(Product.Single), Product.entries.filter(state::sells))
    }

    @Test fun rightsAreReadAgainBeforePaying() {
        signIn()
        // Abonnement pris sur un autre appareil depuis l’ouverture de l’écran.
        wallet.plan = "coach"; wallet.apple = true
        buy(Product.Monthly)
        loop.until { state.rights?.member == true && !state.busy }
        assertTrue(market.opened.isEmpty())
    }

    @Test fun cancellingSaysNothing() {
        signIn()
        market.answer = { Outcome.Cancelled }
        buy(Product.Monthly)
        loop.until { market.opened.isNotEmpty() && !state.busy }
        loop.settle()
        assertNull(state.error)
        assertTrue(state.sells(Product.Monthly))
    }

    @Test fun aPhoneWithoutGooglePlaySaysSo() {
        market.failure = MarketReason.Unavailable
        signIn()
        assertEquals(R.string.shop_error_unavailable, error())
        assertTrue(state.offers.isEmpty())
        assertEquals("Le reste du compte se lit quand même.", false, state.rights?.member)
    }

    @Test fun leavingTheAccountForgetsItsRights() {
        signIn()
        buy(Product.Monthly)
        loop.until { market.finished.isNotEmpty() && !state.busy }
        wallet.plan = null
        runBlocking { account.signOut(erase = false) }
        loop.until { state == ShopState() }
        signIn("alex@exemple.ca")
        loop.settle()
        assertEquals(false, state.rights?.member)
        assertEquals("L’abonnement du premier compte n’est pas offert au second.", 1, sent())
    }
}
