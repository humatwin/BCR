package ca.bcr.app.design

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextAlign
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
 * taille du système : celles de l’app sont remises en place. Sans [inset], le contenu occupe tout
 * l’écran et place lui-même ses commandes hors des barres du système.
 */
@Composable
internal fun BcrOverlay(onClose: () -> Unit, inset: Boolean = true, content: @Composable () -> Unit) {
    val context = LocalContext.current
    val configuration = LocalConfiguration.current
    val density = LocalDensity.current
    Dialog(onClose, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        CompositionLocalProvider(
            LocalContext provides context, LocalConfiguration provides configuration, LocalDensity provides density,
        ) {
            Box(Modifier.fillMaxSize().background(Color.Black).then(if (inset) Modifier.safeDrawingPadding() else Modifier)) { content() }
        }
    }
}

/** Rangée qui défile jusqu’aux bords de l’écran, dans une page aux marges [BcrSpace.Lg]. */
internal fun Modifier.toEdges(): Modifier = layout { measurable, constraints ->
    val margin = BcrSpace.Lg.roundToPx()
    val placed = measurable.measure(constraints.copy(minWidth = 0, maxWidth = constraints.maxWidth + 2 * margin))
    layout(constraints.maxWidth, placed.height) { placed.place(-margin, 0) }
}

/** Choix entre deux ou trois listes. */
@Composable
internal fun <T> BcrSegmented(options: List<Pair<T, String>>, selected: T, modifier: Modifier = Modifier, onSelect: (T) -> Unit) {
    Row(
        modifier.fillMaxWidth().background(BcrColors.Pill, CircleShape).selectableGroup().padding(4.dp),
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        for ((value, label) in options) {
            val active = value == selected
            Box(
                Modifier.weight(1f).clip(CircleShape).background(if (active) BcrColors.Maple else Color.Transparent)
                    .selectable(active, role = Role.Tab) { onSelect(value) }.heightIn(min = BcrSpace.Target)
                    .padding(horizontal = BcrSpace.Sm),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    label, color = if (active) Color.White else BcrColors.Soft, textAlign = TextAlign.Center,
                    style = MaterialTheme.typography.labelLarge,
                )
            }
        }
    }
}
