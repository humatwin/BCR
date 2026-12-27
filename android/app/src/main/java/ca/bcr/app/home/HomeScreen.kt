package ca.bcr.app.home

import android.animation.ValueAnimator
import android.view.accessibility.AccessibilityManager
import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.intl.LocaleList
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.design.BcrAvatar
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrEyebrow
import ca.bcr.app.design.BcrHeading
import ca.bcr.app.design.BcrHero
import ca.bcr.app.design.BcrHeroCourt
import ca.bcr.app.design.BcrSection
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.Format
import ca.bcr.app.design.LocalOpenPlayer
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.english
import ca.bcr.app.design.opens
import ca.bcr.app.events.LocalOpenEvent
import ca.bcr.app.events.MyEvents
import ca.bcr.app.events.MyEventsRow
import ca.bcr.app.journal.Forward
import ca.bcr.app.journal.JournalCard
import ca.bcr.app.live.FollowLive
import ca.bcr.app.live.LiveBanner
import ca.bcr.app.live.LiveScreen
import ca.bcr.app.live.LiveViewModel
import ca.bcr.app.players.DivisionLabel
import ca.bcr.app.players.Mine
import ca.bcr.app.reels.ClipRow
import ca.bcr.app.reels.Reels
import coil3.compose.AsyncImage
import kotlinx.coroutines.delay

/** Annonces, Journal et accès aux joueurs. Rien d’inventé : sans annonce, trois cartes présentent BCR. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun HomeScreen(
    model: HomeViewModel,
    live: LiveViewModel,
    events: MyEvents,
    mine: Mine,
    onEdition: (String) -> Unit,
    onArchive: () -> Unit,
    onPlayers: () -> Unit,
    onWeb: (String) -> Unit,
    /** Moment fort demandé par une alerte. */
    asked: String? = null,
    onAsked: () -> Unit = {},
) {
    val state by model.state.collectAsStateWithLifecycle()
    // Le serveur ne connaît que ces deux langues.
    val locale = if (currentLocale().english) "en" else "fr"
    LifecycleStartEffect(model, locale) {
        model.show(locale)
        onStopOrDispose {}
    }
    LifecycleStartEffect(events) {
        events.show()
        onStopOrDispose {}
    }
    val broadcast by live.state.collectAsStateWithLifecycle()
    var watching by rememberSaveable { mutableStateOf<String?>(null) }
    FollowLive(live, watching != null)
    watching?.let { LiveScreen(live, it) { watching = null } }
    var reel by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(asked) {
        asked?.let {
            model.openClip(it)
            onAsked()
        }
    }
    LaunchedEffect(state.clip) {
        state.clip?.let {
            reel = it
            model.clipOpened()
        }
    }
    if (state.clips.isNotEmpty()) reel?.let { Reels(state.clips, it) { reel = null } }
    // Une vidéo demandée par une alerte passe avant l’édition qui s’ouvre d’elle-même.
    val busy = asked != null || state.clip != null || reel != null
    LaunchedEffect(state.opening, busy) {
        if (!busy) state.opening?.let {
            model.opened()
            onEdition(it)
        }
    }
    PullToRefreshBox(state.refreshing, { model.refresh(); events.refresh() }, Modifier.fillMaxSize()) {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                .padding(start = BcrSpace.Lg, end = BcrSpace.Lg, bottom = BcrSpace.Section),
            verticalArrangement = Arrangement.spacedBy(BcrSpace.Section),
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Section)) {
                broadcast.banner?.let { LiveBanner(it, { watching = it.id }, live::hide, Modifier.padding(top = BcrSpace.Sm)) }
                BcrHeading("BCR", Modifier.padding(bottom = 0.dp))
            }
            val upcoming by events.items.collectAsStateWithLifecycle()
            if (upcoming.isNotEmpty()) MyEventsRow(upcoming)
            Carousel(state, model::showPhoto, onWeb)
            JournalCard(state.journal, onEdition, onArchive)
            MyRating(mine)
            if (state.clips.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                    BcrSection(stringResource(R.string.reels))
                    ClipRow(state.clips) { reel = it.id }
                }
            }
            Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                BcrSection(stringResource(R.string.home_players))
                PlayersCard(onPlayers)
            }
        }
    }
}

private class Slide(
    val title: String,
    val body: String?,
    val tag: String?,
    @param:DrawableRes val icon: Int? = null,
    val large: Boolean = false,
    val locale: String? = null,
    val photo: String? = null,
    /** Ouvre la page ou la fiche annoncée. */
    val open: (() -> Unit)? = null,
)

