package ca.bcr.app

import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.LocalActivityResultRegistryOwner
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.ActivityResultRegistryOwner
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.ComposeTimeoutException
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.unit.Density
import androidx.test.espresso.Espresso
import androidx.test.platform.app.InstrumentationRegistry
import ca.bcr.app.analyst.AnalystFailure
import ca.bcr.app.analyst.Footage
import ca.bcr.app.analyst.Trouble
import ca.bcr.app.design.BcrTheme
import ca.bcr.app.reels.ClipLink
import ca.bcr.app.reels.ClipStore
import ca.bcr.app.settings.SettingsViewModel
import ca.bcr.app.share.LocalSend
import ca.bcr.app.welcome.WelcomeViewModel
import java.io.File
import java.util.Collections
import java.util.Locale
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import org.junit.Rule

/** Écrans réels et logique réelle, reliés au faux serveur. Aucun appel réseau. */
abstract class FlowTest internal constructor(internal val market: FakeMarket? = null) {
    @get:Rule val rule = createAndroidComposeRule<ComponentActivity>()
    internal val server = FakeBcr()
    internal val phone = FakePhone()
    /** Partages remis au téléphone. */
    internal val sent: MutableList<Intent> = Collections.synchronizedList(mutableListOf())
    internal val rig = Rig(server, CoroutineScope(SupervisorJob() + Dispatchers.Default), clips = { clips(it) }, device = phone, widgets = phone, market = market, footage = { video(it) }) {
        InstrumentationRegistry.getInstrumentation().targetContext.assets.open("analyst/sample.json").use { it.readBytes().decodeToString() }
    }

    /** Seuls les tests vidéo ont un lecteur. */
    internal open fun clips(link: ClipLink): ClipStore? = null

    /** Seul le test de l’Analyste a une vidéo. */
    internal open fun video(uri: String): Footage = throw AnalystFailure(Trouble.Unreadable)

    /** Remplace le sélecteur d’Android. */
    protected open val picker: ActivityResultRegistryOwner? = null

    internal lateinit var welcome: WelcomeViewModel
    private var tag by mutableStateOf("fr")

    protected fun open(language: String = "fr", scale: Float = 1f) {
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
                LocalSend provides { _, intent -> sent += intent },
                LocalActivityResultRegistryOwner provides (picker ?: rule.activity),
                LocalActivity provides rule.activity,
                LocalDensity provides Density(density.density, density.fontScale * scale),
            ) {
                BcrTheme { BcrRoot(rig.services, welcome, settings, tag) { tag = it } }
            }
        }
        wait(if (language == "fr") "Choisis ta langue" else "Choose your language")
        rule.onNodeWithText(if (language == "fr") "Français" else "English").performClick()
        wait(if (language == "fr") "BIENVENUE" else "WELCOME")
    }

    protected fun wait(text: String) = until(hasText(text))

    protected fun waitName(name: String) = until(hasContentDescription(name, substring = true))

    /** Un échec laisse une capture de l’écran réellement affiché. */
    private fun until(shown: SemanticsMatcher) = try {
        rule.waitUntil(8_000) { rule.onAllNodes(shown).fetchSemanticsNodes().isNotEmpty() }
    } catch (failure: ComposeTimeoutException) {
        shoot("echec")
        throw failure
    }

    protected fun reach(text: String) =
        rule.onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasText(text))

    protected fun back() = rule.onNodeWithContentDescription(if (tag == "fr") "Retour" else "Back").performClick()

    protected fun tap(text: String) {
        val node = rule.onNodeWithText(text)
        try { node.performScrollTo() } catch (_: AssertionError) { /* Bouton fixe, hors du défilement. */ }
        node.performClick()
    }

    protected fun type(label: String, value: String) =
        rule.onNode(hasSetTextAction() and hasContentDescription(label, substring = true)).performScrollTo()
            .performTextInput(value)

    /** Capture sans donnée réelle, relue à la main puis comparée à l’iPhone. */
    protected fun shoot(name: String) {
        Espresso.closeSoftKeyboard()
        rule.waitForIdle()
        Thread.sleep(400)
        val image = InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot()
        val folder = File(rule.activity.filesDir, "captures").apply { mkdirs() }
        File(folder, "$name.png").outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    /** L’app s’ouvre sur l’Accueil. Les Réglages se trouvent sous l’onglet Plus. */
    protected fun settings() {
        val french = tag == "fr"
        wait(if (french) "Accueil" else "Home")
        tap(if (french) "Plus" else "More")
        tap(if (french) "RÉGLAGES" else "SETTINGS")
        wait(if (french) "Compte".uppercase() else "Account".uppercase())
    }
}
