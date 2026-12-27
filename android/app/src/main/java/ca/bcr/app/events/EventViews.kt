package ca.bcr.app.events

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import ca.bcr.app.R
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.Format
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.largeText
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Ouvrent un tournoi ou une rencontre dans l’onglet où l’on se trouve. */
internal val LocalOpenEvent = staticCompositionLocalOf<(String, EventSummary?) -> Unit> { { _, _ -> } }
internal val LocalOpenMatch = staticCompositionLocalOf<(MatchRef) -> Unit> { {} }

/** Sans identifiant sûr, aucun lien n’est proposé. */
@Composable
internal fun Modifier.opensMatch(ref: MatchRef?): Modifier {
    val open = LocalOpenMatch.current
    return if (ref == null) this else clickable(role = Role.Button) { open(ref) }
}

/** « 7–13 déc. » ou « 30 nov. – 2 déc. ». */
internal fun EventSummary.range(locale: Locale): String =
    first?.let { Format.range(it.toString(), (last ?: it).toString(), locale) }.orEmpty()

/** Mois en rouge, jours en gros chiffres. Décoratif : les dates sont dites dans le texte voisin. */
@Composable
internal fun BcrDateBlock(event: EventSummary) {
    val locale = currentLocale()
    val first = event.first
    val last = event.last
    Column(
        Modifier.size(64.dp, 67.dp).clip(RoundedCornerShape(14.dp)).background(BcrColors.Pill).clearAndSetSemantics {},
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(Modifier.fillMaxWidth().height(21.dp).background(BcrColors.Maple).padding(horizontal = 2.dp), contentAlignment = Alignment.Center) {
            Shrunk(months(first, last, locale).uppercase(locale), 11f, 7f, FontWeight.ExtraBold)
        }
        Box(Modifier.fillMaxSize().padding(horizontal = BcrSpace.Xs), contentAlignment = Alignment.Center) {
            Shrunk(if (first == null || last == null) "—" else if (first == last) "${first.dayOfMonth}" else "${first.dayOfMonth}–${last.dayOfMonth}", 20f, 11f, FontWeight.Black)
        }
    }
}

/** Le bloc garde sa taille, donc ses chiffres aussi : en grand texte, le texte voisin redit les dates. */
@Composable
private fun Shrunk(text: String, size: Float, smallest: Float, weight: FontWeight) =
    CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, 1f)) {
        BasicText(
            text, maxLines = 1, softWrap = false,
            style = MaterialTheme.typography.bodyLarge.copy(color = Color.White, fontWeight = weight, fontFeatureSettings = "tnum"),
            autoSize = TextAutoSize.StepBased(smallest.sp, size.sp, 0.5.sp),
        )
    }

private fun months(first: LocalDate?, last: LocalDate?, locale: Locale): String {
    if (first == null) return ""
    val month = DateTimeFormatter.ofPattern("MMM", locale)
    return listOfNotNull(first, last).map { it.format(month) }.distinct().joinToString("–")
}

@Composable
internal fun Circuit(code: String) {
    val name = when (code) {
        "abc" -> R.string.circuit_abc
        "rseq_university" -> R.string.circuit_rseq
        "canada" -> R.string.circuit_canada
        // Un circuit ajouté plus tard ne s’affiche pas sous un code technique.
        else -> return
    }
    Text(
        stringResource(name).uppercase(), color = BcrColors.Accent,
        style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.ExtraBold, fontSize = 11.sp),
    )
}

@Composable
internal fun EventCard(event: EventSummary, today: LocalDate) {
    val open = LocalOpenEvent.current
    val shape = RoundedCornerShape(22.dp)
    Row(
        Modifier.fillMaxWidth().clip(shape).background(BcrColors.Raised).border(1.dp, BcrColors.Hairline, shape)
            .clickable(role = Role.Button) { open(event.id, event) }.padding(BcrSpace.Md),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Lg), verticalAlignment = Alignment.CenterVertically,
    ) {
        BcrDateBlock(event)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
            event.circuit?.let { Circuit(it) }
            Text(
                event.title, maxLines = if (largeText()) 4 else 2, overflow = TextOverflow.Ellipsis,
                style = MaterialTheme.typography.titleMedium,
            )
            Moment(event, today)
        }
        Icon(painterResource(R.drawable.bcr_chevron), null, Modifier.size(18.dp), BcrColors.Soft)
    }
}

/** Dates écrites en grand texte seulement : le bloc calendrier les montre déjà. Elles sont toujours lues. */
@Composable
private fun Moment(event: EventSummary, today: LocalDate) {
    val range = event.range(currentLocale())
    val timing = event.timing(today)
    val label = when (timing) {
        Timing.Ongoing -> stringResource(R.string.event_timing_ongoing)
        Timing.Upcoming -> stringResource(R.string.event_timing_upcoming)
        Timing.Finished -> stringResource(R.string.event_timing_finished)
        Timing.Unknown -> return
    }
    val shown = if (largeText()) "$label · $range" else label
    Row(
        Modifier.clearAndSetSemantics { contentDescription = "$label, $range" },
        horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        if (timing == Timing.Ongoing) {
            Spacer(Modifier.size(6.dp).background(BcrColors.Action, CircleShape))
            Text(shown, style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold))
        } else {
            BcrCaption(shown)
        }
    }
}