@Composable
private fun presentation() = listOf(
    Slide(
        stringResource(R.string.hero_1_title), stringResource(R.string.hero_1_body),
        stringResource(R.string.hero_1_tag), R.drawable.bcr_card, large = true,
    ),
    Slide(
        stringResource(R.string.hero_2_title), stringResource(R.string.hero_2_body),
        stringResource(R.string.hero_2_tag), R.drawable.bcr_trend, large = true,
    ),
    Slide(
        stringResource(R.string.hero_3_title), stringResource(R.string.hero_3_body),
        stringResource(R.string.hero_3_tag), R.drawable.bcr_seal, large = true,
    ),
)

@Composable
private fun Carousel(state: HomeState, onPhoto: (String) -> Unit, onWeb: (String) -> Unit) {
    val openPlayer = LocalOpenPlayer.current
    val openEvent = LocalOpenEvent.current
    val news = state.announcements.map { item ->
        val open = item.web?.let { { onWeb(it) } } ?: item.player?.let { { openPlayer(it) } }
            ?: item.event?.let { { openEvent(it, null) } }
        Slide(item.title, item.body, item.label, null, false, item.locale, item.photo, open)
    }
    val slides = news.ifEmpty { presentation() }
    // De nouvelles annonces repartent de la première carte.
    key(state.announcements.map { it.id }) {
        val pager = rememberPagerState { slides.size }
        val dragged by pager.interactionSource.collectIsDraggedAsState()
        val moving = rememberMoving()
        LaunchedEffect(pager.settledPage, slides.size, moving, dragged) {
            if (!moving || dragged || slides.size < 2) return@LaunchedEffect
            delay(7_000)
            pager.animateScrollToPage((pager.settledPage + 1) % slides.size)
        }
        val shown = slides.getOrNull(pager.currentPage)?.photo
        LaunchedEffect(shown) { shown?.let(onPhoto) }

        val floor = with(LocalDensity.current) { 250.dp.roundToPx() }
        var tallest by remember(LocalConfiguration.current) { mutableIntStateOf(floor) }
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
            // Toutes les cartes sont mesurées pour partager la hauteur de la plus grande, même en grand texte.
            HorizontalPager(pager, pageSpacing = BcrSpace.Lg, beyondViewportPageCount = slides.size) { page ->
                val slide = slides[page]
                Card(
                    slide, slide.photo?.let { state.photos[it] },
                    Modifier.heightIn(min = with(LocalDensity.current) { tallest.toDp() })
                        .onSizeChanged { if (it.height > tallest) tallest = it.height },
                )
            }
            if (slides.size > 1) {
                Row(Modifier.clearAndSetSemantics {}, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    repeat(slides.size) { page ->
                        val active = page == pager.currentPage
                        Spacer(
                            Modifier.size(if (active) 22.dp else 7.dp, 7.dp)
                                .background(if (active) BcrColors.Action else Color.White.copy(alpha = 0.25f), CircleShape),
                        )
                    }
                }
            }
        }
    }
}

/** Défilement permis : app à l’écran, animations actives et pas d’exploration tactile par un lecteur d’écran. */
@Composable
private fun rememberMoving(): Boolean {
    val context = LocalContext.current
    var moving by remember { mutableStateOf(false) }
    LifecycleResumeEffect(context) {
        val reader = context.getSystemService(AccessibilityManager::class.java)
        moving = ValueAnimator.areAnimatorsEnabled() && reader?.isTouchExplorationEnabled != true
        onPauseOrDispose { moving = false }
    }
    return moving
}

