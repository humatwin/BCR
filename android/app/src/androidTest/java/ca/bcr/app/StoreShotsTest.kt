package ca.bcr.app

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * Captures de la fiche Google Play, avec des joueurs fictifs. Seulement sur demande, sur un écran de
 * 1080 × 1920 : `-e boutique oui`. Voir `docs/play/GUIDE.md`.
 */
class StoreShotsTest : FlowTest() {
    @Test fun french() = shots("fr", "INVITÉ", "Classements", "Tournois", "Accueil", "Progression", "CARRIÈRE EN SIMPLE", "Toutes les éditions", "Un mois serré")
    @Test fun english() = shots("en", "GUEST", "Rankings", "Tournaments", "Home", "Progress", "SINGLES CAREER", "All editions", "A tight month")

    private fun shots(
        language: String, guest: String, rankings: String, tournaments: String, home: String,
        progress: String, career: String, editions: String, edition: String,
    ) {
        assumeTrue(InstrumentationRegistry.getArguments().getString("boutique") == "oui")
        open(language)
        tap(guest)
        wait(editions)
        shoot("boutique-$language-1-accueil")
        tap(rankings)
        waitName(FakeSport.name(1))
        shoot("boutique-$language-2-classements")
        row(FakeSport.name(6))
        wait(progress)
        tap(progress)
        rule.waitForIdle()
        // La barre d’onglets en haut, la courbe dessous.
        rule.onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToIndex(4)
        Thread.sleep(1_500)
        shoot("boutique-$language-3-progression")
        tap("H2H")
        row(FakeSport.name(2))
        wait(career)
        shoot("boutique-$language-4-face-a-face")
        tap(tournaments)
        wait("Championnat universitaire fictif")
        shoot("boutique-$language-5-tournois")
        tap(home)
        tap(editions)
        wait(edition)
        rule.onAllNodes(hasText(edition)).onFirst().performClick()
        wait(edition.uppercase())
        shoot("boutique-$language-6-journal")
    }

    /** Cet écran est plus court : la rangée peut être plus bas, puis sous les onglets. */
    private fun row(name: String) {
        val node = hasContentDescription(name, substring = true)
        rule.waitUntil(8_000) {
            runCatching { rule.onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(node) }.isSuccess
        }
        rule.onAllNodes(node).onFirst().performSemanticsAction(SemanticsActions.OnClick)
    }
}
