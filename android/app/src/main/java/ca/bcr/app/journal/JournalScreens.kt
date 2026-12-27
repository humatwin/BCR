package ca.bcr.app.journal

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.account.provinceName
import ca.bcr.app.data.Person
import ca.bcr.app.design.BcrAvatar
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrCard
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrEmpty
import ca.bcr.app.design.BcrEyebrow
import ca.bcr.app.design.BcrFailure
import ca.bcr.app.design.BcrFigures
import ca.bcr.app.design.BcrHero
import ca.bcr.app.design.BcrLine
import ca.bcr.app.design.BcrLoading
import ca.bcr.app.design.BcrMore
import ca.bcr.app.design.BcrMove
import ca.bcr.app.design.BcrPage
import ca.bcr.app.design.BcrSection
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.BcrSubsection
import ca.bcr.app.design.BcrTitle
import ca.bcr.app.design.Format
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.elite
import ca.bcr.app.design.english
import ca.bcr.app.design.largeText
import ca.bcr.app.design.opens
import ca.bcr.app.design.spoken
import ca.bcr.app.events.MatchRef
import ca.bcr.app.events.opensMatch
import ca.bcr.app.reels.Clip
import ca.bcr.app.reels.ClipCard
import ca.bcr.app.reels.ClipRow
import ca.bcr.app.reels.Reels
import ca.bcr.app.welcome.message
import ca.bcr.app.welcome.text
import ca.bcr.app.welcome.title

/** Une édition telle que parue. Ses classements ne suivent jamais ceux d’aujourd’hui. */
@Composable
internal fun EditionScreen(model: EditionViewModel, onArchive: () -> Unit, onMine: (() -> Unit)?, onBack: () -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    BcrPage(stringResource(R.string.journal_screen), onBack) {
        when (val now = state) {
            EditionState.Loading -> BcrLoading(Modifier.padding(top = 80.dp))
            EditionState.Missing -> Around {
                BcrEmpty(
                    R.drawable.bcr_news, stringResource(R.string.journal_missing_title),
                    stringResource(R.string.journal_missing_message),
                )
            }
            is EditionState.Failed -> Around { BcrFailure(now.failure.message().text(), onRetry = model::load) }
            is EditionState.Ready -> Edition(now.edition, onArchive, onMine)
        }
    }
}

@Composable
internal fun Around(content: @Composable () -> Unit) =
    Box(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(BcrSpace.Lg)) { content() }

@Composable
private fun Edition(edition: JournalEdition, onArchive: () -> Unit, onMine: (() -> Unit)?) {
    val english = currentLocale().english
    var reel by rememberSaveable { mutableStateOf<String?>(null) }
    reel?.let { if (edition.reels.isNotEmpty()) Reels(edition.reels, it) { reel = null } }
    LazyColumn(
        Modifier.fillMaxSize(), contentPadding = PaddingValues(BcrSpace.Lg, BcrSpace.Lg, BcrSpace.Lg, BcrSpace.Section),
        verticalArrangement = Arrangement.spacedBy(BcrSpace.Md),
    ) {
        item("masthead") {
            Column(Modifier.padding(bottom = BcrSpace.Md), verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                BcrEyebrow(stringResource(R.string.journal_name) + " · " + edition.name.text(english))
                BcrTitle(edition.title.text(english).uppercase())
                edition.intro?.text(english)?.takeIf { it.isNotEmpty() }?.let {
                    Text(it, color = Color.White.copy(alpha = 0.9f), style = MaterialTheme.typography.bodyLarge)
                }
                edition.matches?.takeIf { it > 0 }?.let { BcrCaption(pluralStringResource(R.plurals.journal_matches, it, it)) }
            }
        }
        edition.cover?.takeIf { it.player != null || it.clip?.usable == true || !it.caption?.text(english).isNullOrEmpty() }?.let { cover ->
            item("cover") { Cover(cover, english) { reel = it.id } }
        }
        if (onMine != null) item("mine") { MineCard(onMine) }
        if (edition.mentions.isNotEmpty()) {
            item("mentions") { BcrSection(stringResource(R.string.journal_mentions), Modifier.padding(top = BcrSpace.Md)) }
            items(edition.groups) { Mentions(it, english) }
        }
        if (edition.clips.isNotEmpty()) {
            item("clips") {
                Column(Modifier.padding(top = BcrSpace.Md), verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                    BcrSection(stringResource(R.string.reels))
                    val captions = edition.clips.associate { it.clip.id to it.caption?.text(english)?.ifEmpty { null } }
                    ClipRow(edition.clips.map { it.clip }, { captions[it.id] }) { reel = it.id }
                }
            }
        }
        edition.rankings?.takeUnless { it.empty }?.let { rankings ->
            item("rankings") { BcrSection(stringResource(R.string.journal_rankings), Modifier.padding(top = BcrSpace.Md)) }
            if (rankings.elite.isNotEmpty()) {
                item("elite") { BcrSubsection(stringResource(R.string.journal_rankings_elite)) }
                items(rankings.elite) { Ranks(it, english) }
            }
            if (rankings.provinces.isNotEmpty()) {
                item("provinces") { BcrSubsection(stringResource(R.string.journal_rankings_provinces), Modifier.padding(top = BcrSpace.Sm)) }
                items(rankings.provinces) { group ->
                    Fold(group.area?.let { provinceName(it) } ?: group.place?.text(english).orEmpty(), group, english)
                }
            }
            if (rankings.ages.isNotEmpty()) {
                item("ages") { BcrSubsection(stringResource(R.string.journal_rankings_ages), Modifier.padding(top = BcrSpace.Sm)) }
                items(rankings.ages) { Fold(it.age.orEmpty(), it, english) }
            }
        }
        item("archive") {
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { ArchiveLink(onArchive = onArchive) }
        }
    }
}

