package ca.bcr.app

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollTo
import androidx.test.espresso.Espresso
import ca.bcr.app.shop.Outcome
import ca.bcr.app.shop.Product
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Écran d’abonnement relié à une fausse boutique. Prix fictifs, aucun paiement. */
class ShopFlowTest : FlowTest(FakeMarket()) {
    private val shop get() = market!!

    private fun signIn(language: String = "fr", scale: Float = 1f) {
        val french = language == "fr"
        server.user("jo@exemple.ca", "motdepasse", true, "athlete").athlete = FakeSport.id(7)
        open(language, scale)
        tap(if (french) "JOUEUR" else "PLAYER")
        tap(if (french) "J'ai déjà un compte" else "I already have an account")
        type(if (french) "Courriel" else "Email", "jo@exemple.ca")
        type(if (french) "Mot de passe" else "Password", "motdepasse")
        Espresso.closeSoftKeyboard()
        tap(if (french) "Me connecter" else "Sign in")
        wait(if (french) "OUVERTURE DE LA SAISON" else "SEASON OPENER")
        settings()
    }

    @Test fun nothingShowsWhileTheServerKeepsTheShopClosed() {
        server.wallet.play = false
        signIn()
        rule.waitUntil(8_000) { server.count("bcr_analyst_wallet_v1") > 0 }
        rule.waitForIdle()
        rule.onNodeWithText("Abonnement").assertDoesNotExist()
        assertEquals(0, shop.asked.get())
    }

    @Test fun aMonthIsBoughtThenShownAndRememberedAtDeletion() {
        signIn()
        wait("Abonnement")
        shoot("abonnement-reglages-fr")
        tap("Abonnement")
        wait("BCR Mensuel")
        rule.onNodeWithText("Google Play facture ton compte chaque mois", substring = true).performScrollTo().assertIsDisplayed()
        shoot("abonnement-offres-bas-fr")
        rule.onNodeWithText("Aucune analyse disponible").performScrollTo()
        shoot("abonnement-offres-fr")
        tap("S’abonner pour 1,11 $ par mois")
        wait("C’est fait. Ton achat est ajouté à ton compte BCR.")
        wait("Il te reste 5 analyses")
        assertEquals(listOf("preuve-1"), shop.finished.toList())
        rule.onNodeWithText("S’abonner pour 2,22 $ par mois").assertDoesNotExist()
        rule.onNodeWithText("Gérer l’abonnement").performScrollTo().assertIsDisplayed()
        shoot("abonnement-actif-fr")
        back()
        tap("Supprimer mon compte")
        wait("Gérer l’abonnement")
        rule.onNodeWithText("Annule-le d’abord là où tu l’as acheté.", substring = true).assertExists()
        shoot("abonnement-suppression-fr")
    }

    @Test fun aLostAnswerIsExplainedThenRetried() {
        signIn()
        wait("Abonnement")
        tap("Abonnement")
        wait("BCR Mensuel")
        server.after = lost("purchases")
        tap("Acheter pour 3,33 $")
        until("Google a ton achat, mais BCR ne l’a pas encore confirmé.")
        rule.waitForIdle()
        rule.onNodeWithText("Google a ton achat", substring = true).assertIsDisplayed()
        rule.onNodeWithText("S’abonner pour 2,22 $ par mois").assertDoesNotExist()
        shoot("abonnement-non-confirme-fr")
        server.after = {}
        tap("Réessayer")
        wait("Il te reste 1 analyse")
        assertEquals(1, server.wallet.credits)
    }

    @Test fun largeEnglishTextStaysReadable() {
        shop.answer = { Outcome.Bought(listOf(it.copy(pending = true))) }
        signIn("en", 2f)
        wait("Subscription")
        tap("Subscription")
        wait("BCR Monthly")
        rule.onNodeWithText("Subscribe for 1,11 $ per month").performScrollTo()
        shoot("abonnement-offres-en-200")
        tap("Subscribe for 1,11 $ per month")
        until("Your payment is pending with Google.")
        assertTrue(shop.opened.single().first == Product.Monthly)
        assertEquals(0, server.count("purchases"))
        shoot("abonnement-attente-en-200")
    }

    private fun until(text: String) = rule.waitUntil(8_000) {
        rule.onAllNodes(androidx.compose.ui.test.hasText(text, substring = true)).fetchSemanticsNodes().isNotEmpty()
    }
}
