package ca.bcr.app.events

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.design.BcrButton
import ca.bcr.app.design.BcrButtonKind
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrEmpty
import ca.bcr.app.design.BcrFailure
import ca.bcr.app.design.BcrFilter
import ca.bcr.app.design.BcrLine
import ca.bcr.app.design.BcrLoading
import ca.bcr.app.design.BcrPage
import ca.bcr.app.design.BcrSection
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.Format
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.disciplineName
import ca.bcr.app.design.elite
import ca.bcr.app.design.largeText
import ca.bcr.app.design.opens
import ca.bcr.app.design.spoken
import ca.bcr.app.design.toEdges
import ca.bcr.app.people.Star
import ca.bcr.app.players.montrealToday
import ca.bcr.app.welcome.message
import ca.bcr.app.welcome.text

/** Un tournoi : ses journées, puis son palmarès à partir du 15e jour après la fin. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun EventScreen(
    model: EventViewModel,
    favorites: List<EventSummary>,
    onStar: (EventSummary) -> Unit,
    /** Absent pour un invité. */
    plan: (@Composable () -> PlanViewModel)?,
    onWeb: (String) -> Unit,
    onBack: () -> Unit,
) {
    val state by model.state.collectAsStateWithLifecycle()
    var draw by rememberSaveable { mutableStateOf<String?>(null) }
    LifecycleStartEffect(model) {
        model.show()
        onStopOrDispose {}
    }
    val event = state.event
    BcrPage(
        stringResource(R.string.event_screen), onBack,
        action = { event?.let { Star(it.title, favorites.any { kept -> kept.id == it.id }) { onStar(it) } } },
    ) {
        // Depuis un lien, rien n’est placé avant le titre : la page s’ouvre ainsi toujours en haut.
        if (event == null) {
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(BcrSpace.Lg)) {
                state.failure?.let { BcrFailure(it.message().text(), onRetry = model::load) } ?: BcrLoading()
            }
            return@BcrPage
        }
        PullToRefreshBox(isRefreshing = false, onRefresh = model::load, modifier = Modifier.fillMaxSize()) {
            LazyColumn(
                Modifier.fillMaxSize(), contentPadding = PaddingValues(BcrSpace.Lg, BcrSpace.Lg, BcrSpace.Lg, BcrSpace.Section),
            ) {
                item("head") { Head(event) }
                val today = montrealToday()
                if (plan != null && event.timing(today).let { it == Timing.Upcoming || it == Timing.Ongoing }) {
                    item("plan") { Plan(plan()) }
                }
                item("source") { Source(event.id, event.over(today), onWeb) }
                val failure = state.failure
                val winners = state.winners
                when {
                    failure != null -> item("failure") { BcrFailure(failure.message().text(), onRetry = model::load) }
                    state.loading -> item("loading") { BcrLoading() }
                    winners != null -> winners(winners)
                    state.days.isEmpty() -> item("no-days") {
                        BcrEmpty(R.drawable.bcr_calendar, stringResource(R.string.event_nodays_title), stringResource(R.string.event_nodays_message))
                    }
                    else -> {
                        item("days") { Days(state.days, state.selected) { draw = null; model.select(it) } }
                        matches(state, draw, { draw = it }, model)
                    }
                }
            }
        }
    }
}

@Composable
private fun Head(event: EventSummary) {
    Row(
        Modifier.fillMaxWidth().padding(bottom = BcrSpace.Lg),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Lg), verticalAlignment = Alignment.CenterVertically,
    ) {
        BcrDateBlock(event)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
            Text(
                event.title.uppercase(), Modifier.semantics { heading(); contentDescription = event.title },
                style = MaterialTheme.typography.displayMedium,
            )
            Text(event.range(currentLocale()), color = BcrColors.Soft, style = MaterialTheme.typography.labelLarge)
        }
    }
}

