package ca.bcr.app.events

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.design.BcrAvatar
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrFailure
import ca.bcr.app.design.BcrFigures
import ca.bcr.app.design.BcrLoading
import ca.bcr.app.design.BcrPage
import ca.bcr.app.design.BcrPlayerName
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.Format
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.disciplineName
import ca.bcr.app.design.largeText
import ca.bcr.app.design.opens
import ca.bcr.app.players.SidePlayer
import ca.bcr.app.welcome.message
import ca.bcr.app.welcome.text

/** Une rencontre publiée : deux côtés, leurs manches et le gagnant. */
@Composable
internal fun MatchScreen(model: MatchViewModel, onBack: () -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    BcrPage(stringResource(R.string.match_screen), onBack) {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(BcrSpace.Lg),
            verticalArrangement = Arrangement.spacedBy(BcrSpace.Lg),
        ) {
            when (val now = state) {
                MatchState.Loading -> BcrLoading()
                is MatchState.Failed -> BcrFailure(now.failure.message().text(), onRetry = model::load)
                is MatchState.Ready -> Sheet(now.sheet)
            }
        }
    }
}

@Composable
private fun Sheet(sheet: MatchSheet) {
    Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
        Text(
            disciplineName(sheet.kind, sheet.gender, sheet.age, sheet.discipline), Modifier.semantics { heading() },
            style = MaterialTheme.typography.displayMedium,
        )
        BcrCaption(
            listOfNotNull(sheet.event.title, Format.longDay(sheet.day, currentLocale()), sheet.round?.ifBlank { null }).joinToString(" · "),
        )
    }
    if (sheet.correcting) {
        Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(R.drawable.bcr_alert), null, Modifier.size(16.dp), BcrColors.Accent)
            BcrCaption(stringResource(R.string.match_status_correction_long))
        }
    }
    val games = sheet.games.orEmpty().filter { it.size == 2 }
    SideCard(sheet.sides.a, games, sheet.winner == "A")
    SideCard(sheet.sides.b, games.map { it.reversed() }, sheet.winner == "B")
}

/** [games] : manches `[ce côté, l’autre]`, en rouge si ce côté les gagne. */
@Composable
private fun SideCard(players: List<SidePlayer>, games: List<List<Int>>, won: Boolean) {
    val shape = RoundedCornerShape(22.dp)
    Column(
        Modifier.fillMaxWidth().background(BcrColors.Raised, shape)
            .then(if (won) Modifier.border(1.5.dp, BcrColors.Action.copy(alpha = 0.8f), shape) else Modifier).padding(BcrSpace.Lg),
        verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
    ) {
        if (won) {
            Text(
                stringResource(R.string.match_winner).uppercase(),
                Modifier.align(Alignment.End).background(BcrColors.Action, CircleShape).padding(horizontal = BcrSpace.Sm, vertical = 2.dp),
                style = MaterialTheme.typography.bodySmall,
            )
        }
        val large = largeText()
        Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) { players.forEach { Player(it) } }
            if (!large) Games(games)
        }
        if (large) Games(games)
    }
}

@Composable
private fun Player(player: SidePlayer) {
    val name = player.shown
    Row(
        Modifier.fillMaxWidth().opens(player.id.takeIf { name != null }).heightIn(min = BcrSpace.Target),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
    ) {
        BcrAvatar(40.dp, player.id.takeIf { name != null })
        if (name != null) BcrPlayerName(name, player.id)
        else Text(stringResource(R.string.match_hidden), color = BcrColors.Soft, style = MaterialTheme.typography.bodyLarge)
    }
}

@Composable
private fun Games(games: List<List<Int>>) {
    if (games.isEmpty()) return
    val spoken = stringResource(R.string.match_games_a11y, games.joinToString(", ") { "${it[0]}-${it[1]}" })
    Row(Modifier.clearAndSetSemantics { contentDescription = spoken }, horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
        games.forEach { (own, other) ->
            Text(
                "$own", Modifier.widthIn(min = 26.dp), color = if (own > other) BcrColors.Accent else Color.White,
                style = BcrFigures, textAlign = TextAlign.End, maxLines = 1, softWrap = false,
            )
        }
    }
}
