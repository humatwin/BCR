package ca.bcr.app.rankings

import android.view.HapticFeedbackConstants
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.isTraversalGroup
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.traversalIndex
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.account.Eligibility
import ca.bcr.app.account.provinceName
import ca.bcr.app.data.Listing
import ca.bcr.app.design.BcrAvatar
import ca.bcr.app.design.BcrButton
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrDivisionMark
import ca.bcr.app.design.BcrEmpty
import ca.bcr.app.design.BcrFailure
import ca.bcr.app.design.BcrFigures
import ca.bcr.app.design.BcrFilter
import ca.bcr.app.design.BcrLine
import ca.bcr.app.design.BcrMenu
import ca.bcr.app.design.BcrMore
import ca.bcr.app.design.BcrMove
import ca.bcr.app.design.BcrPlayerName
import ca.bcr.app.design.BcrSkeleton
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.Format
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.elite
import ca.bcr.app.design.largeText
import ca.bcr.app.design.opens
import ca.bcr.app.design.spoken
import ca.bcr.app.players.Mine
import ca.bcr.app.welcome.message
import ca.bcr.app.welcome.text
import java.text.Collator

/** La cote BCR ou le classement officiel de Badminton Canada, par pages de 50. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun RankingsScreen(
    model: RankingsViewModel,
    mine: Mine,
    onMine: () -> Unit,
    onPlayers: () -> Unit,
    /** Liste demandée par une alerte. */
    asked: Board? = null,
    onAsked: () -> Unit = {},
) {
    LaunchedEffect(asked) {
        asked?.let {
            model.open(it)
            onAsked()
        }
    }
    val choice by model.choice.collectAsStateWithLifecycle()
    val filters by model.filters.collectAsStateWithLifecycle()
    val rating by model.rating.collectAsStateWithLifecycle()
    val national by model.national.collectAsStateWithLifecycle()
    val list = rememberLazyListState()
    val view = LocalView.current
    LifecycleStartEffect(model) {
        model.show()
        onStopOrDispose {}
    }
    // Une autre liste se lit depuis son début, avec les filtres sous les yeux.
    var shown by rememberSaveable { mutableStateOf(choice.toString()) }
    LaunchedEffect(choice) {
        if (shown != choice.toString()) {
            shown = choice.toString()
            view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
            list.scrollToItem(0)
        }
    }
    LaunchedEffect(choice.source) { if (choice.source == Source.Bcr) onMine() }
    Column(Modifier.fillMaxSize()) {
        PullToRefreshBox(isRefreshing = false, onRefresh = model::load, modifier = Modifier.weight(1f)) {
            LazyColumn(
                Modifier.fillMaxSize(), list,
                contentPadding = PaddingValues(start = BcrSpace.Lg, end = BcrSpace.Lg, bottom = BcrSpace.Section),
            ) {
                item("title") { SourceMenu(choice.source, detail(choice.source, rating.head, national.head), model::choose) }
                item("note") { SourceNote(choice.source) }
                item("filters") { Filters(choice, filters, model) }
                if (choice.source == Source.Bcr) rating(rating, model, onPlayers) else national(national, model, onPlayers)
            }
        }
        if (choice.source == Source.Bcr) MyRank(mine, choice)
    }
}

/** Le titulaire reste repérable, même très loin dans la liste. Rien s’il n’y est pas classé. */
@Composable
private fun MyRank(mine: Mine, choice: Choice) {
    val player = mine.player ?: return
    val spot = mine.position?.spot(choice.board, choice.province, choice.age) ?: return
    val locale = currentLocale()
    // Le Général réunit plusieurs disciplines : aucune cote n’y est affichée à tort.
    val rating = choice.board.pool?.let { mine.profile?.rating(it) }
    BcrLine()
    Row(
        Modifier.fillMaxWidth().background(BcrColors.Raised).opens(player).heightIn(min = 56.dp)
            .padding(horizontal = BcrSpace.Lg, vertical = BcrSpace.Sm),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
    ) {
        if (!largeText()) BcrAvatar(34.dp, player)
        Column(Modifier.weight(1f)) {
            BcrCaption(stringResource(R.string.rankings_me))
            Text(
                listOfNotNull(
                    stringResource(R.string.rank_ordinal, spot.rank), spot.of?.let { stringResource(R.string.rank_of, it) },
                ).joinToString(" "),
                style = MaterialTheme.typography.titleMedium,
            )
        }
        rating?.let {
            Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
                it.division?.let { division -> BcrDivisionMark(division, 11.dp) }
                Text(Format.whole(it.rating, locale), style = BcrFigures.copy(fontWeight = FontWeight.ExtraBold))
            }
        }
        Icon(painterResource(R.drawable.bcr_chevron), null, Modifier.size(18.dp), BcrColors.Soft)
    }
}

