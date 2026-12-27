package ca.bcr.app

import android.content.pm.PackageManager
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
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

    @Test fun onlyJustifiedPermissionsAreRequested() {
        assertEquals("ca.bcr.app.staging", rule.activity.packageName)
        val asked = rule.activity.packageManager
            .getPackageInfo(rule.activity.packageName, PackageManager.GET_PERMISSIONS).requestedPermissions.orEmpty()
        // L’état du réseau sert à respecter l’économie de données. Media3 ajoute WAKE_LOCK, AndroidX la dernière.
        assertEquals(
            setOf("INTERNET", "ACCESS_NETWORK_STATE", "WAKE_LOCK").map { "android.permission.$it" }.toSet() +
                "${rule.activity.packageName}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
            asked.toSet(),
        )
    }

    @Test fun choosingALanguageOpensTheModesAndTheGlobeComesBack() {
        for ((label, modes, globe, title) in listOf(
            listOf("Français", "BIENVENUE", "Langue de l'app", "Choisis ta langue"),
            listOf("English", "WELCOME", "App language", "Choose your language"),
            listOf("Français", "BIENVENUE", "Langue de l'app", "Choisis ta langue"),
        )) {
            awaitText(label)
            rule.onNodeWithText(label).performScrollTo().performClick()
            awaitText(modes)
            rule.activityRule.scenario.recreate()
            awaitText(modes)
            rule.onNodeWithContentDescription(globe).performClick()
            awaitText(title, label)
            rule.onNodeWithText(label).assertIsSelected()
            rule.onNodeWithText(if (label == "English") "Français" else "English").assertIsNotSelected()
        }
    }
}
