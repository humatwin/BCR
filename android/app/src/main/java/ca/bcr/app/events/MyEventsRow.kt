package ca.bcr.app.events

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import ca.bcr.app.R
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrEyebrow
import ca.bcr.app.design.BcrSection
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.english
import ca.bcr.app.design.largeText
import ca.bcr.app.design.toEdges

/** « Mes tournois » de l’accueil, dans l’ordre des dates servi par le serveur. */
@Composable
internal fun MyEventsRow(items: List<HomeEvent>) {
    Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
        BcrSection(stringResource(R.string.home_myevents))
        // La plus haute carte donne la hauteur : aucun texte agrandi n’est coupé.
        Row(
            Modifier.toEdges().horizontalScroll(rememberScrollState()).padding(horizontal = BcrSpace.Lg).height(IntrinsicSize.Max),
            horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md),
        ) { items.forEach { Card(it) } }
    }
}

@Composable
private fun Card(item: HomeEvent) {
    val open = LocalOpenEvent.current
    val locale = currentLocale()
    val shape = RoundedCornerShape(22.dp)
    val event = item.summary
    Column(
        Modifier.width(if (largeText()) 300.dp else 230.dp).fillMaxHeight().heightIn(min = 128.dp).clip(shape)
            .background(if (item.now) BcrColors.Hero else SolidColor(BcrColors.Raised)).border(1.dp, BcrColors.Hairline, shape)
            .clickable(role = Role.Button) { open(item.id, event) }.padding(BcrSpace.Lg),
        verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
    ) {
        val color = if (item.now) Color.White else BcrColors.Soft
        Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Xs), verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(if (item.playing) R.drawable.bcr_athlete else R.drawable.bcr_calendar), null, Modifier.size(16.dp), color)
            item.label?.text(locale.english)?.takeIf { it.isNotEmpty() }?.let { BcrEyebrow(it, color = color) }
        }
        Text(item.title, maxLines = 3, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleMedium)
        Spacer(Modifier.weight(1f))
        BcrCaption(listOf(event.range(locale), item.city.orEmpty()).filter { it.isNotEmpty() }.joinToString(" · "))
    }
}
