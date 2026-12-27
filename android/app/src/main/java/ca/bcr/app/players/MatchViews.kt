package ca.bcr.app.players

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import ca.bcr.app.R
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrEmpty
import ca.bcr.app.design.BcrFailure
import ca.bcr.app.design.BcrFigures
import ca.bcr.app.design.BcrLine
import ca.bcr.app.design.BcrMore
import ca.bcr.app.design.BcrSkeleton
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.Format
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.disciplineName
import ca.bcr.app.design.largeText
import ca.bcr.app.design.scoreText
import ca.bcr.app.events.LocalOpenEvent
import ca.bcr.app.events.eventId
import ca.bcr.app.welcome.text
import kotlin.math.abs

/** Matchs réunis par tournoi, du plus récent au plus ancien. L’en-tête ouvre le tournoi. */
internal fun LazyListScope.matches(state: PlayerState, model: PlayerViewModel) {
    val failure = state.historyFailure
    val visible = state.visible
    when {
        visible.isEmpty() && failure != null -> item("failure") { BcrFailure(failure.text(), onRetry = model::moreMatches) }
        visible.isEmpty() && state.history.complete -> item("none") {
            BcrEmpty(
                R.drawable.bcr_clock, stringResource(R.string.timeline_empty_title),
                stringResource(R.string.timeline_empty_message),
            )
        }
        visible.isEmpty() -> item("loading") { BcrSkeleton(6) }
        else -> {
            visible.forEach { tournament ->
                item { TournamentHead(tournament, state.titles[tournament.id], tournament.effects(state.history)) }
                items(tournament.matches) { match ->
                    MatchRow(match)
                    BcrLine()
                }
            }
            if (state.more) item("more") { BcrMore(state.reading, failure != null, model::moreMatches) }
        }
    }
}

@Composable
private fun TournamentHead(tournament: Tournament, title: String?, effects: List<WeekEffect>) {
    val open = LocalOpenEvent.current
    val id = eventId(tournament.id)
    Column(Modifier.fillMaxWidth().padding(top = BcrSpace.Md, bottom = BcrSpace.Xs)) {
        Row(
            Modifier.fillMaxWidth().then(if (id == null) Modifier else Modifier.clickable(role = Role.Button) { open(id, null) })
                .heightIn(min = BcrSpace.Target).semantics(mergeDescendants = true) { heading() },
            horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    title ?: stringResource(R.string.timeline_tournament),
                    style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Bold),
                )
                BcrCaption(Format.range(tournament.first, tournament.last, currentLocale()))
            }
            BcrCaption(stringResource(R.string.timeline_record, tournament.wins, tournament.losses))
            if (id != null) Icon(painterResource(R.drawable.bcr_chevron), null, Modifier.size(18.dp), BcrColors.Soft)
        }
        effects.forEach { Effect(it) }
    }
}

/** « Simple · 1 742 → 1 768 ▲ 26 », pour la semaine entière. */
@Composable
private fun Effect(effect: WeekEffect) {
    val locale = currentLocale()
    val pool = stringResource(effect.pool.title)
    val before = Format.whole(effect.before, locale)
    val after = Format.whole(effect.after, locale)
    val spoken = stringResource(R.string.week_effect_a11y, pool, before, after)
    Row(
        Modifier.padding(bottom = BcrSpace.Xs).clearAndSetSemantics { contentDescription = spoken },
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Xs), verticalAlignment = Alignment.CenterVertically,
    ) {
        BcrCaption("$pool · $before → $after")
        if (effect.change != 0) {
            val color = if (effect.change > 0) BcrColors.Gain else BcrColors.Accent
            Icon(painterResource(if (effect.change > 0) R.drawable.bcr_up else R.drawable.bcr_down), null, Modifier.size(9.dp), color)
            Text("${abs(effect.change)}", color = color, style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Bold))
        }
    }
}

@Composable
private fun MatchRow(match: Played) {
    val large = largeText()
    val (mark, spoken) = when (match.won) {
        true -> stringResource(R.string.timeline_win) to stringResource(R.string.timeline_win_a11y)
        false -> stringResource(R.string.timeline_loss) to stringResource(R.string.timeline_loss_a11y)
        null -> "–" to stringResource(R.string.timeline_unknown_a11y)
    }
    val score = scoreText(match.own)
    val style = if (match.own.size > 2) MaterialTheme.typography.labelLarge.copy(fontFeatureSettings = "tnum") else BcrFigures
    Row(
        Modifier.fillMaxWidth().padding(vertical = BcrSpace.Md).semantics(mergeDescendants = true) {},
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier.size(36.dp).background(if (match.won == true) BcrColors.Action else BcrColors.Pill, CircleShape)
                .clearAndSetSemantics { contentDescription = spoken },
            contentAlignment = Alignment.Center,
        ) { Text(mark, style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Black)) }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                disciplineName(match.kind, match.gender, null, match.discipline),
                style = MaterialTheme.typography.titleMedium,
            )
            BcrCaption(listOfNotNull(match.age?.ifEmpty { null }, Format.day(match.day, currentLocale())).joinToString(" · "))
            if (large) Text(score, color = Color.White, style = style)
        }
        if (!large) Text(score, color = Color.White, style = style, maxLines = 1, softWrap = false)
    }
}
