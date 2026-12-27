package ca.bcr.app

import android.content.res.Configuration
import android.graphics.Bitmap
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.unit.Density
import androidx.test.espresso.Espresso
import androidx.test.platform.app.InstrumentationRegistry
import ca.bcr.app.account.Entry
import ca.bcr.app.design.BcrTheme
import ca.bcr.app.settings.SettingsViewModel
import ca.bcr.app.welcome.WelcomeViewModel
import java.io.File
import java.util.Locale
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test

/** Écrans réels et logique réelle, reliés au faux serveur. Aucun appel réseau. */
class AccountFlowTest {
    @get:Rule val rule = createAndroidComposeRule<ComponentActivity>()
    private val server = FakeBcr()
    private val rig = Rig(server, CoroutineScope(SupervisorJob() + Dispatchers.Default))
    private lateinit var welcome: WelcomeViewModel
    private var tag by mutableStateOf("fr")

    private fun open(language: String = "fr", scale: Float = 1f) {
        tag = language
        rule.runOnUiThread {
            rule.activity.enableEdgeToEdge(
                SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
                SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
            )
            @Suppress("DEPRECATION")
            rule.activity.window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
            welcome = WelcomeViewModel(rig.store)
            welcome.foreground(language)
        }
        val settings = SettingsViewModel(rig.store)
        rule.setContent {
            val base = LocalContext.current
            val original = LocalConfiguration.current
            val config = remember(tag, original) {
                Configuration(original).apply { setLocale(Locale.forLanguageTag(tag)) }
            }
            val density = LocalDensity.current
            CompositionLocalProvider(
                LocalContext provides remember(config) { base.createConfigurationContext(config) },
                LocalConfiguration provides config,
                LocalDensity provides Density(density.density, density.fontScale * scale),
            ) {
                BcrTheme { BcrRoot(rig.store, welcome, settings, tag) { tag = it } }
            }
        }
        wait(if (language == "fr") "Choisis ta langue" else "Choose your language")
        rule.onNodeWithText(if (language == "fr") "Français" else "English").performClick()
        wait(if (language == "fr") "BIENVENUE" else "WELCOME")
    }

    private fun wait(text: String) = rule.waitUntil(8_000) {
        rule.onAllNodes(hasText(text)).fetchSemanticsNodes().isNotEmpty()
    }

    private fun tap(text: String) {
        val node = rule.onNodeWithText(text)
        try { node.performScrollTo() } catch (_: AssertionError) { /* Bouton fixe, hors du défilement. */ }
        node.performClick()
    }

    private fun type(label: String, value: String) =
        rule.onNode(hasSetTextAction() and hasContentDescription(label, substring = true)).performScrollTo()
            .performTextInput(value)

    /** Capture sans donnée réelle, relue à la main puis comparée à l’iPhone. */
    private fun shoot(name: String) {
        Espresso.closeSoftKeyboard()
        rule.waitForIdle()
        Thread.sleep(400)
        val image = InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot()
        val folder = File(rule.activity.filesDir, "etape3").apply { mkdirs() }
        File(folder, "$name.png").outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    @Test fun guestSeesSettingsAndCanComeBack() {
        open()
        shoot("modes-fr")
        tap("INVITÉ")
        wait("RÉGLAGES")
        shoot("reglages-invite-fr")
        rule.onNodeWithText("Supprimer mon compte").assertDoesNotExist()
        tap("Créer un compte ou me connecter")
        wait("Choisis ta langue")
        assertEquals(emptyList<String>(), server.names())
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
        wait("RÉGLAGES")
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
        wait("SETTINGS")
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
        wait("RÉGLAGES")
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
        wait("RÉGLAGES")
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