@Composable
private fun detail(source: Source, rating: RankingsHead?, national: NationalHead?): String? = when (source) {
    Source.Bcr -> rating?.asOf?.let { stringResource(R.string.rankings_updated, Format.day(it, currentLocale())) }
    Source.Canada -> national?.week?.let { stringResource(R.string.rankings_national_week, it) }
}

/** Le titre ouvre le choix du classement. Dessous, la source et la date de ses données. */
@Composable
private fun SourceMenu(source: Source, detail: String?, onSource: (Source) -> Unit) {
    val title = stringResource(R.string.rankings_title)
    val current = listOfNotNull(stringResource(source.title), detail).joinToString(" · ")
    val hint = stringResource(R.string.rankings_choose)
    BcrMenu(Source.entries.map { it to stringResource(it.title) }, source, onSource, Modifier.fillMaxWidth()) { open ->
        Column(
            Modifier.fillMaxWidth().padding(top = BcrSpace.Md).clip(MaterialTheme.shapes.medium)
                .clickable(onClickLabel = hint, role = Role.DropdownList, onClick = open)
                .padding(vertical = BcrSpace.Sm).semantics(mergeDescendants = true) { heading() },
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Spacer(Modifier.width(24.dp))
                Text(
                    title.uppercase(), Modifier.weight(1f, fill = false).padding(horizontal = BcrSpace.Sm),
                    style = MaterialTheme.typography.displayLarge, textAlign = TextAlign.Center,
                )
                Icon(painterResource(R.drawable.bcr_chevron_down), null, Modifier.size(24.dp))
            }
            Text(current, color = BcrColors.Soft, style = MaterialTheme.typography.labelLarge, textAlign = TextAlign.Center)
        }
    }
}

@Composable
private fun SourceNote(source: Source) {
    var open by rememberSaveable { mutableStateOf(false) }
    val bcr = source == Source.Bcr
    // Lus ici : la fenêtre ne suit pas toujours la langue choisie dans l’app.
    val title = stringResource(source.title)
    val note = stringResource(if (bcr) R.string.rankings_note_bcr else R.string.rankings_note_canada)
    val ok = stringResource(R.string.account_action_ok)
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        Box(
            Modifier.heightIn(min = BcrSpace.Target).clickable(role = Role.Button) { open = true },
            contentAlignment = Alignment.Center,
        ) {
            Row(
                Modifier.background(BcrColors.Raised, CircleShape).padding(horizontal = BcrSpace.Md, vertical = BcrSpace.Sm),
                horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(painterResource(if (bcr) R.drawable.bcr_trend else R.drawable.bcr_info), null, Modifier.size(18.dp))
                Text(
                    stringResource(if (bcr) R.string.rankings_explain else R.string.rankings_about),
                    style = MaterialTheme.typography.labelLarge,
                )
            }
        }
    }
    if (open) {
        AlertDialog(
            onDismissRequest = { open = false },
            confirmButton = { TextButton({ open = false }) { Text(ok, color = BcrColors.Accent) } },
            title = { Text(title, style = MaterialTheme.typography.headlineSmall) },
            text = {
                Text(note, Modifier.verticalScroll(rememberScrollState()), style = MaterialTheme.typography.bodyLarge)
            },
            containerColor = BcrColors.Chrome, titleContentColor = Color.White, textContentColor = Color.White,
        )
    }
}

/** Une seule rangée qui défile : liste, province, puis âge pour la cote BCR. */
@Composable
private fun Filters(choice: Choice, filters: RankingFilters, model: RankingsViewModel) {
    val bcr = choice.source == Source.Bcr
    Row(
        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(vertical = BcrSpace.Sm),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
    ) {
        BcrFilter(
            stringResource(R.string.rankings_board_choose), stringResource(choice.board.title),
            choice.source.boards.map { it to stringResource(it.title) }, choice.board, active = false, model::choose,
        )
        val provinces = if (bcr) filters.provinces.map { it.province } else Eligibility.Provinces
        if (provinces.isNotEmpty() || choice.province != null) {
            val all = stringResource(R.string.rankings_scope_canada)
            val order = Collator.getInstance(currentLocale())
            val names = provinces.map { it to provinceName(it) }.sortedWith { a, b -> order.compare(a.second, b.second) }
            BcrFilter(
                stringResource(R.string.rankings_province_choose), choice.province?.let { provinceName(it) } ?: all,
                listOf<Pair<String?, String>>(null to all) + names, choice.province, choice.province != null,
                model::chooseProvince,
            )
        }
        if (bcr && (filters.ages.isNotEmpty() || choice.age != null)) {
            BcrFilter(
                stringResource(R.string.rankings_age_choose), choice.age ?: stringResource(R.string.rankings_age_short),
                listOf<Pair<String?, String>>(null to stringResource(R.string.rankings_age_all)) +
                    filters.ages.map { it.age to it.age },
                choice.age, choice.age != null, model::chooseAge,
            )
        }
    }
}

