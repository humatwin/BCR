package ca.bcr.app.events

import android.view.HapticFeedbackConstants
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.data.Listing
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrEmpty
import ca.bcr.app.design.BcrFailure
import ca.bcr.app.design.BcrHeading
import ca.bcr.app.design.BcrMore
import ca.bcr.app.design.BcrSearchField
import ca.bcr.app.design.BcrSection
import ca.bcr.app.design.BcrSegmented
import ca.bcr.app.design.BcrSkeleton
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.players.montrealToday
import ca.bcr.app.welcome.message
import ca.bcr.app.welcome.text
import java.text.Normalizer
import java.time.LocalDate

/** Calendrier : recherche, circuits principaux ou tous les tournois, et favoris de l’appareil. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun EventsScreen(model: EventsViewModel, favorites: List<EventSummary>) {
    val query by model.query.collectAsStateWithLifecycle()
    val scope by model.scope.collectAsStateWithLifecycle()
    val starred by model.favorites.collectAsStateWithLifecycle()
    val results by model.results.collectAsStateWithLifecycle()
    LifecycleStartEffect(model) {
        model.show()
        onStopOrDispose {}
    }
    PullToRefreshBox(isRefreshing = false, onRefresh = model::load, modifier = Modifier.fillMaxSize()) {
        LazyColumn(
            Modifier.fillMaxSize(), contentPadding = PaddingValues(start = BcrSpace.Lg, end = BcrSpace.Lg, bottom = BcrSpace.Section),
            verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
        ) {
            item("title") { BcrHeading(stringResource(R.string.bcr_tab_tournaments)) }
            item("search") {
                Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically) {
                    BcrSearchField(stringResource(R.string.events_search), query, Modifier.weight(1f), model::type)
                    StarFilter(starred, model::star)
                }
            }
            if (starred) {
                saved(favorites, query)
            } else {
                item("scope") {
                    BcrSegmented(
                        listOf(Scope.Main to stringResource(R.string.events_scope_main), Scope.All to stringResource(R.string.events_scope_all)),
                        scope, Modifier.padding(vertical = BcrSpace.Sm), model::choose,
                    )
                }
                calendar(results, query, model)
            }
        }
    }
}

@Composable
private fun StarFilter(active: Boolean, onToggle: () -> Unit) {
    val view = LocalView.current
    Box(
        Modifier.size(BcrSpace.Target).clip(CircleShape).background(BcrColors.Pill).toggleable(active, role = Role.Switch) {
            view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
            onToggle()
        },
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            painterResource(if (active) R.drawable.bcr_star_fill else R.drawable.bcr_star), stringResource(R.string.events_favorites),
            Modifier.size(22.dp), if (active) BcrColors.Accent else Color.White,
        )
    }
}

private fun LazyListScope.saved(favorites: List<EventSummary>, query: String) {
    val term = query.plain()
    val shown = favorites.asReversed().filter { term in it.title.plain() }
    item("saved") { BcrSection(stringResource(R.string.events_favorites), Modifier.padding(vertical = BcrSpace.Sm)) }
    when {
        favorites.isEmpty() -> item("none") {
            BcrEmpty(R.drawable.bcr_star, stringResource(R.string.events_favorites_empty), stringResource(R.string.events_favorites_hint))
        }
        shown.isEmpty() -> item("none") { NoneFound() }
        else -> cards(shown, null)
    }
}

/** Comparaison sans accent ni majuscule, comme la recherche du serveur. */
private fun String.plain() = Normalizer.normalize(trim(), Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").lowercase()

private fun LazyListScope.calendar(results: Listing<EventSummary, LocalDate>, query: String, model: EventsViewModel) {
    val failure = results.failure
    val today = results.head
    when {
        failure != null -> item("failure") { BcrFailure(failure.message().text(), onRetry = model::load) }
        today == null -> item("loading") { BcrSkeleton(6, Modifier.padding(top = BcrSpace.Sm)) }
        results.items.isEmpty() -> item("none") {
            if (EventsViewModel.term(query) != null) NoneFound() else BcrEmpty(
                R.drawable.bcr_calendar, stringResource(R.string.events_empty_title), stringResource(R.string.events_empty_message),
            )
        }
        else -> {
            val calendar = Calendar(results.items, today)
            if (calendar.upcoming.isNotEmpty()) {
                item("next") { BcrSection(stringResource(R.string.events_next14), Modifier.padding(vertical = BcrSpace.Xs)) }
                cards(calendar.upcoming, today)
                if (calendar.remaining.isNotEmpty()) item("remaining") {
                    BcrSection(stringResource(R.string.events_remaining), Modifier.padding(top = BcrSpace.Lg, bottom = BcrSpace.Xs))
                }
            }
            cards(calendar.remaining, today)
            if (results.next != null) item("more") { BcrMore(results.loadingMore, results.moreFailure != null, model::more) }
        }
    }
}

private fun LazyListScope.cards(events: List<EventSummary>, today: LocalDate?) =
    items(events) { EventCard(it, today ?: montrealToday()) }

@Composable
private fun NoneFound() =
    BcrEmpty(R.drawable.bcr_search, stringResource(R.string.events_none_title), stringResource(R.string.events_none_message))