@Composable
private fun Plan(model: PlanViewModel) {
    val state by model.state.collectAsStateWithLifecycle()
    val going = state.going ?: return
    val hint = stringResource(if (going) R.string.plan_going_hint else R.string.plan_join_hint)
    Column(Modifier.padding(bottom = BcrSpace.Lg), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
        BcrButton(
            stringResource(if (going) R.string.plan_going else R.string.plan_join), model::toggle,
            Modifier.semantics { onClick(hint, null) },
            kind = if (going) BcrButtonKind.Secondary else BcrButtonKind.Important, working = state.working,
            icon = if (going) R.drawable.bcr_check else R.drawable.bcr_plus,
        )
        if (going) BcrCaption(stringResource(R.string.plan_going_note))
        state.failure?.let {
            Text(
                it.message().text(), Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                color = BcrColors.Accent, style = MaterialTheme.typography.bodySmall,
            )
        }
    }
}

@Composable
private fun Source(id: String, winners: Boolean, onWeb: (String) -> Unit) {
    val page = if (winners) "winners" else "draws"
    Row(
        Modifier.padding(bottom = BcrSpace.Lg).fillMaxWidth().clip(MaterialTheme.shapes.small).background(BcrColors.Maple)
            .clickable(role = Role.Button) { onWeb("https://badmintoncanada.tournamentsoftware.com/sport/$page.aspx?id=$id") }
            .padding(BcrSpace.Md),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(if (winners) R.drawable.bcr_cup_fill else R.drawable.bcr_list), null, Modifier.size(22.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
            Text(
                stringResource(if (winners) R.string.event_source_winners else R.string.event_source_draws),
                style = MaterialTheme.typography.titleMedium,
            )
            Text(stringResource(R.string.event_source_name), style = MaterialTheme.typography.bodySmall)
        }
        Icon(painterResource(R.drawable.bcr_out), null, Modifier.size(18.dp))
    }
}

private fun LazyListScope.winners(winners: List<Winner>) {
    if (winners.isEmpty()) {
        item("no-winners") {
            BcrEmpty(R.drawable.bcr_cup, stringResource(R.string.event_winners_empty), stringResource(R.string.event_winners_hint))
        }
        return
    }
    item("winners") { BcrSection(stringResource(R.string.event_winners), Modifier.padding(bottom = BcrSpace.Md)) }
    items(winners) { winner ->
        Column(
            Modifier.padding(bottom = BcrSpace.Sm).fillMaxWidth().background(BcrColors.Raised, MaterialTheme.shapes.small).padding(BcrSpace.Md),
        ) {
            Row(
                Modifier.semantics(mergeDescendants = true) { heading() },
                horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(painterResource(R.drawable.bcr_cup_fill), null, Modifier.size(20.dp), BcrColors.Accent)
                Text(winner.draw, color = BcrColors.Accent, style = MaterialTheme.typography.titleMedium)
            }
            winner.players.forEach { player ->
                val name = spoken(player.name, player.id)
                Row(
                    Modifier.fillMaxWidth().opens(player.id).heightIn(min = BcrSpace.Target),
                    horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        player.name, Modifier.weight(1f).clearAndSetSemantics { contentDescription = name },
                        style = MaterialTheme.typography.labelLarge.elite(player.id),
                    )
                    Icon(painterResource(R.drawable.bcr_chevron), null, Modifier.size(18.dp), BcrColors.Soft)
                }
            }
        }
    }
    item("hint") { BcrCaption(stringResource(R.string.event_winners_hint), Modifier.padding(top = BcrSpace.Sm)) }
}

