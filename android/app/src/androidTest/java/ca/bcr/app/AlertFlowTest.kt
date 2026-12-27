package ca.bcr.app

import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.core.content.IntentCompat
import androidx.test.espresso.Espresso
import ca.bcr.app.alerts.Target
import ca.bcr.app.alerts.Topic
import ca.bcr.app.rankings.Board
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Partage d’une fiche, réglages des alertes et écrans qu’elles ouvrent. */
class AlertFlowTest : FlowTest() {
    private fun guest(language: String = "fr", scale: Float = 1f) {
        open(language, scale)
        tap(if (language == "fr") "INVITÉ" else "GUEST")
        wait(if (language == "fr") "OUVERTURE DE LA SAISON" else "SEASON OPENER")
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
        wait("OUVERTURE DE LA SAISON")
    }

    private fun player(n: Int, language: String = "fr") {
        tap(if (language == "fr") "Classements" else "Rankings")
        waitName(FakeSport.name(1))
        rule.onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasContentDescription(FakeSport.name(n), substring = true))
        rule.onAllNodes(hasContentDescription(FakeSport.name(n), substring = true)).onFirst().performClick()
        waitName(if (language == "fr") "Partager la fiche" else "Share profile")
    }

    /** Relit l’image comme l’app choisie le ferait, puis la garde pour une relecture à l’œil. */
    private fun share(label: String, name: String) {
        val before = sent.size
        rule.onNodeWithContentDescription(label).performClick()
        rule.waitUntil(15_000) { sent.size > before }
        val send = IntentCompat.getParcelableExtra(sent.last(), Intent.EXTRA_INTENT, Intent::class.java)!!
        assertEquals("image/png", send.type)
        assertTrue(send.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION != 0)
        assertEquals(0, send.flags and Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        val uri = IntentCompat.getParcelableExtra(send, Intent.EXTRA_STREAM, Uri::class.java)!!
        assertEquals("ca.bcr.app.staging.share", uri.authority)
        val bytes = rule.activity.contentResolver.openInputStream(uri)!!.use { it.readBytes() }
        val image = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        assertEquals(1080 to 1920, image.width to image.height)
        File(rule.activity.filesDir, "captures").apply { mkdirs() }.resolve("$name.png").writeBytes(bytes)
    }

    @Test fun aProfileIsSharedAsAnImage() {
        guest()
        player(7)
        assertEquals("rien n’est lu avant le toucher", 0, server.count("bcr_profile_card_v1"))
        shoot("fiche-partager-fr")
        share("Partager la fiche", "partage-elite-fr")
        // La seconde image ne remplace pas celle qu’une autre app lit peut-être encore.
        share("Partager la fiche", "partage-elite-fr")
        val uris = sent.map { IntentCompat.getParcelableExtra(IntentCompat.getParcelableExtra(it, Intent.EXTRA_INTENT, Intent::class.java)!!, Intent.EXTRA_STREAM, Uri::class.java) }
        assertEquals(2, uris.toSet().size)
        assertTrue("lecture publique", server.calls.toList().all { it.bearer == null })
        server.before = { if (it.name == "bcr_profile_card_v1") 500 to "" else null }
        rule.onNodeWithContentDescription("Partager la fiche").performClick()
        wait("OK")
        shoot("partage-panne-fr")
        rule.onNodeWithText("OK").performClick()
        assertEquals(2, sent.size)
    }

    @Test fun aProfileIsSharedInEnglishAtLargeText() {
        guest("en", 2f)
        player(1, "en")
        share("Share profile", "partage-en")
    }

    @Test fun anEmptyProfileCanBeShared() {
        guest()
        player(3)
        share("Partager la fiche", "partage-sans-cote-fr")
    }

    private fun alerts() {
        settings()
        rule.onNodeWithText("Notifications").performScrollTo().performClick()
        wait("ACTUALITÉS BCR")
    }

    private fun switch(label: String) = rule.onNode(isToggleable() and hasText(label))

    @Test fun aGuestChoosesAlertsOneByOne() {
        guest()
        alerts()
        for (label in listOf("Changement de nº 1 au Canada", "Nouvelles vidéos courtes", "Annonces et journal")) switch(label).assertIsOff()
        switch("Quand je gagne des places").assertIsNotEnabled()
        shoot("alertes-invite-fr")
        switch("Changement de nº 1 au Canada").performClick()
        rule.waitUntil(5_000) { rig.services.alerts.state.value.run { Topic.Leader in alerts.enabled } }
        switch("Changement de nº 1 au Canada").assertIsOn()
        rule.onNodeWithContentDescription("Discipline", substring = true).performClick()
        wait("Simple féminin")
        rule.onNodeWithText("Simple féminin").performClick()
        rule.waitUntil(5_000) { rig.services.alerts.state.value.run { board == Board.WS } }
        shoot("alertes-invite-active-fr")
        assertTrue(phone.scheduled)
        switch("Changement de nº 1 au Canada").performClick()
        rule.waitUntil(5_000) { rig.services.alerts.state.value.run { alerts.enabled.isEmpty() } }
    }

    @Test fun aBlockedPhoneShowsWhereToAllowAlerts() {
        phone.permitted = false
        guest()
        alerts()
        rule.onNodeWithText("Ouvrir les réglages d’Android").assertExists()
        shoot("alertes-bloquees-fr")
    }

    @Test fun anAlertOpensItsScreen() {
        signIn()
        val alerts = rig.services.alerts
        alerts.open(Target.Rankings(Board.WS))
        waitName("Simple féminin")
        rule.waitUntil(5_000) { alerts.target.value == null }
        alerts.open(Target.Edition("2026-12-01"))
        wait("UN MOIS SERRÉ")
        shoot("alerte-journal-fr")
        back()
        wait("OUVERTURE DE LA SAISON")
        alerts.open(Target.Me)
        waitName("Partager la fiche")
        // La fiche du titulaire permet l’alerte de progression.
        alerts()
        switch("Quand je gagne des places").assertIsEnabled().performClick()
        rule.waitUntil(5_000) { alerts.state.value.run { Topic.Progress in this.alerts.enabled } }
        shoot("alertes-joueur-fr")
        assertNull(alerts.target.value)
    }

    @Test fun alertsStayReadableAtTwiceTheText() {
        guest("fr", 2f)
        alerts()
        switch("Annonces et journal").performScrollTo()
        shoot("alertes-texte-200-fr")
    }
}