@Composable
private fun Card(slide: Slide, photo: ByteArray?, modifier: Modifier) {
    BcrHero(
        modifier.then(
            if (slide.open == null) Modifier.semantics(mergeDescendants = true) {}
            else Modifier.clickable(role = Role.Button, onClick = slide.open),
        ),
    ) {
        if (photo == null) {
            BcrHeroCourt()
        } else {
            AsyncImage(photo, null, Modifier.matchParentSize(), contentScale = ContentScale.Crop)
            Spacer(
                Modifier.matchParentSize().background(
                    Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.35f), Color.Black.copy(alpha = 0.85f))),
                ),
            )
        }
        Column(Modifier.matchParentSize().padding(BcrSpace.Xl)) {
            Head(slide)
        }
        Column(
            Modifier.align(Alignment.BottomStart).fillMaxWidth()
                .padding(start = BcrSpace.Xl, end = BcrSpace.Xl, bottom = BcrSpace.Xl, top = 76.dp),
            verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
        ) {
            Text(
                said(slide.title.uppercase(), slide.locale), maxLines = if (slide.large) Int.MAX_VALUE else 3,
                overflow = TextOverflow.Ellipsis,
                style = if (slide.large) MaterialTheme.typography.displayLarge else MaterialTheme.typography.displayMedium,
            )
            if (!slide.body.isNullOrBlank()) {
                Text(
                    said(slide.body, slide.locale), color = Color.White.copy(alpha = 0.85f),
                    maxLines = if (slide.large) Int.MAX_VALUE else if (slide.open == null) 5 else 4,
                    overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyLarge,
                )
            }
            if (slide.open != null) Forward(stringResource(R.string.announcement_more))
        }
    }
}

@Composable
private fun Head(slide: Slide) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.weight(1f)) {
            if (!slide.tag.isNullOrBlank()) Row(
                Modifier.border(1.dp, Color.White.copy(alpha = 0.6f), CircleShape)
                    .padding(horizontal = BcrSpace.Md, vertical = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically,
            ) {
                slide.icon?.let { Icon(painterResource(it), null, Modifier.size(16.dp)) }
                Text(
                    said(slide.tag.uppercase(), slide.locale), maxLines = 1, overflow = TextOverflow.Ellipsis,
                    style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Bold),
                )
            }
        }
        Icon(painterResource(R.drawable.bcr_mark), null, Modifier.size(34.dp), Color.White.copy(alpha = 0.9f))
    }
}

/** Une annonce servie dans l’autre langue est lue avec la bonne voix. */
private fun said(text: String, locale: String?) = buildAnnotatedString {
    if (locale == null) append(text) else withStyle(SpanStyle(localeList = LocaleList(locale))) { append(text) }
}

/** « Ta cote » : la discipline principale du titulaire et son prochain palier. */
@Composable
private fun MyRating(mine: Mine) {
    val profile = mine.profile ?: return
    val pool = profile.mainPool
    val rating = profile.rating(pool) ?: return
    val locale = currentLocale()
    val shape = RoundedCornerShape(22.dp)
    Row(
        Modifier.fillMaxWidth().clip(shape).background(BcrColors.Raised).border(1.dp, BcrColors.Hairline, shape)
            .opens(profile.id).padding(BcrSpace.Lg),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
            BcrEyebrow(stringResource(R.string.home_myrating))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), itemVerticalAlignment = Alignment.CenterVertically) {
                Text(
                    Format.whole(rating.rating, locale),
                    style = MaterialTheme.typography.headlineSmall.copy(fontWeight = FontWeight.ExtraBold, fontFeatureSettings = "tnum"),
                )
                rating.division?.let { DivisionLabel(it.tier, it.name.text(locale.english), MaterialTheme.typography.labelLarge) }
                    ?: BcrCaption(stringResource(R.string.rating_provisional))
                BcrCaption("· " + stringResource(pool.title))
            }
            val next = rating.division?.next
            when {
                next != null -> BcrCaption(stringResource(R.string.division_next, next.name.text(locale.english), next.points))
                rating.division != null -> BcrCaption(stringResource(R.string.division_top))
                rating.missing > 0 -> BcrCaption(pluralStringResource(R.plurals.division_first, rating.missing, rating.missing))
            }
        }
        Icon(painterResource(R.drawable.bcr_chevron), null, tint = BcrColors.Soft)
    }
}

@Composable
private fun PlayersCard(onClick: () -> Unit) {
    val shape = RoundedCornerShape(22.dp)
    Row(
        Modifier.fillMaxWidth().clip(shape).background(BcrColors.Raised).border(1.dp, BcrColors.Hairline, shape)
            .clickable(role = Role.Button, onClick = onClick).padding(BcrSpace.Lg),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Lg), verticalAlignment = Alignment.CenterVertically,
    ) {
        BcrAvatar(50.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
            Text(stringResource(R.string.home_players_title), style = MaterialTheme.typography.titleMedium)
            BcrCaption(stringResource(R.string.home_players_body))
        }
        Box(Modifier.size(40.dp).background(BcrColors.Maple, CircleShape), contentAlignment = Alignment.Center) {
            Icon(painterResource(R.drawable.bcr_search), null, Modifier.size(20.dp))
        }
    }
}
