package ca.bcr.app.language

import android.content.res.Configuration
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import ca.bcr.app.R
import ca.bcr.app.account.Notice
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrChoice
import ca.bcr.app.design.BcrGlobe
import ca.bcr.app.design.BcrTitle
import ca.bcr.app.welcome.NoticeCard

/** Le système peut fournir la langue affichée sans que la personne ait fait un choix. */
@Composable
internal fun LanguageScreen(selected: String?, notice: Notice? = null, onSelect: (String) -> Unit) {
    // En portrait, les 62 dp de la référence incluent la barre d’état.
    val insets = if (LocalConfiguration.current.orientation == Configuration.ORIENTATION_PORTRAIT) {
        WindowInsets.safeDrawing.union(WindowInsets(top = 62.dp))
    } else {
        WindowInsets.safeDrawing
    }
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .windowInsetsPadding(insets),
        contentAlignment = Alignment.TopCenter,
    ) {
        Column(
            modifier = Modifier
                .widthIn(max = 720.dp)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            BcrTitle(
                text = stringResource(R.string.language_brand),
                modifier = Modifier.padding(top = 8.dp),
                heading = false,
            )
            BcrGlobe(modifier = Modifier.padding(top = 24.dp))
            BcrTitle(text = stringResource(R.string.language_title))
            notice?.let { NoticeCard(it) }
            Column(
                modifier = Modifier.fillMaxWidth().selectableGroup(),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                BcrChoice(
                    label = stringResource(R.string.language_french),
                    languageTag = "fr",
                    selected = selected == "fr",
                    onClick = { onSelect("fr") },
                )
                BcrChoice(
                    label = stringResource(R.string.language_english),
                    languageTag = "en",
                    selected = selected == "en",
                    onClick = { onSelect("en") },
                )
            }
            BcrCaption(text = stringResource(R.string.language_hint))
        }
    }
}
