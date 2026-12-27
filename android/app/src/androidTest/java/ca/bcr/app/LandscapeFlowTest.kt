package ca.bcr.app

import android.content.pm.ActivityInfo
import android.content.res.Configuration
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.test.espresso.Espresso
import org.junit.Test

/** Téléphone couché, l’écran le plus bas que BCR rencontre : chaque action reste atteignable. */
class LandscapeFlowTest : FlowTest() {
    private fun turn() {
        rule.activity.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
        rule.waitUntil(8_000) { rule.activity.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE }
    }

    /** Ouvre la première ligne de ce nom, en défilant jusqu’à elle au besoin. */
    private fun row(name: String) {
        val match = hasContentDescription(name, substring = true)
        rule.onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(match)
        rule.onAllNodes(match).onFirst().performClick()
    }

    private fun line(text: String) {
        reach(text)
        rule.onAllNodes(hasText(text)).onFirst().performClick()
    }

    private fun tour(suffix: String, scale: Float) {
        turn()
        open(scale = scale)
        shoot("paysage-modes$suffix")
        tap("INVITÉ")
        wait("Classements")
        shoot("paysage-accueil$suffix")
        tap("Classements")
        wait("Comprendre ma cote")
        shoot("paysage-classements$suffix")
        row(FakeSport.name(6))
        waitName("Partager la fiche")
        shoot("paysage-fiche$suffix")
        reach("C'est ma fiche")
        reach("Matchs")
        shoot("paysage-fiche-onglets$suffix")
        rule.onNodeWithContentDescription("Partager la fiche").performClick()
        rule.waitUntil(15_000) { sent.isNotEmpty() }
        tap("Tournois")
        waitName("Tournois favoris")
        shoot("paysage-tournois$suffix")
        line("Championnat universitaire fictif")
        waitName("Ajouter aux favoris")
        shoot("paysage-tournoi$suffix")
        tap("Plus")
        wait("Explorer")
        shoot("paysage-plus$suffix")
        tap("RÉGLAGES")
        wait("Notifications")
        tap("Notifications")
        waitName("Retour")
        shoot("paysage-alertes$suffix")
    }

    @Test fun everyMainScreenWorksLyingDown() = tour("", 1f)

    @Test fun everyMainScreenWorksLyingDownAtLargeText() = tour("-200", 2f)

    @Test fun signingInWorksLyingDown() {
        server.user("jo@exemple.ca", "motdepasse", true, "athlete")
        turn()
        open()
        tap("JOUEUR")
        tap("J'ai déjà un compte")
        type("Courriel", "jo@exemple.ca")
        shoot("paysage-connexion-clavier")
        type("Mot de passe", "motdepasse")
        Espresso.closeSoftKeyboard()
        tap("Me connecter")
        wait("ASSOCIE TA FICHE")
    }
}
