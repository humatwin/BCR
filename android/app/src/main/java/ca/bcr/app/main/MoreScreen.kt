package ca.bcr.app.main

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.account.provinceName
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrHeading
import ca.bcr.app.design.BcrLine
import ca.bcr.app.design.BcrSearchField
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.BcrSubsection
import ca.bcr.app.people.PlayersViewModel
import ca.bcr.app.people.Stars
import ca.bcr.app.people.searchResults
import ca.bcr.app.players.Mine
import ca.bcr.app.rankings.RatingRow
import ca.bcr.app.welcome.IconTile

/** Recherche rapide et accès aux espaces déjà disponibles. */
@Composable
internal fun MoreScreen(
    model: PlayersViewModel,
    stars: Stars,
    mine: Mine,
    onMine: () -> Unit,
    onPlayers: () -> Unit,
    onAnalyst: () -> Unit,
    onSettings: () -> Unit,
) {
    LifecycleStartEffect(mine.player) {
        onMine()
        onStopOrDispose {}
    }
    val query by model.query.collectAsStateWithLifecycle()
    val results by model.results.collectAsStateWithLifecycle()
    LazyColumn(
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = BcrSpace.Lg, end = BcrSpace.Lg, bottom = BcrSpace.Section),
    ) {
        item("title") { BcrHeading(stringResource(R.string.bcr_tab_more)) }
        item("search") {
            Column(
                Modifier.padding(top = BcrSpace.Sm, bottom = BcrSpace.Section),
                verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
            ) {
                BcrSubsection(stringResource(R.string.more_explore))
                BcrSearchField(stringResource(R.string.players_search), query, onText = model::type)
            }
        }
        if (PlayersViewModel.isSearch(query)) {
            searchResults(results, stars, model)
        } else {
            item("tiles") {
                Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                    Tile(R.drawable.bcr_chart, stringResource(R.string.analyst_title), Modifier.fillMaxWidth(), onAnalyst)
                    Row(Modifier.height(IntrinsicSize.Max), horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                        Tile(R.drawable.bcr_people, stringResource(R.string.more_players), Modifier.weight(1f), onPlayers)
                        Tile(R.drawable.bcr_gear, stringResource(R.string.account_more_settings), Modifier.weight(1f), onSettings)
                    }
                }
            }
            mine.nearby?.takeIf { it.items.isNotEmpty() }?.let { nearby ->
                item("nearby") {
                    Column(
                        Modifier.padding(top = BcrSpace.Section, bottom = BcrSpace.Xs),
                        verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs),
                    ) {
                        BcrSubsection(stringResource(R.string.explore_nearby))
                        val place = nearby.province?.let { provinceName(it) } ?: stringResource(R.string.rankings_scope_canada)
                        BcrCaption(stringResource(nearby.board.title) + " · " + place)
                    }
                }
                items(nearby.items) { row ->
                    RatingRow(row, own = row.members.any { it.id == mine.player })
                    BcrLine()
                }
            }
        }
    }
}

@Composable
private fun Tile(@DrawableRes icon: Int, label: String, modifier: Modifier, onClick: () -> Unit) {
    val shape = RoundedCornerShape(22.dp)
    Column(
        modifier.fillMaxHeight().heightIn(min = 144.dp).clip(shape).background(BcrColors.Raised)
            .border(1.dp, BcrColors.Hairline, shape).clickable(role = Role.Button, onClick = onClick).padding(BcrSpace.Lg),
        verticalArrangement = Arrangement.spacedBy(BcrSpace.Lg, Alignment.CenterVertically),
    ) {
        IconTile(icon, 44)
        Text(label.uppercase(), style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold))
    }
}