// Cote BCR

private fun LazyListScope.rating(state: Listing<RankingItem, RankingsHead>, model: RankingsViewModel, onPlayers: () -> Unit) {
    val failure = state.failure
    val head = state.head
    when {
        failure != null -> item("failure") { BcrFailure(failure.message().text(), onRetry = model::load) }
        head == null -> item("loading") { BcrSkeleton(8, Modifier.padding(top = BcrSpace.Sm)) }
        state.items.isEmpty() -> item("none") {
            Nobody(
                R.drawable.bcr_cup, stringResource(R.string.rankings_none_title),
                stringResource(R.string.rankings_none_message, head.rules.matches, head.rules.months), onPlayers,
            )
        }
        else -> {
            val podium = state.items.podium()
            if (podium.isNotEmpty()) item("podium") { Podium(podium) }
            items(state.items.drop(podium.size)) { row ->
                RatingRow(row)
                BcrLine()
            }
            more(state, model)
        }
    }
}

private fun LazyListScope.more(state: Listing<*, *>, model: RankingsViewModel) {
    if (state.next != null) item("more") { BcrMore(state.loadingMore, state.moreFailure != null, model::more) }
}

@Composable
private fun Nobody(icon: Int, title: String, message: String, onPlayers: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
        BcrEmpty(icon, title, message)
        BcrButton(stringResource(R.string.rankings_empty_action), onPlayers)
    }
}

/** Deuxième, premier, troisième : l’ordre de lecture reste celui des rangs. */
@Composable
private fun Podium(top: List<RankingItem>) {
    Row(
        Modifier.fillMaxWidth().padding(top = BcrSpace.Sm, bottom = BcrSpace.Lg).semantics { isTraversalGroup = true },
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.Bottom,
    ) {
        Step(top[1], 92.dp, Modifier.weight(1f))
        Step(top[0], 124.dp, Modifier.weight(1f))
        Step(top[2], 72.dp, Modifier.weight(1f))
    }
}

