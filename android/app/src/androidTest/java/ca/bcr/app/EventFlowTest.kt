package ca.bcr.app

import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.espresso.Espresso
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Calendrier, tournoi, match, « J’y participe » et diffusion. Tout est fictif. */
class EventFlowTest : FlowTest() {
    @After fun silence() { FakeEvents.live = null }

    private fun guest(language: String = "fr", scale: Float = 1f) {
        open(language, scale)
        tap(if (language == "fr") "INVITÉ" else "GUEST")
        wait(if (language == "fr") "OUVERTURE DE LA SAISON" else "SEASON OPENER")
    }

    private fun first(text: String) = rule.onAllNodes(hasText(text, substring = true)).onFirst().performClick()

    @Test fun aTournamentLeadsToItsMatchesAndPlayers() {
        guest()
        tap("Tournois")
        wait("Circuit fictif de janvier")
        wait("LES 14 PROCHAINS JOURS")
        rule.onNodeWithText("Omnium fictif lointain").assertDoesNotExist()
        rule.onNodeWithText("Principaux").assertIsSelected()
        shoot("tournois-fr")
        tap("Championnat universitaire fictif")
        wait("Voir les tableaux")
        wait("Validé")
        shoot("tournoi-fr")
        rule.onNodeWithText("J’y participe").assertDoesNotExist()
        rule.onNodeWithContentDescription("Tableau : Tous les tableaux").performClick()
        wait("SM U19 A")
        shoot("tournoi-tableaux-fr")
        rule.onAllNodes(hasText("SM U19 A")).onFirst().performClick()
        wait("En correction")
        rule.onNodeWithText("Pas encore de résultat").assertDoesNotExist()
        first("En correction")
        wait("Résultat en cours de correction à la source.")
        wait("GAGNANT")
        shoot("match-fr")
        rule.onAllNodes(hasContentDescription(FakeSport.name(2))).onFirst().performClick()
        wait("Fiche joueur")
        back()
        wait("GAGNANT")
        back()
        wait("En correction")
        assertTrue("Lecture publique.", server.calls.toList().all { it.bearer == null })
    }

    @Test fun anEndedTournamentShowsItsWinnersAndIsKept() {
        guest()
        tap("Tournois")
        wait("Circuit fictif de janvier")
        rule.onNodeWithContentDescription("Tournois favoris").performClick()
        wait("Aucun tournoi favori")
        shoot("tournois-favoris-vides-fr")
        rule.onNodeWithContentDescription("Tournois favoris").performClick()
        type("Chercher un tournoi", "classique")
        wait("Classique fictive")
        Espresso.closeSoftKeyboard()
        tap("Classique fictive")
        wait("GAGNANTS PAR CATÉGORIE")
        rule.onNodeWithText("DM U13 A").assertDoesNotExist()
        shoot("palmares-fr")
        assertEquals("une seule lecture pour tout le palmarès", 1, server.names().count { it.startsWith("bcr_event") })
        rule.onNodeWithContentDescription("Ajouter aux favoris, Classique fictive").performClick()
        waitName("Retirer des favoris, Classique fictive")
        back()
        rule.onNodeWithContentDescription("Tournois favoris").performClick()
        wait("TOURNOIS FAVORIS")
        wait("Classique fictive")
        shoot("tournois-favoris-fr")
        rule.onNodeWithContentDescription("Effacer la recherche").performClick()
        type("Chercher un tournoi", "zzz")
        wait("Aucun tournoi trouvé")
    }

    @Test fun aPlannedTournamentIsRecalledOnHome() {
        server.user("jo@exemple.ca", "motdepasse", true, "athlete").athlete = FakeSport.id(20)
        open()
        tap("JOUEUR")
        tap("J'ai déjà un compte")
        type("Courriel", "jo@exemple.ca")
        type("Mot de passe", "motdepasse")
        Espresso.closeSoftKeyboard()
        tap("Me connecter")
        wait("OUVERTURE DE LA SAISON")
        for (event in listOf("Circuit fictif de janvier", "Championnat universitaire fictif")) {
            tap("Tournois")
            wait(event)
            tap(event)
            wait("J’y participe")
            if (event.startsWith("Circuit")) {
                wait("Aucun match publié dans BCR")
                shoot("tournoi-a-venir-fr")
            }
            tap("J’y participe")
            wait("Dans Mes tournois")
            shoot("tournoi-participe-fr")
            back()
            wait("LES 14 PROCHAINS JOURS")
        }
        tap("Accueil")
        wait("MES TOURNOIS")
        wait("DANS 9 JOURS")
        shoot("accueil-mes-tournois-fr")
        first("EN COURS, JOUR 2")
        wait("Dans Mes tournois")
        tap("Dans Mes tournois")
        wait("J’y participe")
        back()
        wait("DANS 9 JOURS")
        rule.waitUntil(8_000) { rule.onAllNodes(hasText("EN COURS, JOUR 2", substring = true)).fetchSemanticsNodes().isEmpty() }
    }

