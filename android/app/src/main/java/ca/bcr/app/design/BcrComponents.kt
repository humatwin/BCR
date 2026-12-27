package ca.bcr.app.design

import android.view.HapticFeedbackConstants
import androidx.annotation.DrawableRes
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading as markHeading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.intl.LocaleList
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import ca.bcr.app.R

@Composable
fun BcrTitle(text: String, modifier: Modifier = Modifier, heading: Boolean = true) {
    Text(
        text = text,
        style = MaterialTheme.typography.displayLarge,
        modifier = if (heading) modifier.semantics { markHeading() } else modifier,
    )
}

@Composable
fun BcrCaption(text: String, modifier: Modifier = Modifier) {
    Text(text, modifier, color = BcrColors.Soft, style = MaterialTheme.typography.bodySmall)
}

@Composable
fun BcrGlobe(modifier: Modifier = Modifier, tint: Color = BcrColors.Action) {
    Icon(painterResource(R.drawable.bcr_globe), null, modifier.size(40.dp), tint)
}

@Composable
fun BcrCard(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Surface(
        modifier = modifier,
        shape = MaterialTheme.shapes.medium,
        color = BcrColors.Raised,
        contentColor = Color.White,
        content = content,
    )
}

enum class BcrButtonKind { Primary, Important, Secondary }

/** [working] garde le libellé pour le lecteur d’écran et bloque un second toucher. */
@Composable
fun BcrButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    kind: BcrButtonKind = BcrButtonKind.Primary,
    enabled: Boolean = true,
    working: Boolean = false,
    @DrawableRes icon: Int? = null,
) {
    val container = when (kind) {
        BcrButtonKind.Primary -> BcrColors.Maple
        BcrButtonKind.Important -> BcrColors.Action
        BcrButtonKind.Secondary -> Color.Transparent
    }
    val content = if (kind == BcrButtonKind.Secondary) BcrColors.Accent else Color.White
    val active = enabled && !working
    Button(
        onClick = onClick,
        enabled = active,
        modifier = modifier.fillMaxWidth().heightIn(min = BcrSpace.Target).alpha(if (active) 1f else 0.7f),
        shape = MaterialTheme.shapes.small,
        border = if (kind == BcrButtonKind.Secondary) BorderStroke(1.dp, BcrColors.Accent) else null,
        contentPadding = PaddingValues(horizontal = BcrSpace.Md, vertical = BcrSpace.Sm),
        colors = ButtonDefaults.buttonColors(container, content, container, content),
    ) {
        if (working) {
            CircularProgressIndicator(
                Modifier.size(20.dp).semantics { contentDescription = label },
                color = content, strokeWidth = 2.dp,
            )
        } else {
            if (icon != null) Icon(painterResource(icon), null, Modifier.padding(end = BcrSpace.Sm).size(18.dp))
            Text(label, style = MaterialTheme.typography.labelLarge, textAlign = TextAlign.Center)
        }
    }
}

/** La coche confirme le choix local. Le lecteur d’écran reçoit l’état et la langue du libellé. */
@Composable
fun BcrChoice(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    languageTag: String? = null,
) {
    val view = LocalView.current
    BcrCard(modifier) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
            modifier = Modifier.fillMaxWidth()
                .selectable(selected, role = Role.RadioButton) {
                    if (!selected) view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                    onClick()
                }
                .heightIn(min = BcrSpace.Target)
                .padding(BcrSpace.Lg),
        ) {
            val name = buildAnnotatedString {
                if (languageTag == null) append(label)
                else withStyle(SpanStyle(localeList = LocaleList(languageTag))) { append(label) }
            }
            Text(name, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            Icon(
                painterResource(if (selected) R.drawable.bcr_check else R.drawable.bcr_chevron),
                contentDescription = null,
                tint = if (selected) BcrColors.Accent else BcrColors.Soft,
            )
        }
    }
}

/** Motif décoratif aux proportions de BCRCourt, à placer dans une carte qui découpe ses bords. */
@Composable
fun BcrCourt(modifier: Modifier = Modifier, width: Dp = 170.dp) {
    Spacer(modifier.size(width, width * 2.2f).drawWithCache {
        val w = size.width
        val h = size.height
        val path = Path().apply {
            addRect(androidx.compose.ui.geometry.Rect(0f, 0f, w, h))
            for (x in listOf(0.075f, 0.925f)) {
                moveTo(x * w, 0f)
                lineTo(x * w, h)
            }
            for (y in listOf(0.057f, 0.352f, 0.5f, 0.648f, 0.943f)) {
                moveTo(0f, y * h)
                lineTo(w, y * h)
            }
            moveTo(w / 2, 0f)
            lineTo(w / 2, 0.352f * h)
            moveTo(w / 2, 0.648f * h)
            lineTo(w / 2, h)
        }
        val stroke = Stroke(width = 1.2.dp.toPx())
        onDrawBehind {
            rotate(-28f) { drawPath(path, Color.White.copy(alpha = 0.09f), style = stroke) }
        }
    })
}
