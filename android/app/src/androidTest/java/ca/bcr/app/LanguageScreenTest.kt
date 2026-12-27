package ca.bcr.app

import android.content.pm.PackageManager
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class LanguageScreenTest {
    @get:Rule val rule = createAndroidComposeRule<MainActivity>()

    private fun awaitText(label: String, selected: String? = null) {
        rule.waitUntil(12_000) {
            rule.onAllNodes(hasTestTag("opening")).fetchSemanticsNodes().isEmpty() &&
                rule.onAllNodes(hasText(label)).fetchSemanticsNodes().isNotEmpty() &&
                (selected == null || rule.onAllNodes(hasText(selected) and isSelected())
                    .fetchSemanticsNodes().isNotEmpty())
        }
    }

    @Test fun stagingIsOffline() {
        assertEquals("ca.bcr.app.staging", rule.activity.packageName)
        assertEquals(
            PackageManager.PERMISSION_DENIED,
            rule.activity.checkSelfPermission(android.Manifest.permission.INTERNET),
        )
    }

    @Test fun switchingLanguagesUpdatesTheActiveScreenAndSurvivesRecreation() {
        awaitText("Français")
        for ((label, title) in listOf(
            "Français" to "Choisis ta langue",
            "English" to "Choose your language",
            "Français" to "Choisis ta langue",
        )) {
            rule.onNodeWithText(label).performScrollTo().performClick()
            awaitText(title, label)
            rule.onNodeWithText(label).assertIsSelected()
            rule.onNodeWithText(if (label == "English") "Français" else "English").assertIsNotSelected()
            rule.activityRule.scenario.recreate()
            awaitText(title, label)
            rule.onNodeWithText(label).performScrollTo().assertIsDisplayed().assertIsSelected()
        }
    }
}
