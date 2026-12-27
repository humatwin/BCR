package ca.bcr.app.people

import android.view.HapticFeedbackConstants
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.data.Listing
import ca.bcr.app.data.Person
import ca.bcr.app.design.BcrAvatar
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrEmpty
import ca.bcr.app.design.BcrFailure
import ca.bcr.app.design.BcrLine
import ca.bcr.app.design.BcrMore
import ca.bcr.app.design.BcrPage
import ca.bcr.app.design.BcrPlayerName
import ca.bcr.app.design.BcrSearchField
import ca.bcr.app.design.BcrSection
import ca.bcr.app.design.BcrSkeleton
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.Format
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.opens
import ca.bcr.app.welcome.message
import ca.bcr.app.welcome.text

/** Joueurs favoris et action de l’étoile, pour toutes les listes de la session. */
internal class Stars(val players: List<Person>, val toggle: (Person) -> Unit) {
    operator fun contains(player: Person) = players.any { it.id == player.id }
}

/** Recherche dans le répertoire. Avant deux lettres, les favoris de l’appareil. */
@Composable
internal fun PlayersScreen(model: PlayersViewModel, stars: Stars, onBack: () -> Unit) {
    val query by model.query.collectAsStateWithLifecycle()
    val results by model.results.collectAsStateWithLifecycle()
    BcrPage(stringResource(R.string.players_title), onBack) {
        LazyColumn(
            Modifier.fillMaxSize(),
            contentPadding = PaddingValues(BcrSpace.Lg, BcrSpace.Md, BcrSpace.Lg, BcrSpace.Section),
        ) {
            item("search") {
                BcrSearchField(
                    stringResource(R.string.players_search), query,
                    Modifier.padding(bottom = BcrSpace.Lg), model::type,
                )
            }
            if (PlayersViewModel.isSearch(query)) searchResults(results, stars, model) else favorites(stars)
        }
    }
}

internal fun LazyListScope.searchResults(results: Listing<PlayerHit, Unit>, stars: Stars, model: PlayersViewModel) {
    val failure = results.failure
    when {
        failure != null -> item("failure") { BcrFailure(failure.message().text(), onRetry = model::retry) }
        // Aussi pendant les 300 ms d’attente après la dernière lettre.
        results.head == null -> item("loading") { BcrSkeleton(6) }
        results.items.isEmpty() -> item("none") {
            BcrEmpty(
                R.drawable.bcr_search, stringResource(R.string.players_none_title),
                stringResource(R.string.players_none_message),
            )
        }
        else -> {
            itemsIndexed(results.items) { _, hit ->
                PlayerRow(hit.person, hit.details(), stars)
                BcrLine()
            }
            if (results.next != null) {
                item("more") { BcrMore(results.loadingMore, results.moreFailure != null, model::more) }
            }
        }
    }
}

internal fun LazyListScope.favorites(stars: Stars) {
    item("favorites") { BcrSection(stringResource(R.string.favorites_title), Modifier.padding(vertical = BcrSpace.Sm)) }
    if (stars.players.isEmpty()) {
        item("no-favorites") {
            Text(
                stringResource(R.string.favorites_empty), Modifier.padding(vertical = BcrSpace.Sm),
                color = BcrColors.Soft, style = MaterialTheme.typography.bodyLarge,
            )
        }
    } else {
        items(stars.players) { player ->
            PlayerRow(player, emptyList(), stars)
            BcrLine()
        }
    }
}

/** « Simple 1 820 · 3 tournois en 12 mois », ou rien sans cote ni tournoi. */
@Composable
private fun PlayerHit.details(): List<String> = buildList {
    if (amateur) add(stringResource(R.string.player_amateur))
    val facts = buildList {
        rating?.let { value ->
            val discipline = when (pool) {
                "singles" -> stringResource(R.string.pool_singles) + " "
                "doubles" -> stringResource(R.string.pool_doubles) + " "
                "mixed" -> stringResource(R.string.pool_mixed) + " "
                else -> ""
            }
            add(discipline + Format.whole(value, currentLocale()))
        }
        tournaments?.takeIf { it > 0 }?.let { add(pluralStringResource(R.plurals.players_tournaments, it, it)) }
    }
    if (facts.isNotEmpty()) add(facts.joinToString(" · "))
}

@Composable
private fun PlayerRow(player: Person, details: List<String>, stars: Stars) {
    Row(
        Modifier.fillMaxWidth().opens(player.id).padding(vertical = BcrSpace.Md),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Lg), verticalAlignment = Alignment.CenterVertically,
    ) {
        BcrAvatar(56.dp, player.id)
        Column(
            Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs),
        ) {
            BcrPlayerName(player.name, player.id)
            details.forEach { BcrCaption(it) }
        }
        Star(player, stars)
    }
}

@Composable
internal fun Star(player: Person, stars: Stars) = Star(player.name, player in stars) { stars.toggle(player) }

@Composable
internal fun Star(name: String, kept: Boolean, onToggle: () -> Unit) {
    val view = LocalView.current
    val label = stringResource(if (kept) R.string.favorites_remove else R.string.favorites_add)
    Box(
        Modifier.size(BcrSpace.Target).clip(CircleShape).clickable(role = Role.Button) {
            view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
            onToggle()
        },
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            painterResource(if (kept) R.drawable.bcr_star_fill else R.drawable.bcr_star), "$label, $name",
            Modifier.size(24.dp), if (kept) BcrColors.Accent else BcrColors.Soft,
        )
    }
}
