package ca.bcr.app.players

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.data.Listing
import ca.bcr.app.design.BcrAvatar
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrEmpty
import ca.bcr.app.design.BcrFailure
import ca.bcr.app.design.BcrFigures
import ca.bcr.app.design.BcrLine
import ca.bcr.app.design.BcrLoading
import ca.bcr.app.design.BcrMore
import ca.bcr.app.design.BcrPage
import ca.bcr.app.design.BcrSection
import ca.bcr.app.design.BcrSkeleton
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.Format
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.disciplineName
import ca.bcr.app.design.elite
import ca.bcr.app.design.opens
import ca.bcr.app.design.spoken
import ca.bcr.app.events.opensMatch
import ca.bcr.app.welcome.message
import ca.bcr.app.welcome.text

private val panel = RoundedCornerShape(22.dp)

/** Adversaires rencontrés en simple, du plus fréquent au moins fréquent. */
internal fun LazyListScope.opponents(state: Listing<Opponent, Unit>, model: PlayerViewModel, onOpen: (String) -> Unit) {
    val failure = state.failure
    when {
        failure != null -> item("failure") { BcrFailure(failure.message().text(), onRetry = model::loadOpponents) }
        state.head == null -> item("loading") { BcrSkeleton(5) }
        state.items.isEmpty() -> item("none") {
            BcrEmpty(R.drawable.bcr_people, stringResource(R.string.h2h_empty_title), stringResource(R.string.h2h_empty_message))
        }
        else -> {
            items(state.items) { opponent ->
                OpponentRow(opponent) { onOpen(opponent.id) }
                BcrLine()
            }
            if (state.next != null) item("more") { BcrMore(state.loadingMore, state.moreFailure != null, model::moreOpponents) }
        }
    }
}

@Composable
private fun OpponentRow(opponent: Opponent, onClick: () -> Unit) {
    val name = spoken(opponent.name, opponent.id)
    val matches = pluralStringResource(R.plurals.h2h_matches, opponent.matches, opponent.matches)
    val record = stringResource(R.string.h2h_record_a11y, opponent.wins, opponent.losses)
    Row(
        Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = onClick).padding(vertical = BcrSpace.Md),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
    ) {
        BcrAvatar(44.dp, opponent.id)
        Column(
            Modifier.weight(1f).clearAndSetSemantics { contentDescription = "$name, $matches, $record" },
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(opponent.name, style = MaterialTheme.typography.titleMedium.elite(opponent.id))
            BcrCaption(matches)
        }
        Text(
            buildAnnotatedString {
                val ahead = opponent.wins > opponent.losses
                withStyle(SpanStyle(if (ahead) BcrColors.Accent else Color.White)) { append("${opponent.wins}") }
                withStyle(SpanStyle(BcrColors.Soft)) { append(" – ") }
                append("${opponent.losses}")
            },
            Modifier.clearAndSetSemantics {}, style = BcrFigures, maxLines = 1, softWrap = false,
        )
        Icon(painterResource(R.drawable.bcr_chevron), null, Modifier.size(18.dp), BcrColors.Soft)
    }
}

/** Deux joueurs côte à côte : bilan, cote, carrière en simple, puis tous leurs matchs. */
@Composable
internal fun HeadToHeadScreen(model: DuelViewModel, onBack: () -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    BcrPage(stringResource(R.string.h2h_screen), onBack) {
        when (val now = state) {
            DuelState.Loading -> BcrLoading(Modifier.padding(top = 80.dp))
            is DuelState.Failed -> Box(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(BcrSpace.Lg)) {
                BcrFailure(now.message.text(), onRetry = model::load)
            }
            is DuelState.Ready -> Duel(now)
        }
    }
}

@Composable
private fun Duel(state: DuelState.Ready) {
    val locale = currentLocale()
    val duel = state.duel
    LazyColumn(
        Modifier.fillMaxSize(), contentPadding = PaddingValues(BcrSpace.Lg, BcrSpace.Lg, BcrSpace.Lg, BcrSpace.Section),
        verticalArrangement = Arrangement.spacedBy(BcrSpace.Md),
    ) {
        item("players") {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                Player(state.player, BcrColors.Action, Modifier.weight(1f))
                Text(
                    stringResource(R.string.h2h_vs), Modifier.padding(top = 30.dp), color = BcrColors.Soft,
                    style = MaterialTheme.typography.displayMedium,
                )
                Player(state.opponent, Color.White, Modifier.weight(1f))
            }
        }
        item("summary") {
            Column(
                Modifier.padding(top = BcrSpace.Lg).background(BcrColors.Raised, panel).padding(BcrSpace.Lg),
                verticalArrangement = Arrangement.spacedBy(BcrSpace.Lg),
            ) {
                val (wins, losses) = duel.summary.wins to duel.summary.losses
                Versus(stringResource(R.string.h2h_wins), wins.toDouble(), losses.toDouble(), "$wins", "$losses")
                val left = state.player.rating(duel.pool)?.rating
                val right = state.opponent.rating(duel.pool)?.rating
                Versus(
                    stringResource(R.string.h2h_rating, stringResource(duel.pool.title)), left, right,
                    left?.let { Format.whole(it, locale) }, right?.let { Format.whole(it, locale) },
                )
            }
        }
        item("career") {
            Column(Modifier.padding(top = BcrSpace.Lg), verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                BcrSection(stringResource(R.string.h2h_career))
                val left = duel.career?.rate
                val right = duel.opponentCareer?.rate
                Box(Modifier.background(BcrColors.Raised, panel).padding(BcrSpace.Lg)) {
                    Versus(
                        stringResource(R.string.h2h_winrate), left?.toDouble(), right?.toDouble(),
                        left?.let { stringResource(R.string.percent, it) }, right?.let { stringResource(R.string.percent, it) },
                    )
                }
            }
        }
        if (duel.matches.isNotEmpty()) {
            item("results") { BcrSection(stringResource(R.string.h2h_results), Modifier.padding(top = BcrSpace.Lg)) }
            items(duel.matches) { Result(it) }
        }
    }
}

