package ca.bcr.app

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.test.espresso.Espresso
import java.io.IOException
import org.junit.Test

/** Chaque écran relié au réseau : coupure, reprise lente, puis contenu. Rien ne reste bloqué ni vide. */
class NetworkFlowTest : FlowTest() {
    private fun cut() { server.before = { throw IOException("coupure") } }
    private fun restore() { server.before = { null } }

    /** Ouvre un écran pendant une coupure, puis reprend sur un réseau lent. */
    private fun lost(name: String, shown: () -> Unit, open: () -> Unit) {
        rule.waitForIdle()
        cut()
        open()
        wait("Réessayer")
        shoot("coupure-$name")
        server.before = { Thread.sleep(1_800); null }
        rule.onAllNodes(hasText("Réessayer")).onFirst().performSemanticsAction(SemanticsActions.OnClick)
        shoot("lent-$name")
        shown()
        rule.onNodeWithText("Réessayer").assertDoesNotExist()
        restore()
    }

    private fun guest() {
        open()
        tap("INVITÉ")
        wait("OUVERTURE DE LA SAISON")
    }

    private fun row(name: String) = rule.onAllNodes(hasContentDescription(name, substring = true)).onFirst().performClick()

    @Test fun rankingsProfilesAndDuelsComeBack() {
        guest()
        lost("classements", { waitName(FakeSport.name(6)) }) { tap("Classements") }
        lost("fiche", { wait("Photo 1") }) { row(FakeSport.name(6)) }
        lost("face-a-face", { wait("CARRIÈRE EN SIMPLE") }) {
            restore()
            tap("H2H")
            waitName(FakeSport.name(3))
            cut()
            row(FakeSport.name(2))
        }
    }

    @Test fun profileTabsComeBack() {
        guest()
        tap("Classements")
        waitName(FakeSport.name(6))
        // La fiche arrive, tout le reste est coupé.
        server.before = { if (it.name == "bcr_profile_v1") null else throw IOException("coupure") }
        row(FakeSport.name(6))
        wait("Matchs")
        lost("fiche-photos", { wait("Photo 1") }) {}
        lost("fiche-matchs", { wait("Omnium fictif 0") }) { tap("Matchs") }
        lost("fiche-h2h", { waitName(FakeSport.name(3)) }) { tap("H2H") }
    }

    @Test fun searchTournamentsAndMatchesComeBack() {
        guest()
        lost("joueurs", { waitName(FakeSport.name(3)) }) {
            tap("Chercher un joueur")
            type("Nom du joueur", "essai")
            Espresso.closeSoftKeyboard()
        }
        lost("tournois", { wait("Circuit fictif de janvier") }) { tap("Tournois") }
        lost("tournoi", { wait("Voir les tableaux") }) { tap("Championnat universitaire fictif") }
        waitName("Tableau : Tous les tableaux")
        rule.onNodeWithContentDescription("Tableau : Tous les tableaux").performClick()
        wait("SM U19 A")
        rule.onAllNodes(hasText("SM U19 A")).onFirst().performClick()
        wait("En correction")
        lost("match", { wait("GAGNANT") }) { rule.onAllNodes(hasText("En correction", substring = true)).onFirst().performClick() }
    }

    @Test fun theJournalComesBack() {
        server.user("jo@exemple.ca", "motdepasse", true, "athlete").athlete = FakeSport.id(7)
        open()
        tap("JOUEUR")
        tap("J'ai déjà un compte")
        type("Courriel", "jo@exemple.ca")
        type("Mot de passe", "motdepasse")
        Espresso.closeSoftKeyboard()
        tap("Me connecter")
        wait("OUVERTURE DE LA SAISON")
        lost("archives", { wait("Un mois serré") }) { tap("Toutes les éditions") }
        lost("edition", { wait("UN MOIS SERRÉ") }) { tap("Un mois serré") }
        lost("mon-mois", { wait("18 matchs") }) { rule.onNodeWithText("Ton mois en chiffres").performScrollTo().performClick() }
        settings()
        lost("presente-toi", { wait("Sherbrooke") }) { tap("À propos") }
    }

    /** Sans réseau dès l’ouverture, l’accueil présente BCR au lieu d’une erreur, puis se remplit. */
    @Test fun homeOpensWithoutNetwork() {
        cut()
        open()
        tap("INVITÉ")
        wait("Accueil")
        rule.waitForIdle()
        rule.onNodeWithText("Réessayer").assertDoesNotExist()
        shoot("coupure-accueil")
        restore()
        tap("Plus")
        tap("Accueil")
        wait("OUVERTURE DE LA SAISON")
    }
}
