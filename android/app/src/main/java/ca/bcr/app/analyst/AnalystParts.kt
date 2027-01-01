package ca.bcr.app.analyst

import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.collapse
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.expand
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import ca.bcr.app.R
import ca.bcr.app.design.BcrCard
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrFigures
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.largeText
import java.text.NumberFormat
import java.util.Locale

/** « 02:35 », ou « 1:02:35 » dès une heure. */
internal fun clock(seconds: Double): String {
    val t = seconds.toInt().coerceAtLeast(0)
    return if (t >= 3_600) "%d:%02d:%02d".format(Locale.ROOT, t / 3_600, t / 60 % 60, t % 60) else "%02d:%02d".format(Locale.ROOT, t / 60, t % 60)
}

internal fun decimal(value: Double, locale: Locale): String = "%.1f".format(locale, value)
internal fun percent(value: Double, locale: Locale): String = NumberFormat.getPercentInstance(locale).format(value)

@get:StringRes
internal val Shot.label: Int
    get() = when (this) {
        Shot.Unknown -> R.string.analyst_shot_unknown
        Shot.Serve -> R.string.analyst_shot_serve
        Shot.Smash -> R.string.analyst_shot_smash
        Shot.Clear -> R.string.analyst_shot_clear
        Shot.Drop -> R.string.analyst_shot_drop
        Shot.Drive -> R.string.analyst_shot_drive
        Shot.Net -> R.string.analyst_shot_net
        Shot.Lift -> R.string.analyst_shot_lift
        Shot.Block -> R.string.analyst_shot_block
    }

@Composable
internal fun AnalystCard(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) =
    BcrCard(modifier.fillMaxWidth().border(1.dp, BcrColors.Hairline, MaterialTheme.shapes.medium)) {
        Column(Modifier.padding(BcrSpace.Lg), verticalArrangement = Arrangement.spacedBy(BcrSpace.Md), content = content)
    }

@Composable
internal fun AnalystHeading(text: String, @DrawableRes icon: Int? = null, color: Color = Color.White) = Row(
    horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically,
) {
    if (icon != null) Icon(painterResource(icon), null, Modifier.size(20.dp), color)
    Text(text, Modifier.semantics { heading() }, color = color, style = MaterialTheme.typography.headlineSmall)
}

/** Libellé et valeur sur une ligne, l’un sous l’autre en très grand texte. */
@Composable
internal fun AnalystRow(label: String, value: String) {
    val spoken = Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}
    if (largeText()) Column(spoken) {
        Text(label, style = MaterialTheme.typography.bodyLarge)
        Text(value, style = BcrFigures)
    } else Row(spoken, horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
        Text(value, style = BcrFigures)
    }
}

/** Partie repliée à l’ouverture. */
@Composable
internal fun AnalystFold(title: String, detail: String? = null, content: @Composable ColumnScope.() -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    Column {
        Row(
            Modifier.fillMaxWidth().clickable(role = Role.Button) { open = !open }.heightIn(min = BcrSpace.Target)
                .semantics { if (open) collapse { open = false; true } else expand { open = true; true } },
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md),
        ) {
            Column(Modifier.weight(1f)) {
                Text(title, style = MaterialTheme.typography.titleMedium)
                if (detail != null) Text(detail, color = BcrColors.Soft, style = MaterialTheme.typography.bodySmall)
            }
            Icon(painterResource(R.drawable.bcr_chevron_down), null, Modifier.size(20.dp).rotate(if (open) 180f else 0f), BcrColors.Soft)
        }
        AnimatedVisibility(open) {
            Column(Modifier.padding(top = BcrSpace.Sm), verticalArrangement = Arrangement.spacedBy(BcrSpace.Md), content = content)
        }
    }
}

@Composable
internal fun AnalystSlider(
    value: Double,
    end: Double,
    label: String,
    modifier: Modifier = Modifier,
    onDone: () -> Unit = {},
    onValue: (Double) -> Unit,
) = Slider(
    value.toFloat(), { onValue(it.toDouble()) },
    modifier.semantics {
        contentDescription = label
        stateDescription = clock(value) + " / " + clock(end)
    },
    valueRange = 0f..end.toFloat().coerceAtLeast(0.1f), onValueChangeFinished = onDone,
    colors = SliderDefaults.colors(thumbColor = BcrColors.Action, activeTrackColor = BcrColors.Action, inactiveTrackColor = BcrColors.Pill),
)

@Composable
internal fun IconLine(@DrawableRes icon: Int, text: String, color: Color = BcrColors.Soft, size: Dp = 18.dp) =
    Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
        Icon(painterResource(icon), null, Modifier.size(size), color)
        Text(text, color = color, style = MaterialTheme.typography.bodySmall)
    }

/** L’écran reste allumé pendant un calcul ou une lecture. */
@Composable
internal fun KeepAwake(active: Boolean) {
    val view = LocalView.current
    DisposableEffect(view, active) {
        view.keepScreenOn = active
        onDispose { view.keepScreenOn = false }
    }
}
