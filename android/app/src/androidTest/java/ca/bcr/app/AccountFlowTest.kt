package ca.bcr.app

import androidx.compose.ui.test.assertHasClickAction
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.espresso.Espresso
import ca.bcr.app.account.Entry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Du choix de la langue à la suppression du compte. */
class AccountFlowTest : FlowTest() {
    @Test fun guestSeesSettingsAndCanComeBack() {
        open()
        shoot("modes-fr")
        tap("INVITÉ")
        settings()
        shoot("reglages-invite-fr")
        rule.onNodeWithText("Politique de confidentialité").performScrollTo().assertHasClickAction()
        rule.onNodeWithText("Supprimer mon compte").assertDoesNotExist()
        tap("Créer un compte ou me connecter")
        wait("Choisis ta langue")
        // L’invité ne fait que des lectures publiques.
        assertEquals(setOf("bcr_home_announcements_v1", "bcr_journal_home_v1", "bcr_live_v1", "bcr_highlights_v1"), server.names().toSet())
        assertTrue(server.calls.toList().all { it.bearer == null })
    }

    @Test fun aNewPlayerRegistersConfirmsAndEnters() {
        open()
        tap("JOUEUR")
        shoot("joueur-fr")
        tap("Créer mon compte")
        wait("AVANT DE COMMENCER")
        rule.onNodeWithText("Continuer").assertIsNotEnabled()
        type("Ton âge", "13")
        wait("Il faut avoir 14 ans ou plus pour ouvrir un compte. Demande à un parent d'ouvrir son propre compte en mode Coach / Parent.")
        shoot("trop-jeune-fr")
        rule.runOnUiThread { welcome.age("") }
        type("Ton âge", "17")
        Espresso.closeSoftKeyboard()
        rule.onNodeWithContentDescription("Ta province").performScrollTo().performClick()
        wait("Yukon")
        shoot("provinces-fr")
        tap("Québec")
        tap("J'ai compris")
        shoot("admissibilite-fr")
        rule.onNodeWithText("Continuer").assertIsEnabled()
        tap("Continuer")
        wait("TON COMPTE")
        shoot("inscription-fr")
        type("Courriel", "jo@exemple.ca")
        type("Choisis un mot de passe", "motdepasse")
        type("Confirme le mot de passe", "motdepass!")
        wait("Les deux mots de passe sont différents.")
        rule.onNodeWithText("Créer mon compte").assertIsNotEnabled()
        rule.runOnUiThread { welcome.confirmation("motdepasse") }
        Espresso.closeSoftKeyboard()
        tap("Créer mon compte")
        wait("VÉRIFIE TA BOÎTE COURRIEL")
        rule.onNodeWithText("Renvoyer le courriel").assertIsNotEnabled()
        shoot("courriel-fr")
        tap("J'ai confirmé, me connecter")
        wait("Confirme d'abord ton adresse avec le lien reçu par courriel.")
        server.users.single().confirmed = true
        tap("J'ai confirmé, me connecter")
        wait("ASSOCIE TA FICHE")
        tap("Plus tard")
        settings()
        rule.onNodeWithText("Joueur").assertExists()
        shoot("reglages-compte-fr")
        assertEquals(listOf("athlete"), server.users.single().roles)
    }

    @Test fun signInErrorsThenDeletionAreClear() {
        server.user("jo@exemple.ca", "motdepasse", true, "athlete")
        open("en")
        shoot("modes-en")
        tap("COACH / PARENT")
        tap("COACH")
        shoot("coach-en")
        tap("I already have an account")
        wait("SIGN IN")
        type("Email", "jo@exemple.ca")
        type("Password", "mauvais!!")
        Espresso.closeSoftKeyboard()
        tap("Sign in")
        wait("Incorrect email or password.")
        shoot("connexion-refus-en")
        rule.runOnUiThread { welcome.password("motdepasse") }
        tap("Sign in")
        settings()
        rule.onNodeWithText("Coach").assertExists()
        tap("Delete my account")
        wait("Delete your BCR account?")
        shoot("suppression-en")
        server.after = lost("bcr_account_delete_v1")
        tap("Delete permanently")
        wait("The server’s reply was lost. Your account may already be deleted. Check your connection before trying again.")
        server.after = {}
        tap("OK")
        tap("Delete my account")
        wait("Delete permanently")
        tap("Delete permanently")
        wait("Choose your language")
        wait("The server’s reply was lost. Your account may be deleted, but BCR can’t confirm it. Try signing in to check.")
        shoot("suppression-inconnue-en")
        assertNull(rig.store.state.value.entry)
    }

    @Test fun forgottenPasswordAndModeChange() {
        server.user("jo@exemple.ca", "ancienmot", true, "athlete")
        open()
        tap("JOUEUR")
        tap("J'ai déjà un compte")
        shoot("connexion-fr")
        tap("Mot de passe oublié")
        shoot("recuperation-fr")
        type("Courriel", "jo@exemple.ca")
        Espresso.closeSoftKeyboard()
        tap("Envoyer le code")
        wait("CODE REÇU")
        type("Code reçu", "123456")
        type("Choisis un mot de passe", "nouveaumot")
        type("Confirme le mot de passe", "nouveaumot")
        shoot("nouveau-mot-de-passe-fr")
        tap("Changer et me connecter")
        wait("ASSOCIE TA FICHE")
        tap("Plus tard")
        settings()
        tap("Changer de compte ou de mode")
        shoot("changer-fr")
        tap("Changer de mode")
        wait("BIENVENUE")
        rule.onNodeWithText("INVITÉ").assertDoesNotExist()
        tap("PHOTOGRAPHE")
        tap("Utiliser ce mode")
        wait("CONTRAT PHOTOGRAPHE")
        wait("Texte 2026-1")
        rule.onNodeWithText("Signer le contrat").assertIsNotEnabled()
        tap("J'ai lu le contrat et je l'accepte.")
        shoot("contrat-fr")
        tap("Signer le contrat")
        settings()
        assertEquals(Entry.Account, rig.store.state.value.entry)
        assertEquals("photographer", server.users.single().active)
    }

    /** Texte à 200 % : chaque bouton reste atteignable par défilement. */
    @Test fun largeTextKeepsEveryActionReachable() {
        open(scale = 2f)
        shoot("modes-fr-200")
        tap("COACH / PARENT")
        shoot("coach-fr-200")
        tap("Créer mon compte")
        type("Ton âge", "30")
        rule.runOnUiThread { welcome.province("QC"); welcome.understood(true) }
        shoot("admissibilite-fr-200")
        tap("Continuer")
        wait("TON COMPTE")
        rule.runOnUiThread {
            welcome.email("jo@exemple.ca"); welcome.password("motdepasse"); welcome.confirmation("motdepasse")
        }
        shoot("inscription-fr-200")
        tap("Créer mon compte")
        wait("VÉRIFIE TA BOÎTE COURRIEL")
        shoot("courriel-fr-200")
        rule.onAllNodes(hasScrollAction()).fetchSemanticsNodes().isNotEmpty()
        rule.onNodeWithContentDescription("Retour").performClick()
        wait("TON COMPTE")
    }
}
