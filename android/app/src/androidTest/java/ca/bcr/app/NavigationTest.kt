package ca.bcr.app

import android.content.res.Configuration
import android.graphics.Bitmap
import android.view.KeyEvent
import androidx.activity.enableEdgeToEdge
import androidx.test.platform.app.InstrumentationRegistry
import androidx.activity.ComponentActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.click
import androidx.navigation3.runtime.NavKey
import androidx.test.ext.junit.runners.AndroidJUnit4
import ca.bcr.app.design.BcrBar
import ca.bcr.app.design.BcrTheme
import ca.bcr.app.navigation.SpaceNavigation
import java.io.File
import java.util.Locale
import kotlinx.serialization.Serializable
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@Serializable
private data class Probe(val depth: Int) : NavKey

/** Les seules destinations de cette éprouvette sont des profondeurs de pile. */
@RunWith(AndroidJUnit4::class)
class NavigationTest {
    @get:Rule val rule = createAndroidComposeRule<ComponentActivity>()

    @Composable
    private fun Host(language: String = "fr", controls: Boolean = true) {
        val base = LocalContext.current
        val original = LocalConfiguration.current
        val config = remember(language, original) {
            Configuration(original).apply { setLocale(Locale.forLanguageTag(language)) }
        }
        val context = remember(config) { base.createConfigurationContext(config) }
        CompositionLocalProvider(LocalContext provides context, LocalConfiguration provides config) {
            BcrTheme {
                Box(Modifier.fillMaxSize().background(Color.Black)) {
                    SpaceNavigation(
                        routeSerializer = Probe.serializer(),
                        bar = { selected, select ->
                            Box(Modifier.testTag("bar")) { BcrBar(selected, select) }
                        },
                    ) { space, route, push, back ->
                        if (controls) {
                            val depth = route?.depth ?: 0
                            Column(Modifier.testTag("${space.name}-$depth")) {
                                Button({ push(Probe(depth + 1)) }, Modifier.testTag("push")) { Text("+") }
                                if (back != null) {
                                    Button(back, Modifier.testTag("back")) { Text("←") }
                                }
                                var text by remember { mutableStateOf("") }
                                BasicTextField(text, { text = it }, Modifier.fillMaxWidth().testTag("ime"))
                            }
                        }
                    }
                }
            }
        }
    }

    private fun click(tag: String) = rule.onNodeWithTag(tag).performClick()
    private fun show(tag: String) = rule.onNodeWithTag(tag).assertIsDisplayed()

    @Test fun fiveStacksSurviveSavedStateAndOnlyTheCentreResets() {
        val tester = StateRestorationTester(rule)
        tester.setContent { Host() }
        click("push")
        rule.onNodeWithText("Classements").performClick()
        click("push")
        click("push")
        rule.onNodeWithContentDescription("Ma fiche").performClick()
        click("push")
        tester.emulateSavedInstanceStateRestore()
        show("Me-1")
        rule.onNodeWithText("Tournois").performClick()
        click("push")
        rule.onNodeWithText("Plus").performClick()
        click("push")
        tester.emulateSavedInstanceStateRestore()
        show("More-1")
        click("back")
        show("More-0")
        rule.onNodeWithText("Tournois").performClick()
        show("Tournaments-1")
        rule.onNodeWithContentDescription("Ma fiche").performClick()
        show("Me-0")
        rule.onNodeWithText("Classements").performClick()
        show("Rankings-2")
        InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
        show("Rankings-1")
        click("back")
        show("Rankings-0")
        InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
        show("Home-1")
    }

    @Test fun keyboardHidesTheBarAndClosingItRestoresTheBar() {
        rule.runOnUiThread {
            rule.activity.enableEdgeToEdge()
        }
        rule.setContent { Host() }
        show("bar")
        rule.onNodeWithTag("ime").performTouchInput { click() }
        rule.waitUntil(8_000) { rule.onAllNodes(hasTestTag("bar")).fetchSemanticsNodes().isEmpty() }
        val image = rule.onRoot().captureToImage().asAndroidBitmap()
        File(rule.activity.filesDir, "ime.png").outputStream().use {
            check(image.compress(Bitmap.CompressFormat.PNG, 100, it))
        }
        rule.runOnUiThread {
            val view = rule.activity.window.decorView
            androidx.core.view.WindowCompat.getInsetsController(rule.activity.window, view)
                .hide(androidx.core.view.WindowInsetsCompat.Type.ime())
        }
        rule.waitUntil(5_000) { rule.onAllNodes(hasTestTag("bar")).fetchSemanticsNodes().isNotEmpty() }
        show("Home-0")
    }

    @Test fun frenchBar() = checkBar("fr", "Accueil", "Classements", "Ma fiche", "Tournois", "Plus")
    @Test fun englishBar() = checkBar("en", "Home", "Rankings", "My profile", "Tournaments", "More")

    private fun checkBar(language: String, home: String, rankings: String, me: String, tours: String, more: String) {
        rule.setContent { Host(language, controls = false) }
        rule.onNodeWithText(home).assertIsDisplayed().assertIsSelected()
        rule.onNodeWithText(rankings).assertIsDisplayed()
        rule.onNodeWithContentDescription(me).assertIsDisplayed()
        rule.onNodeWithText(tours).assertIsDisplayed()
        rule.onNodeWithText(more).assertIsDisplayed().performClick().assertIsSelected()
        rule.mainClock.advanceTimeBy(600)
        rule.waitForIdle()
        val bar = rule.onRoot().captureToImage().asAndroidBitmap()
        File(rule.activity.filesDir, "bar-$language.png").outputStream().use {
            check(bar.compress(Bitmap.CompressFormat.PNG, 100, it))
        }
    }
}
