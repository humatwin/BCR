package ca.bcr.app.journal

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import ca.bcr.app.R
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrEyebrow
import ca.bcr.app.design.BcrHero
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.english
import ca.bcr.app.welcome.title

/** Carte du Journal sous le carrousel. Rien tant qu’aucune édition n’est annoncée ni parue. */
@Composable
internal fun JournalCard(home: JournalHome, onEdition: (String) -> Unit, onArchive: () -> Unit) {
    val english = currentLocale().english
    when (val card = home.card) {
        is JournalHome.Card.Fresh -> BcrHero(Modifier.clickable(role = Role.Button) { onEdition(card.latest.month) }) {
            Column(
                Modifier.heightIn(min = 180.dp).fillMaxWidth().padding(BcrSpace.Xl),
                verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    BcrEyebrow(
                        stringResource(R.string.journal_new),
                        Modifier.background(Color.White.copy(alpha = 0.18f), CircleShape)
                            .padding(horizontal = BcrSpace.Md, vertical = 6.dp),
                        Color.White,
                    )
                    Spacer(Modifier.weight(1f))
                    Icon(painterResource(R.drawable.bcr_news), null, Modifier.size(26.dp))
                }
                Spacer(Modifier.heightIn(min = BcrSpace.Xl))
                Text(card.latest.title.text(english).uppercase(), style = MaterialTheme.typography.displayMedium)
                card.latest.cover?.player?.let {
                    Text(
                        stringResource(R.string.journal_cover_player, it.name), color = Color.White.copy(alpha = 0.85f),
                        style = MaterialTheme.typography.bodyLarge,
                    )
                }
                Forward(stringResource(R.string.journal_read))
            }
        }
        is JournalHome.Card.Countdown -> Column {
            Line(card.next.countdown.text(english)) {
                Box(Modifier.size(54.dp).background(BcrColors.Maple, CircleShape), contentAlignment = Alignment.Center) {
                    val days = card.next.days ?: 0
                    if (days > 0) {
                        Text("$days", Modifier.clearAndSetSemantics {}, style = MaterialTheme.typography.displayMedium)
                    } else {
                        Icon(painterResource(R.drawable.bcr_news), null, Modifier.size(24.dp))
                    }
                }
            }
            if (card.archive) ArchiveLink(Modifier, onArchive)
        }
        is JournalHome.Card.Older -> Line(card.latest.title.text(english), { onEdition(card.latest.month) }) {
            Box(Modifier.size(44.dp).background(BcrColors.Pill, CircleShape), contentAlignment = Alignment.Center) {
                Icon(painterResource(R.drawable.bcr_news), null, Modifier.size(22.dp))
            }
        }
        null -> Unit
    }
}

@Composable
private fun Line(title: String, onClick: (() -> Unit)? = null, icon: @Composable () -> Unit) {
    val shape = RoundedCornerShape(22.dp)
    Row(
        Modifier.fillMaxWidth().clip(shape).background(BcrColors.Raised).border(1.dp, BcrColors.Hairline, shape)
            .then(if (onClick == null) Modifier else Modifier.clickable(role = Role.Button, onClick = onClick))
            .padding(BcrSpace.Lg).semantics(mergeDescendants = true) {},
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Lg), verticalAlignment = Alignment.CenterVertically,
    ) {
        icon()
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
            BcrEyebrow(stringResource(R.string.journal_name))
            Text(title, style = MaterialTheme.typography.titleMedium)
        }
        if (onClick != null) Icon(painterResource(R.drawable.bcr_chevron), null, tint = BcrColors.Soft)
    }
}

/** Invitation à ouvrir, dans une carte déjà touchable. */
@Composable
internal fun Forward(label: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = MaterialTheme.typography.labelLarge)
        Icon(painterResource(R.drawable.bcr_chevron), null, Modifier.heightIn(max = 12.dp))
    }
}

@Composable
internal fun ArchiveLink(modifier: Modifier = Modifier, onArchive: () -> Unit) {
    Box(
        modifier.heightIn(min = BcrSpace.Target).clip(CircleShape).clickable(role = Role.Button, onClick = onArchive)
            .padding(horizontal = BcrSpace.Sm),
        contentAlignment = Alignment.Center,
    ) { Forward(stringResource(R.string.journal_archive)) }
}
