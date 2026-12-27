package ca.bcr.app.design

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import ca.bcr.app.R

/** « Simple masculin · U19 ». Une épreuve inconnue garde le texte de la source. */
@Composable
internal fun disciplineName(kind: String?, gender: String?, age: String?, raw: String?): String {
    val name = when (kind) {
        "singles" -> stringResource(
            when (gender) {
                "men" -> R.string.discipline_ms
                "women" -> R.string.discipline_ws
                else -> R.string.discipline_singles
            },
        )
        "doubles" -> stringResource(
            when (gender) {
                "men" -> R.string.discipline_md
                "women" -> R.string.discipline_wd
                else -> R.string.discipline_doubles
            },
        )
        "mixed" -> stringResource(R.string.discipline_xd)
        else -> raw ?: stringResource(R.string.discipline_unknown)
    }
    return listOfNotNull(name, age?.ifEmpty { null }).joinToString(" · ")
}

/** Manches `[joueur, adversaires]`, avec les points du joueur en rouge quand il gagne la manche. */
internal fun scoreText(games: List<List<Int>>): AnnotatedString = buildAnnotatedString {
    games.filter { it.size == 2 }.forEachIndexed { index, (own, other) ->
        if (index > 0) append(" · ")
        if (own > other) withStyle(SpanStyle(color = BcrColors.Accent)) { append("$own") } else append("$own")
        append("-$other")
    }
}

/** Barre d’avancement décorative : la phrase qui la suit dit la même chose. */
@Composable
internal fun BcrGauge(value: Float, color: Color, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(6.dp).background(BcrColors.Pill, CircleShape)) {
        Box(Modifier.fillMaxWidth(value.coerceIn(0f, 1f)).fillMaxHeight().background(color, CircleShape))
    }
}

/**
 * Écran par-dessus tout, fermé par le geste de retour. Une fenêtre repart de la langue et de la
 * taille du système : celles de l’app sont remises en place.
 */
@Composable
internal fun BcrOverlay(onClose: () -> Unit, content: @Composable () -> Unit) {
    val context = LocalContext.current
    val configuration = LocalConfiguration.current
    val density = LocalDensity.current
    Dialog(onClose, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        CompositionLocalProvider(
            LocalContext provides context, LocalConfiguration provides configuration, LocalDensity provides density,
        ) {
            Box(Modifier.fillMaxSize().background(Color.Black).safeDrawingPadding()) { content() }
        }
    }
}