    @Test fun matchesOpenFromProfilesDuelsAndTheJournal() {
        guest()
        tap("Toutes les éditions")
        wait("Un mois serré")
        tap("Un mois serré")
        wait("MENTIONS DU MOIS")
        reach("Tournoi fictif · SM A")
        tap("Tournoi fictif · SM A")
        wait("GAGNANT")
        back()
        wait("Tournoi fictif · SM A")
        tap("Classements")
        waitName(FakeSport.name(6))
        rule.onAllNodes(hasContentDescription(FakeSport.name(6), substring = true)).onFirst().performClick()
        wait("Matchs")
        tap("Matchs")
        wait("Omnium fictif 0")
        tap("H2H")
        waitName(FakeSport.name(3))
        rule.onAllNodes(hasContentDescription(FakeSport.name(2), substring = true)).onFirst().performClick()
        wait("CARRIÈRE EN SIMPLE")
        reach("OMNIUM FICTIF")
        first("OMNIUM FICTIF")
        wait("GAGNANT")
        back()
        wait("CARRIÈRE EN SIMPLE")
        back()
        tap("Matchs")
        wait("Omnium fictif 0")
        reach("Omnium fictif 2")
        tap("Omnium fictif 2")
        wait("CHAMPIONNAT UNIVERSITAIRE FICTIF")
    }

    @Test fun anAnnouncementOpensItsTournamentAndTheLiveCanBeWatched() {
        FakeEvents.live = FakeEvents.OnAir
        server.before = {
            if (it.name == "bcr_home_announcements_v1") {
                200 to """{"locale":"fr","items":[{"id":"a1","title":"Ouverture de la saison","body":"Le premier tournoi.","locale":"fr",
                    "link":{"kind":"event","target":"${FakeEvents.event(3)}"}}]}"""
            } else null
        }
        guest()
        waitName("En direct : Finale fictive du dimanche")
        shoot("accueil-live-fr")
        first("OUVERTURE DE LA SAISON")
        wait("OMNIUM FICTIF 3")
        wait("Validé")
        back()
        waitName("En direct : Finale fictive du dimanche")
        rule.onNodeWithContentDescription("En direct : Finale fictive du dimanche").performClick()
        waitName("Joueur A, manches 1, points 14")
        shoot("live-fr")
        FakeEvents.live = null
        rule.mainClock.advanceTimeBy(16_000)
        wait("Le live est terminé.")
        shoot("live-termine-fr")
        rule.onNodeWithContentDescription("Quitter le direct").performClick()
        wait("OUVERTURE DE LA SAISON")
        rule.onNodeWithContentDescription("En direct : Finale fictive du dimanche").assertDoesNotExist()
    }

    @Test fun aLostCalendarCanBeRetried() {
        server.before = { if (it.name == "bcr_find_events_v3") 500 to "" else null }
        guest()
        tap("Tournois")
        wait("Réessayer")
        server.before = { null }
        tap("Réessayer")
        wait("Circuit fictif de janvier")
    }

    /** Texte à 200 % et anglais : chaque écran reste lisible et atteignable. */
    @Test fun largeTextAndEnglishStayReadable() {
        guest("en", 2f)
        tap("Tournaments")
        wait("Circuit fictif de janvier")
        shoot("tournois-en-200")
        reach("Omnium fictif 3")
        tap("Omnium fictif 3")
        wait("Validated")
        shoot("tournoi-en-200")
        reach("Being corrected")
        shoot("tournoi-matchs-en-200")
        first("Being corrected")
        wait("WINNER")
        shoot("match-en-200")
        back()
        back()
        reach("Classique fictive")
        tap("Classique fictive")
        wait("WINNERS BY CATEGORY")
        shoot("palmares-en-200")
    }
}
