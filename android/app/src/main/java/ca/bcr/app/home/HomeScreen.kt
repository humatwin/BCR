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
import ca.bcr.app.design.BcrHeading
import ca.bcr.app.design.BcrHero
import ca.bcr.app.design.BcrHeroCourt
import ca.bcr.app.design.BcrSection
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.english
import ca.bcr.app.journal.Forward
import ca.bcr.app.journal.JournalCard
import coil3.compose.AsyncImage
import kotlinx.coroutines.delay

/** Annonces, Journal et accès aux joueurs. Rien d’inventé : sans annonce, trois cartes présentent BCR. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun HomeScreen(
    model: HomeViewModel,
    onEdition: (String) -> Unit,
    onArchive: () -> Unit,
    onPlayers: () -> Unit,
    onWeb: (String) -> Unit,
) {
    val state by model.state.collectAsStateWithLifecycle()
    // Le serveur ne connaît que ces deux langues.
    val locale = if (currentLocale().english) "en" else "fr"
    LifecycleStartEffect(model, locale) {
        model.show(locale)
        onStopOrDispose {}
    }
    LaunchedEffect(state.opening) {
        state.opening?.let {
            model.opened()
            onEdition(it)
        }
    }
    PullToRefreshBox(state.refreshing, model::refresh, Modifier.fillMaxSize()) {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                .padding(start = BcrSpace.Lg, end = BcrSpace.Lg, bottom = BcrSpace.Section),
            verticalArrangement = Arrangement.spacedBy(BcrSpace.Section),
        ) {
            BcrHeading("BCR", Modifier.padding(bottom = 0.dp))
            Carousel(state, model::showPhoto, onWeb)
            JournalCard(state.journal, onEdition, onArchive)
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
    val web: String? = null,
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
    val news = state.announcements.map { Slide(it.title, it.body, it.label, null, false, it.locale, it.photo, it.web) }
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
                    slide, slide.photo?.let { state.photos[it] }, onWeb,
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
private fun Card(slide: Slide, photo: ByteArray?, onWeb: (String) -> Unit, modifier: Modifier) {
    BcrHero(
        modifier.then(
            if (slide.web == null) Modifier.semantics(mergeDescendants = true) {}
            else Modifier.clickable(role = Role.Button) { onWeb(slide.web) },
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
                    maxLines = if (slide.large) Int.MAX_VALUE else if (slide.web == null) 5 else 4,
                    overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyLarge,
                )
            }
            if (slide.web != null) Forward(stringResource(R.string.announcement_more))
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