@Composable
private fun Days(days: List<EventStatus.Day>, selected: String?, onDay: (String) -> Unit) {
    val locale = currentLocale()
    val scroll = rememberScrollState()
    // La journée ouverte est souvent la dernière : elle doit être visible.
    LaunchedEffect(scroll.maxValue) { if (selected == days.last().day && scroll.maxValue != Int.MAX_VALUE) scroll.scrollTo(scroll.maxValue) }
    Row(
        Modifier.toEdges().horizontalScroll(scroll).selectableGroup().padding(start = BcrSpace.Lg, end = BcrSpace.Lg, bottom = BcrSpace.Lg),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
    ) {
        days.forEach { day ->
            val active = day.day == selected
            val spoken = Format.longDay(day.day, locale) + ", " + pluralStringResource(R.plurals.event_day_matches, day.total, day.total)
            Column(
                Modifier.clip(MaterialTheme.shapes.small).background(if (active) BcrColors.Action else BcrColors.Pill)
                    .selectable(active, role = Role.Tab) { onDay(day.day) }.heightIn(min = 52.dp).padding(horizontal = BcrSpace.Lg, vertical = BcrSpace.Xs)
                    .clearAndSetSemantics { contentDescription = spoken },
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
            ) {
                Text(Format.shortDay(day.day, locale), style = MaterialTheme.typography.labelLarge)
                Text("${day.total}", color = Color.White.copy(alpha = 0.85f), style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}

private fun LazyListScope.matches(state: EventState, chosen: String?, onDraw: (String?) -> Unit, model: EventViewModel) {
    val failure = state.dayFailure
    val day = state.day
    when {
        failure != null -> item("day-failure") { BcrFailure(failure.message().text(), onRetry = { state.selected?.let(model::select) }) }
        day == null -> item("day-loading") { BcrLoading() }
        else -> {
            day.collection?.takeIf { it.state != "ok" }?.let { item("collection") { Reading(it) } }
            if (day.matches.isEmpty()) {
                item("no-matches") {
                    BcrEmpty(R.drawable.bcr_athlete, stringResource(R.string.event_nomatches_title), stringResource(R.string.event_nomatches_message))
                }
                return
            }
            val draw = chosen?.takeIf { it in day.draws }
            if (day.draws.isNotEmpty()) item("draws") {
                val all = stringResource(R.string.event_draw_all)
                BcrFilter(
                    stringResource(R.string.event_draw), draw ?: all, listOf<Pair<String?, String>>(null to all) + day.draws.map { it to it },
                    draw, active = draw != null, onSelect = onDraw,
                )
            }
            items(day.matches.filter { draw == null || it.discipline == draw }) { match ->
                MatchLine(match, MatchRef.of(state.event?.id, day.day, match.match).takeIf { match.opens })
                BcrLine()
            }
        }
    }
}

@Composable
private fun Reading(collection: Collection) {
    val text = stringResource(
        when (collection.state) {
            "error" -> R.string.collection_error
            "stopped" -> R.string.collection_stopped
            else -> R.string.collection_notread
        },
    )
    Row(
        Modifier.padding(bottom = BcrSpace.Sm), horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(R.drawable.bcr_alert), null, Modifier.size(16.dp), BcrColors.Accent)
        BcrCaption(listOfNotNull(text, Format.moment(collection.at, currentLocale())).joinToString(" · "))
    }
}

@Composable
private fun MatchLine(match: DayMatch, ref: MatchRef?) {
    val large = largeText()
    Row(
        Modifier.fillMaxWidth().opensMatch(ref).semantics(mergeDescendants = true) {}.padding(vertical = BcrSpace.Md),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
            Text(disciplineName(match.kind, match.gender, match.age, match.discipline), style = MaterialTheme.typography.titleMedium)
            if (match.details.isNotEmpty()) BcrCaption(match.details)
            if (large) Status(match.status)
        }
        if (!large) Status(match.status)
        if (ref != null) Icon(painterResource(R.drawable.bcr_chevron), null, Modifier.size(18.dp), BcrColors.Soft)
    }
}

/** Une rencontre seulement prévue n’a pas d’étiquette. */
@Composable
private fun Status(status: String) {
    val valid = status == "validated"
    val name = when (status) {
        "validated" -> R.string.match_status_validated
        "correction_pending" -> R.string.match_status_correction
        "no_result" -> R.string.match_status_none
        "special" -> R.string.match_status_special
        else -> return
    }
    Text(
        stringResource(name),
        Modifier.background(if (valid) BcrColors.Maple else BcrColors.Pill, CircleShape).padding(horizontal = BcrSpace.Sm, vertical = BcrSpace.Xs),
        color = if (valid) Color.White else BcrColors.Soft, style = MaterialTheme.typography.bodySmall,
    )
}
