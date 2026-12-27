package ca.bcr.app

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.width
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import ca.bcr.app.design.BcrPlayerName
import ca.bcr.app.design.BcrTheme
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class PlayerNameTest {
    @get:Rule val rule = createAndroidComposeRule<ComponentActivity>()

    private fun height(name: String) = rule.onNodeWithContentDescription(name).fetchSemanticsNode().size.height

    @Test fun aLongFamilyNameShrinksInsteadOfBreaking() {
        rule.setContent {
            BcrTheme {
                Column(Modifier.width(120.dp)) {
                    BcrPlayerName("Noa Démo", null)
                    BcrPlayerName("Noa Tremblay-Essai", null)
                }
            }
        }
        // Une seule ligne, donc jamais plus haut qu’un nom court.
        assertTrue(height("Noa Tremblay-Essai") <= height("Noa Démo"))
    }
}
