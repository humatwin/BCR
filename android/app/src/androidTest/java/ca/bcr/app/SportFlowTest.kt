package ca.bcr.app

import android.animation.ValueAnimator
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Accueil, Journal, classements, joueurs, Ma fiche et Plus. Tous les noms sont fictifs. */
class SportFlowTest : FlowTest("etape4") {
    private fun guest(language: String = "fr", scale: Float = 1f) {
        open(language, scale)
        tap(if (language == "fr") "INVITÉ" else "GUEST")
        wait(if (language == "fr") "OUVERTURE DE LA SAISON" else "SEASON OPENER")
    }

    private fun waitName(name: String) = rule.waitUntil(8_000) {
        rule.onAllNodes(hasContentDescription(name, substring = true)).fetchSemanticsNodes().isNotEmpty()
    }

    private fun reach(text: String) =
        rule.onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasText(text))

    private fun back() = rule.onNodeWithContentDescription("Retour").performClick()

    @Test fun homeLeadsToTheJournalAndItsArchive() {
        guest()
        wait("Le Journal de janvier paraît dans 5 jours")
        shoot("accueil-fr")
        rule.onNodeWithText("Accueil").assertIsSelected()
        tap("Toutes les éditions")
        wait("Premiers titres")
        shoot("archives-fr")
        tap("Un mois serré")
        wait("Mentions du mois".uppercase())
        shoot("edition-fr")
        reach("Québec")
        tap("Québec")
        rule.waitForIdle()
        shoot("edition-classements-fr")
        back()
        wait("Premiers titres")
        back()
        wait("OUVERTURE DE LA SAISON")
        // Les deux langues du Journal arrivent ensemble : une seule lecture par écran.
        assertEquals(1, server.count("bcr_journal_home_v1"))
        assertEquals(1, server.count("bcr_journal_archive_v1"))
    }

    @Test fun theCarouselTurnsEverySevenSeconds() {
        guest()
        assumeTrue(ValueAnimator.areAnimatorsEnabled())
        rule.onNodeWithText("OUVERTURE DE LA SAISON", substring = true).assertIsDisplayed()
        rule.mainClock.advanceTimeBy(8_500)
        rule.waitForIdle()
        rule.onNodeWithText("DEUXIÈME ANNONCE").assertIsDisplayed()
    }

    @Test fun aFreshEditionOpensByItselfOnce() {
        server.before = {
            if (it.name == "bcr_journal_home_v1") {
                200 to """{"next":null,"latest":{"month":"2026-12-01","title":{"fr":"Un mois serré","en":"A tight month"},"fresh":true,
                    "cover":{"player":{"id_bcr":"${FakeSport.id(7)}","name":"${FakeSport.name(7)}"}}}}"""
            } else null
        }
        open()
        tap("INVITÉ")
        wait("Mentions du mois".uppercase())
        back()
        wait("UN MOIS SERRÉ")
        shoot("accueil-nouvelle-edition-fr")
        tap("Plus")
        tap("Accueil")
        wait("UN MOIS SERRÉ")
        rule.onNodeWithText("Journal BCR").assertDoesNotExist()
    }

    @Test fun rankingsChangeSourceListAndFilters() {
        guest()
        tap("Classements")
        waitName(FakeSport.name(4))
        waitName("Choisir la catégorie d'âge : Âge")
        shoot("classement-general-fr")
        rule.onNodeWithText("Comprendre ma cote").performClick()
        wait("OK")
        shoot("classement-note-fr")
        tap("OK")
        rule.onNodeWithContentDescription("Choisir la liste : Général hommes").performClick()
        wait("Double mixte")
        shoot("classement-listes-fr")
        tap("Double mixte")
        waitName(FakeSport.name(204))
        shoot("classement-paires-fr")
        rule.onNodeWithContentDescription("Choisir une province : Canada").performClick()
        tap("Québec")
        rule.waitUntil(8_000) { rule.onAllNodes(hasContentDescription("Choisir une province : Québec")).fetchSemanticsNodes().isNotEmpty() }
        waitName(FakeSport.name(204))
        reach("Afficher plus")
        rule.onNodeWithText("Afficher plus").performClick()
        rule.waitUntil(8_000) { server.names().count { it == "bcr_rankings_v1" } == 4 }
        rule.waitForIdle()
        reach("CLASSEMENTS")
        rule.onNodeWithText("CLASSEMENTS").performClick()
        tap("Badminton Canada")
        wait("Badminton Canada · Semaine 51-2026")
        shoot("classement-canada-fr")
    }

    @Test fun aLostRankingCanBeRetried() {
        server.before = { if (it.name == "bcr_rankings_v1") 500 to "" else null }
        guest()
        tap("Classements")
        wait("Réessayer")
        shoot("classement-panne-fr")
        server.before = { null }
        tap("Réessayer")
        waitName(FakeSport.name(4))
    }

    @Test fun aPlayerIsFoundThenKeptAsFavorite() {
        guest()
        tap("Chercher un joueur")
        wait("Tape au moins deux lettres, puis touche l’étoile à côté d’un joueur pour le retrouver ici.")
        type("Nom du joueur", "zzz")
        wait("Aucun joueur trouvé")
        rule.onNodeWithContentDescription("Effacer la recherche").performClick()
        type("Nom du joueur", "essai")
        waitName(FakeSport.name(2))
        shoot("joueurs-fr")
        rule.onNodeWithContentDescription("Ajouter aux favoris, ${FakeSport.name(2)}").performClick()
        waitName("Retirer des favoris, ${FakeSport.name(2)}")
        rule.onNodeWithContentDescription("Ma fiche").performClick()
        wait("MES FAVORIS")
        shoot("ma-fiche-fr")
        rule.onNodeWithContentDescription("Retirer des favoris, ${FakeSport.name(2)}").performClick()
        rule.waitUntil(8_000) { rule.onAllNodesWithText("MES FAVORIS").fetchSemanticsNodes().isEmpty() }
        tap("Tournois")
        wait("Tournois à venir")
        shoot("tournois-fr")
        tap("Plus")
        shoot("plus-fr")
        type("Nom du joueur", "essai")
        waitName(FakeSport.name(2))
        shoot("plus-recherche-fr")
    }

    @Test fun theLanguageChangesEverythingIncludingAnnouncements() {
        guest("en")
        shoot("accueil-en")
        tap("Rankings")
        waitName(FakeSport.name(4))
        shoot("classement-en")
        tap("More")
        shoot("plus-en")
        tap("SETTINGS")
        tap("Français")
        wait("Réglages")
        tap("Accueil")
        wait("OUVERTURE DE LA SAISON")
        assertEquals(2, server.count("bcr_home_announcements_v1"))
    }

    /** Texte à 200 % : tout reste lisible et atteignable par défilement. */
    @Test fun largeTextKeepsListsUsable() {
        guest(scale = 2f)
        shoot("accueil-fr-200")
        tap("Classements")
        waitName(FakeSport.name(4))
        shoot("classement-fr-200")
        reach("Afficher plus")
        shoot("classement-suite-fr-200")
        rule.onNodeWithContentDescription("Ma fiche").performClick()
        shoot("ma-fiche-fr-200")
        tap("Trouver un joueur")
        type("Nom du joueur", "essai")
        waitName(FakeSport.name(2))
        shoot("joueurs-fr-200")
        assertTrue(server.count("bcr_find_profiles_v1") >= 1)
    }
}