@Composable
private fun Player(profile: Profile, ring: Color, modifier: Modifier) {
    val (given, family) = Format.name(profile.name)
    val spoken = spoken(profile.name, profile.id)
    Column(
        modifier.clip(MaterialTheme.shapes.medium).opens(profile.id).padding(vertical = BcrSpace.Xs),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
    ) {
        BcrAvatar(72.dp, profile.id, ring)
        Column(Modifier.clearAndSetSemantics { contentDescription = spoken }, horizontalAlignment = Alignment.CenterHorizontally) {
            if (given.isNotEmpty()) {
                Text(
                    given.uppercase(), textAlign = TextAlign.Center,
                    style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Light).elite(profile.id),
                )
            }
            Text(
                family.uppercase(), textAlign = TextAlign.Center,
                style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold).elite(profile.id),
            )
        }
    }
}

/** Une valeur de chaque côté et deux barres proportionnelles. Sans valeur, un tiret et des barres égales. */
@Composable
private fun Versus(title: String, left: Double?, right: Double?, leftText: String?, rightText: String?) {
    val total = (left ?: 0.0) + (right ?: 0.0)
    val share = if (left != null && right != null && total > 0) (left / total).toFloat() else 0.5f
    val figure = BcrFigures.copy(fontWeight = FontWeight.ExtraBold, fontSize = MaterialTheme.typography.displayMedium.fontSize)
    Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
        Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically) {
            Text(leftText ?: "—", style = figure)
            Text(
                title.uppercase(), Modifier.weight(1f), color = BcrColors.Soft, textAlign = TextAlign.Center,
                style = MaterialTheme.typography.bodySmall,
            )
            Text(rightText ?: "—", style = figure)
        }
        Row(Modifier.fillMaxWidth().height(6.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            // Un poids nul est refusé : ce côté n’a simplement pas de barre.
            if (share > 0f) Spacer(Modifier.weight(share).fillMaxHeight().background(BcrColors.Action, CircleShape))
            if (share < 1f) Spacer(Modifier.weight(1f - share).fillMaxHeight().background(Color.White.copy(alpha = 0.85f), CircleShape))
        }
    }
}

/** Gagnant en gras, points des manches gagnées en rouge. */
@Composable
private fun Result(match: HeadToHead.Match) {
    Column(Modifier.fillMaxWidth().clip(panel).background(BcrColors.Raised).opensMatch(match.ref).semantics(mergeDescendants = true) {}) {
        Column(Modifier.fillMaxWidth().background(BcrColors.Pill).padding(BcrSpace.Lg), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                (match.title ?: stringResource(R.string.timeline_tournament)).uppercase(),
                style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Bold),
            )
            BcrCaption(
                disciplineName(match.kind, match.gender, match.age, match.discipline) + " · " + Format.day(match.day, currentLocale()),
            )
        }
        val games = match.games.orEmpty().filter { it.size == 2 }
        Side(match.sides.a, match.winner == "A", games)
        Box(Modifier.padding(horizontal = BcrSpace.Lg)) { BcrLine() }
        Side(match.sides.b, match.winner == "B", games.map { it.reversed() })
    }
}

@Composable
private fun Side(players: List<SidePlayer>, won: Boolean, games: List<List<Int>>) {
    val hidden = stringResource(R.string.match_hidden)
    val winner = stringResource(R.string.journal_winner)
    Row(
        Modifier.fillMaxWidth().padding(horizontal = BcrSpace.Lg, vertical = BcrSpace.Md),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
            players.forEach { player ->
                val name = player.shown
                Text(
                    name ?: hidden, if (won) Modifier.semantics { contentDescription = "${name ?: hidden}, $winner" } else Modifier,
                    color = if (name == null) BcrColors.Soft else Color.White,
                    style = MaterialTheme.typography.bodyLarge.copy(fontWeight = if (won) FontWeight.Bold else FontWeight.Normal)
                        .let { if (name == null) it else it.elite(player.id) },
                )
            }
        }
        games.forEach { (own, other) ->
            Text(
                "$own", Modifier.widthIn(min = 26.dp), color = if (own > other) BcrColors.Accent else Color.White,
                style = BcrFigures, textAlign = TextAlign.End, maxLines = 1, softWrap = false,
            )
        }
    }
}
