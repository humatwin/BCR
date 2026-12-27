package ca.bcr.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.navigation3.runtime.NavKey
import ca.bcr.app.design.BcrBar
import ca.bcr.app.design.BcrTheme
import ca.bcr.app.navigation.SpaceNavigation
import kotlinx.serialization.Serializable

@Serializable
private data class Level(val depth: Int) : NavKey

/** Uniquement pour le contrôle système. La profondeur ne représente aucune donnée BCR. */
class StackProbeActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            BcrTheme {
                SpaceNavigation(Level.serializer(), bar = { current, select -> BcrBar(current, select) }) {
                    space, route, push, back ->
                    val depth = route?.depth ?: 0
                    Column(
                        Modifier.fillMaxSize(),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center,
                    ) {
                        Text("TEST · ${space.name} · $depth")
                        Button(onClick = { push(Level(depth + 1)) }) { Text("+") }
                        if (back != null) Button(onClick = back) { Text("←") }
                    }
                }
            }
        }
    }
}