@Composable
private fun Cover(cover: JournalCover, english: Boolean, onClip: (Clip) -> Unit) {
    BcrHero(Modifier.opens(cover.player?.id)) {
        Column(Modifier.fillMaxWidth().padding(BcrSpace.Xl), verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
            BcrEyebrow(stringResource(R.string.journal_cover), color = Color.White)
            val video: (@Composable (Modifier) -> Unit)? = cover.clip?.takeIf(Clip::usable)?.let { clip -> { ClipCard(clip, it) { onClip(clip) } } }
            val wide = !largeText()
            Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Lg), verticalAlignment = Alignment.Bottom) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) { CoverText(cover, english) }
                if (wide) video?.invoke(Modifier)
            }
            if (!wide) video?.invoke(Modifier)
        }
    }
}

@Composable
private fun CoverText(cover: JournalCover, english: Boolean) {
    cover.player?.let { player ->
        val spoken = spoken(player.name, player.id)
        BcrAvatar(72.dp, player.id, Color.White.copy(alpha = 0.6f))
        Text(
            player.name.uppercase(), Modifier.clearAndSetSemantics { contentDescription = spoken },
            style = MaterialTheme.typography.displayMedium.elite(player.id),
        )
    }
    cover.caption?.text(english)?.takeIf { it.isNotEmpty() }?.let {
        Text(it, color = Color.White.copy(alpha = 0.9f), style = MaterialTheme.typography.bodyLarge)
    }
}

private fun icon(type: String): Int = when (type) {
    "most_active" -> R.drawable.bcr_athlete
    "rating_gain" -> R.drawable.bcr_trend
    "first_win" -> R.drawable.bcr_star_fill
    "first_title", "most_titles" -> R.drawable.bcr_cup_fill
    else -> R.drawable.bcr_rosette
}

@Composable
private fun Mentions(group: List<JournalMention>, english: Boolean) {
    BcrCard(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(BcrSpace.Lg), verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
            Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically) {
                Icon(painterResource(icon(group.first().type)), null, Modifier.size(22.dp))
                BcrSubsection(group.first().title.text(english))
            }
            group.forEachIndexed { index, mention ->
                if (index > 0) BcrLine()
                Mention(mention, group.size > 1, english)
            }
        }
    }
}

@Composable
private fun Mention(mention: JournalMention, ranked: Boolean, english: Boolean) {
    val sides = mention.sides
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
        if (ranked && sides == null && mention.rank != null) {
            val spoken = stringResource(R.string.journal_rank, mention.rank)
            Text(
                "${mention.rank}", Modifier.widthIn(min = 28.dp).clearAndSetSemantics { contentDescription = spoken },
                style = MaterialTheme.typography.displayMedium,
            )
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
            if (sides != null) {
                Side(sides.first, mention.winner == "A")
                Side(sides.second, mention.winner == "B")
                Text(Format.games(mention.games.orEmpty()), style = BcrFigures.copy(fontWeight = FontWeight.ExtraBold))
                listOfNotNull(mention.match?.title, mention.match?.draw).joinToString(" · ").takeIf { it.isNotEmpty() }
                    ?.let { MatchLink(it, mention.match?.ref) }
            } else {
                mention.players.forEach { Name(it, true) }
                mention.detail?.text(english)?.takeIf { it.isNotEmpty() }?.let { BcrCaption(it) }
            }
            mention.caption?.text(english)?.takeIf { it.isNotEmpty() }?.let {
                Text(it, color = Color.White.copy(alpha = 0.9f), style = MaterialTheme.typography.bodyLarge)
            }
        }
    }
}

