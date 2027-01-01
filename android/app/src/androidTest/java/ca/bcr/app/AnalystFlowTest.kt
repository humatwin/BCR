package ca.bcr.app

import android.net.Uri
import androidx.activity.result.ActivityResultRegistry
import androidx.activity.result.ActivityResultRegistryOwner
import androidx.activity.result.contract.ActivityResultContract
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.dp
import androidx.core.app.ActivityOptionsCompat
import androidx.test.espresso.Espresso
import ca.bcr.app.analyst.Analysis
import ca.bcr.app.analyst.AnalystReport
import ca.bcr.app.analyst.AnalystSetup
import ca.bcr.app.analyst.CourtMap
import ca.bcr.app.analyst.FloorPoint
import ca.bcr.app.analyst.Footage
import ca.bcr.app.analyst.ShuttleDot
import ca.bcr.app.analyst.Still
import ca.bcr.app.data.BcrJson
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

/** Analyste IA, de l’onglet Plus au rapport. La vidéo d’ouverture de l’app remplace celle d’un match. */
class AnalystFlowTest : FlowTest() {
    private val film = "asset:///bcr_splash.mp4"
    /** Lignes du terrain repérées par l’app. */
    private var lines: List<FloorPoint>? = CourtMap.Initial

    override val picker = object : ActivityResultRegistryOwner {
        override val activityResultRegistry = object : ActivityResultRegistry() {
            override fun <I, O> onLaunch(requestCode: Int, contract: ActivityResultContract<I, O>, input: I, options: ActivityOptionsCompat?) {
                dispatchResult(requestCode, Uri.parse(film))
            }
        }
    }

    override fun video(uri: String) = object : Footage {
        override val uri = uri
        override val duration = 60.0
        override val aspect = 16.0 / 9
        override suspend fun still(time: Double) = Still(null, time)
        override suspend fun corners(still: Still) = lines
        override suspend fun analyze(setup: AnalystSetup, progress: (Double) -> Unit): Analysis {
            val sample = BcrJson.decodeFromString(AnalystReport.serializer(), rig.services.example())
            return Analysis(sample.copy(id = "00000000-0000-4000-9000-000000000001"), listOf(ShuttleDot(0.0, FloorPoint(0.5, 0.5), 0.9)))
        }
    }

    private fun analyst() {
        wait("Accueil")
        tap("Plus")
        tap("ANALYSTE IA")
        waitName("Retour")
    }

    private fun signIn() {
        server.user("jo@exemple.ca", "motdepasse", true, "athlete").athlete = FakeSport.id(7)
        open()
        tap("JOUEUR")
        tap("J'ai déjà un compte")
        type("Courriel", "jo@exemple.ca")
        type("Mot de passe", "motdepasse")
        Espresso.closeSoftKeyboard()
        tap("Me connecter")
    }

    @Test fun aGuestSeesTheSampleWithoutAnyCall() {
        open()
        tap("INVITÉ")
        analyst()
        wait("TA PREMIÈRE ANALYSE GRATUITE")
        shoot("analyste-invite")
        tap("Voir un exemple")
        wait("VUE D’ENSEMBLE")
        shoot("analyste-exemple")
        tap("Autre côté")
        // L’onglet porte le même nom.
        rule.onNode(hasText("Plus") and SemanticsMatcher.keyIsDefined(SemanticsActions.Expand)).performScrollTo().performClick()
        rule.onNodeWithText("Occupation du terrain").performScrollTo()
        shoot("analyste-exemple-terrain")
        assertEquals(0, server.count("bcr_analyst_wallet_v1"))
    }

    @Test fun aVideoBecomesAReportThatReplaysIt() {
        server.wallet.free = true
        signIn()
        analyst()
        wait("1 analyse gratuite disponible")
        tap("Choisir une vidéo")
        wait("Vérifie le terrain")
        shoot("analyste-terrain")
        tap("Analyser ma vidéo")
        wait("VUE D’ENSEMBLE")
        waitName("Lire la vidéo")
        shoot("analyste-rapport")
        // Le tracé couvre toute l’image : sans taille, il restait caché au centre.
        rule.waitUntil(8_000) { rule.onAllNodes(hasTestTag("trace")).fetchSemanticsNodes().isNotEmpty() }
        rule.onNode(hasTestTag("trace")).assertHeightIsAtLeast(100.dp)
        rule.onNodeWithContentDescription("Lire la vidéo").performClick()
        waitName("Mettre en pause")
        assertFalse("Une analyse gratuite utilisée.", server.wallet.free)
        back()
        // Le rapport reste dans l’historique, sans nouveau débit.
        wait("Sur cet appareil")
        runBlocking { rig.services.analyst.erase(server.users.single().id) }
    }

    @Test fun anUnseenCourtMustBeChecked() {
        lines = null
        server.wallet.free = true
        signIn()
        analyst()
        wait("1 analyse gratuite disponible")
        tap("Choisir une vidéo")
        wait("Vérifie le terrain")
        rule.onNodeWithText("Analyser ma vidéo").performScrollTo().assertIsNotEnabled()
        tap("Annuler")
        wait("1 analyse gratuite disponible")
    }
}