@Composable
private fun Step(entry: RankingItem, height: Dp, modifier: Modifier) {
    val first = entry.rank == 1
    Column(
        modifier.then(if (entry.pair) Modifier else Modifier.clip(MaterialTheme.shapes.small).opens(entry.id))
            .semantics(mergeDescendants = true) { traversalIndex = entry.rank.toFloat() },
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(if (entry.pair) (-10).dp else 0.dp)) {
            val size = if (entry.pair) (if (first) 48 else 40) else (if (first) 64 else 52)
            entry.members.forEach { BcrAvatar(size.dp, it.id) }
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            entry.members.forEach { member ->
                val spoken = spoken(member.name, member.id)
                val style = MaterialTheme.typography.labelLarge
                BasicText(
                    Format.name(member.name).second.uppercase(),
                    (if (entry.pair) Modifier.opens(member.id).heightIn(min = 24.dp) else Modifier)
                        .clearAndSetSemantics { contentDescription = spoken },
                    style = style.copy(fontWeight = FontWeight.ExtraBold, color = Color.White, textAlign = TextAlign.Center)
                        .elite(member.id),
                    maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis,
                    autoSize = TextAutoSize.StepBased(minFontSize = (9f / LocalDensity.current.fontScale.coerceAtLeast(1f)).sp, maxFontSize = 13.sp, stepSize = 0.5.sp),
                )
            }
        }
        BcrMove(entry.move)
        Column(
            Modifier.fillMaxWidth().heightIn(min = height)
                .background(if (first) BcrColors.Hero else SolidColor(BcrColors.Pill), RoundedCornerShape(topStart = 16.dp, topEnd = 16.dp))
                .padding(BcrSpace.Xs),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
        ) {
            Text("${entry.rank}", style = MaterialTheme.typography.displayMedium)
            Row(horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically) {
                entry.division?.let { BcrDivisionMark(it, 9.dp) }
                Text(Format.whole(entry.rating, currentLocale()), style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}

@Composable
private fun Rank(rank: Int, move: Move) {
    Column(
        Modifier.widthIn(min = 56.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Text(
            "$rank", color = if (rank <= 3) BcrColors.Action else Color.White, maxLines = 1, softWrap = false,
            style = MaterialTheme.typography.displayMedium,
        )
        BcrMove(move)
    }
}

/** Une ligne ouvre la fiche. Dans une paire, chaque nom ouvre la sienne. [own] surligne le titulaire. */
@Composable
internal fun RatingRow(row: RankingItem, own: Boolean = false) {
    val large = largeText()
    Row(
        Modifier.fillMaxWidth()
            .then(if (own) Modifier.background(BcrColors.Pill, MaterialTheme.shapes.small) else Modifier)
            .then(if (row.pair) Modifier.semantics(mergeDescendants = true) {} else Modifier.opens(row.id))
            .padding(vertical = BcrSpace.Md),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
    ) {
        Rank(row.rank, row.move)
        val facts = listOfNotNull(row.province, row.matches?.let { pluralStringResource(R.plurals.rankings_matches, it, it) })
            .joinToString(" · ")
        if (row.pair) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                row.members.forEach { Member(it.name, it.id, link = true) }
                if (facts.isNotEmpty()) BcrCaption(facts)
                if (large) Rating(row)
            }
        } else {
            if (!large) BcrAvatar(46.dp, row.id)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                BcrPlayerName(row.name, row.id)
                if (facts.isNotEmpty()) BcrCaption(facts)
                if (large) Rating(row)
            }
        }
        if (!large) Rating(row)
    }
}

@Composable
private fun Rating(row: RankingItem) {
    Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
        row.division?.let { BcrDivisionMark(it, 11.dp) }
        Text(Format.whole(row.rating, currentLocale()), style = BcrFigures.copy(fontWeight = FontWeight.ExtraBold))
    }
}

@Composable
private fun Member(name: String, player: String?, detail: String? = null, link: Boolean = false) {
    Row(
        if (link) Modifier.fillMaxWidth().opens(player).heightIn(min = BcrSpace.Target) else Modifier,
       horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically) {
        if (!largeText()) BcrAvatar(34.dp, player)
        Column(Modifier.weight(1f)) {
            BcrPlayerName(name, player)
            if (detail != null) BcrCaption(detail)
        }
    }
}

// Badminton Canada

private fun LazyListScope.national(state: Listing<NationalItem, NationalHead>, model: RankingsViewModel, onPlayers: () -> Unit) {
    val failure = state.failure
    val head = state.head
    when {
        failure != null -> item("failure") { BcrFailure(failure.message().text(), onRetry = model::load) }
        head == null -> item("loading") { BcrSkeleton(8, Modifier.padding(top = BcrSpace.Sm)) }
        // Aucune édition publiée, ou aucune ligne pour cette province : deux situations différentes.
        head.edition == null -> item("empty") {
            Nobody(
                R.drawable.bcr_flag, stringResource(R.string.rankings_national_empty_title),
                stringResource(R.string.rankings_national_empty_message), onPlayers,
            )
        }
        state.items.isEmpty() -> item("none") {
            Nobody(
                R.drawable.bcr_flag, stringResource(R.string.rankings_national_none_title),
                stringResource(R.string.rankings_national_none_message), onPlayers,
            )
        }
        else -> {
            items(state.items) { row ->
                NationalRow(row)
                BcrLine()
            }
            more(state, model)
        }
    }
}

/** Rang, points et tournois tels que publiés, même sous un filtre de province. */
@Composable
private fun NationalRow(row: NationalItem) {
    val large = largeText()
    Row(
        Modifier.fillMaxWidth().padding(vertical = BcrSpace.Md).semantics(mergeDescendants = true) {},
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
    ) {
        Rank(row.rank, row.move)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
            row.players.forEach { Member(it.name, it.id, it.province, link = true) }
            if (large) Points(row, Alignment.Start)
        }
        if (!large) Points(row, Alignment.End)
    }
}

@Composable
private fun Points(row: NationalItem, side: Alignment.Horizontal) {
    Column(horizontalAlignment = side, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        row.points?.let {
            Text(
                stringResource(R.string.rankings_points, Format.whole(it, currentLocale())),
                style = BcrFigures.copy(fontWeight = FontWeight.ExtraBold),
            )
        }
        row.tournaments?.let { BcrCaption(stringResource(R.string.rankings_tournaments, it)) }
    }
}
