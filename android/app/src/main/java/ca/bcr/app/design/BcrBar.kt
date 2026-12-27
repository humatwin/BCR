package ca.bcr.app.design

import android.view.HapticFeedbackConstants
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import ca.bcr.app.R
import ca.bcr.app.navigation.Space

private val shade = Brush.verticalGradient(
    0f to Color.Transparent, 0.45f to Color.Black.copy(alpha = 0.92f), 1f to Color.Black,
)
private val barShape = RoundedCornerShape(30.dp)

/** Les marges système et le retrait au clavier relèvent de l’hôte de navigation. */
@Composable
fun BcrBar(selected: Space, onSelect: (Space) -> Unit) {
    val view = LocalView.current
    val select: (Space) -> Unit = { space ->
        if (space != selected) view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        onSelect(space)
    }
    Box(Modifier.fillMaxWidth().background(shade), contentAlignment = Alignment.Center) {
        BoxWithConstraints(
            Modifier.widthIn(max = BcrSpace.MaxWidth).fillMaxWidth()
                .padding(horizontal = BcrSpace.Md)
                .padding(top = BcrSpace.Lg, bottom = BcrSpace.Xs)
                .shadow(18.dp, barShape, clip = false)
                .background(BcrColors.Chrome.copy(alpha = 0.96f), barShape)
                .border(1.dp, BcrColors.Hairline, barShape)
                .padding(horizontal = BcrSpace.Xs, vertical = 6.dp),
        ) {
            // À partir d’Android 14, un libellé de 12 sp et un grand titre ne grandissent
            // plus au même rythme. Mesurer la taille des onglets avant de répartir les rangées.
            val labelSize = MaterialTheme.typography.labelSmall.fontSize
            val labelScale = with(LocalDensity.current) { labelSize.toDp() / 12.dp }
            val paired = maxWidth < 280.dp * labelScale
            val wideLabel = if (maxWidth < 348.dp * labelScale) 1.28f else 1.06f
            Row(
                Modifier.fillMaxWidth().selectableGroup(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (paired) {
                    Column(Modifier.weight(1f)) {
                        Tab(Space.Home, selected, select)
                        Tab(Space.Rankings, selected, select)
                    }
                } else {
                    Tab(Space.Home, selected, select, Modifier.weight(1f))
                    Tab(Space.Rankings, selected, select, Modifier.weight(wideLabel))
                }
                ProfileTab(
                    active = selected == Space.Me,
                    onClick = { select(Space.Me) },
                    modifier = if (paired) Modifier else Modifier.weight(1.08f).offset(y = (-12).dp),
                )
                if (paired) {
                    Column(Modifier.weight(1f)) {
                        Tab(Space.Tournaments, selected, select)
                        Tab(Space.More, selected, select)
                    }
                } else {
                    Tab(Space.Tournaments, selected, select, Modifier.weight(wideLabel))
                    Tab(Space.More, selected, select, Modifier.weight(1f))
                }
            }
        }
    }
}

@Composable
private fun ProfileTab(active: Boolean, onClick: () -> Unit, modifier: Modifier) {
    val shape = MaterialTheme.shapes.medium
    Box(modifier, contentAlignment = Alignment.Center) {
        Box(
            Modifier.size(58.dp)
                .shadow(if (active) 12.dp else 8.dp, shape)
                .background(Color.White)
                .then(if (active) Modifier.border(2.5.dp, BcrColors.Action, shape) else Modifier)
                .selectable(active, role = Role.Tab, onClick = onClick),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                painterResource(R.drawable.bcr_mark),
                contentDescription = stringResource(R.string.bcr_tab_me),
                modifier = Modifier.size(32.dp),
                tint = BcrColors.Action,
            )
        }
    }
}

@Composable
private fun Tab(
    space: Space,
    selected: Space,
    select: (Space) -> Unit,
    modifier: Modifier = Modifier,
) {
    val active = selected == space
    val (title, icon) = when (space) {
        Space.Home -> R.string.bcr_tab_home to
            if (active) R.drawable.bcr_home_fill else R.drawable.bcr_home
        Space.Rankings -> R.string.bcr_tab_rankings to
            if (active) R.drawable.bcr_cup_fill else R.drawable.bcr_cup
        Space.Tournaments -> R.string.bcr_tab_tournaments to R.drawable.bcr_calendar
        Space.More -> R.string.bcr_tab_more to
            if (active) R.drawable.bcr_grid_fill else R.drawable.bcr_grid
        Space.Me -> error("La feuille centrale a son propre composant.")
    }
    val neutral = Color.White.copy(alpha = 0.8f)
    Column(
        modifier.fillMaxWidth().heightIn(min = 54.dp).clip(MaterialTheme.shapes.medium)
            .selectable(active, role = Role.Tab) { select(space) },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(3.dp, Alignment.CenterVertically),
    ) {
        Icon(
            painterResource(icon), null, Modifier.size(24.dp),
            tint = if (active) BcrColors.Action else neutral,
        )
        // Le rouge d’action reste sur le point et l’icône. Le petit texte demande plus de contraste.
        Text(
            stringResource(title),
            style = MaterialTheme.typography.labelSmall,
            textAlign = TextAlign.Center,
            color = if (active) BcrColors.Accent else neutral,
        )
        Spacer(Modifier.size(4.dp).background(if (active) BcrColors.Action else Color.Transparent, CircleShape))
    }
}