@Composable
private fun MatchLink(text: String, ref: MatchRef?) {
    Row(
        Modifier.opensMatch(ref).then(if (ref == null) Modifier else Modifier.heightIn(min = BcrSpace.Target)),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Xs), verticalAlignment = Alignment.CenterVertically,
    ) {
        BcrCaption(text, Modifier.weight(1f, fill = false))
        if (ref != null) Icon(painterResource(R.drawable.bcr_chevron), null, Modifier.size(14.dp), BcrColors.Soft)
    }
}

@Composable
private fun Name(player: Person, strong: Boolean, modifier: Modifier = Modifier) {
    val spoken = spoken(player.name, player.id)
    Text(
        player.name,
        modifier.opens(player.id).heightIn(min = BcrSpace.Target).wrapContentHeight()
            .clearAndSetSemantics { contentDescription = spoken },
        style = (if (strong) MaterialTheme.typography.titleMedium else MaterialTheme.typography.bodyLarge).elite(player.id),
    )
}

@Composable
private fun Side(players: List<Person>, won: Boolean) {
    Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f, fill = false)) { players.forEach { Name(it, won) } }
        if (won) Icon(painterResource(R.drawable.bcr_check), stringResource(R.string.journal_winner), Modifier.size(20.dp), BcrColors.Accent)
    }
}

@Composable
private fun Fold(name: String, group: JournalGroup, english: Boolean) {
    var open by rememberSaveable(name) { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth().clip(MaterialTheme.shapes.small).background(BcrColors.Raised.copy(alpha = 0.6f))) {
        Row(
            Modifier.fillMaxWidth().toggleable(open, role = Role.Switch) { open = it }
                .heightIn(min = BcrSpace.Target).padding(BcrSpace.Md),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(name, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            Icon(painterResource(R.drawable.bcr_chevron_down), null, Modifier.size(16.dp).rotate(if (open) 180f else 0f))
        }
        if (open) {
            Column(Modifier.padding(BcrSpace.Sm), verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                group.lists.forEach { Ranks(it, english) }
            }
        }
    }
}

@Composable
private fun Ranks(list: JournalList, english: Boolean) {
    BcrCard(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(BcrSpace.Lg)) {
            Text(
                listOfNotNull(list.board.text(english), list.place?.text(english)).filter { it.isNotEmpty() }.joinToString(" "),
                style = MaterialTheme.typography.titleMedium,
            )
            list.total?.let { BcrCaption(pluralStringResource(R.plurals.journal_ranked, it, it)) }
            list.items.forEach { row ->
                Row(
                    Modifier.fillMaxWidth().opens(row.id).heightIn(min = BcrSpace.Target).semantics(mergeDescendants = true) {},
                    horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("${row.rank}", Modifier.widthIn(min = 26.dp), style = BcrFigures.copy(fontWeight = FontWeight.ExtraBold))
                    Text(row.name, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
                    row.province?.let { BcrCaption(it) }
                    BcrMove(row.move)
                }
            }
        }
    }
}

/** Toutes les éditions parues, par pages de 24. */
@Composable
internal fun ArchiveScreen(model: ArchiveViewModel, onEdition: (String) -> Unit, onBack: () -> Unit) {
    val state by model.issues.collectAsStateWithLifecycle()
    val english = currentLocale().english
    BcrPage(stringResource(R.string.journal_archive_screen), onBack) {
        val failure = state.failure
        when {
            failure != null -> Around { BcrFailure(failure.message().text(), onRetry = model::load) }
            state.head == null -> BcrLoading(Modifier.padding(top = 80.dp))
            state.items.isEmpty() -> Around {
                BcrEmpty(
                    R.drawable.bcr_news, stringResource(R.string.journal_empty_title),
                    stringResource(R.string.journal_empty_message),
                )
            }
            else -> LazyColumn(
                Modifier.fillMaxSize(), contentPadding = PaddingValues(BcrSpace.Lg),
                verticalArrangement = Arrangement.spacedBy(BcrSpace.Md),
            ) {
                items(state.items) { Issue(it, english) { onEdition(it.month) } }
                if (state.next != null) {
                    item("more") { BcrMore(state.loadingMore, state.moreFailure != null, model::more) }
                }
            }
        }
    }
}

@Composable
private fun Issue(issue: JournalIssue, english: Boolean, onClick: () -> Unit) {
    val shape = RoundedCornerShape(22.dp)
    Row(
        Modifier.fillMaxWidth().clip(shape).background(BcrColors.Raised).clickable(role = Role.Button, onClick = onClick)
            .padding(BcrSpace.Lg),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Lg), verticalAlignment = Alignment.CenterVertically,
    ) {
        BcrAvatar(52.dp, issue.cover?.player?.id)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            BcrEyebrow(issue.name.text(english))
            Text(issue.title.text(english), style = MaterialTheme.typography.titleMedium)
            issue.cover?.player?.let { BcrCaption(stringResource(R.string.journal_cover_player, it.name)) }
        }
        Icon(painterResource(R.drawable.bcr_chevron), null, tint = BcrColors.Soft)
    }
}
