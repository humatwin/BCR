package ca.bcr.app.players

import android.view.HapticFeedbackConstants
import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.design.BcrAvatar
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrDivisionMark
import ca.bcr.app.design.BcrFailure
import ca.bcr.app.design.BcrGauge
import ca.bcr.app.design.BcrLine
import ca.bcr.app.design.BcrLoading
import ca.bcr.app.design.BcrPage
import ca.bcr.app.design.BcrSection
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.Format
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.divisionColor
import ca.bcr.app.design.elite
import ca.bcr.app.design.english
import ca.bcr.app.design.largeText
import ca.bcr.app.design.rememberMail
import ca.bcr.app.design.spoken
import ca.bcr.app.people.Star
import ca.bcr.app.people.Stars
import ca.bcr.app.welcome.text
import kotlinx.coroutines.launch

/** Ce qu’une fiche peut ouvrir. */
internal class PlayerLinks(
    val onDuel: (opponent: String) -> Unit,
    val onEdition: (month: String) -> Unit,
    val onClaim: () -> Unit,
    val onPhoto: (String) -> Unit,
)

@get:DrawableRes
private val Tab.icon: Int
    get() = when (this) {
        Tab.Photos -> R.drawable.bcr_grid
        Tab.Progress -> R.drawable.bcr_trend
        Tab.Matches -> R.drawable.bcr_clock
        Tab.HeadToHead -> R.drawable.bcr_people
        Tab.Ranks -> R.drawable.bcr_chart
    }

@get:StringRes
private val Tab.title: Int
    get() = when (this) {
        Tab.Photos -> R.string.photos_title
        Tab.Progress -> R.string.progress_tab
        Tab.Matches -> R.string.timeline_tab
        Tab.HeadToHead -> R.string.h2h_tab
        Tab.Ranks -> R.string.position_title
    }

/** Rang de la barre d’onglets dans la liste : en-tête, badges, division, association, onglets. */
private const val TabsAt = 4

/**
 * Fiche publique. [claim] propose l’association seulement quand elle est possible.
 */
@Composable
internal fun PlayerScreen(
    model: PlayerViewModel,
    stars: Stars,
    own: Boolean,
    claim: Boolean,
    links: PlayerLinks,
    share: @Composable () -> Unit,
    onBack: () -> Unit,
) {
    val state by model.state.collectAsStateWithLifecycle()
    BcrPage(stringResource(R.string.player_screen), onBack, { state.profile?.let { Star(it.person, stars); share() } }) {
        PlayerContent(model, own, claim, links)
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
internal fun PlayerContent(
    model: PlayerViewModel,
    own: Boolean,
    claim: Boolean,
    links: PlayerLinks,
    onRefresh: () -> Unit = {},
    avatar: (@Composable () -> Unit)? = null,
) {
    val state by model.state.collectAsStateWithLifecycle()
    val photos by model.photos.collectAsStateWithLifecycle()
    val opponents by model.opponents.collectAsStateWithLifecycle()
    // Les photos d’abord : c’est ce qu’on regarde en premier sur une fiche.
    var tab by rememberSaveable { mutableStateOf(Tab.Photos) }
    val list = rememberLazyListState()
    val scope = rememberCoroutineScope()
    val view = LocalView.current
    val mail = rememberMail()
    val subject = stringResource(R.string.report_player_subject)
    LaunchedEffect(model, tab) { model.open(tab) }
    PullToRefreshBox(
        state.refreshing,
        {
            onRefresh()
            model.load()
        },
        Modifier.fillMaxSize(),
    ) {
        LazyColumn(
            Modifier.fillMaxSize(), list,
            contentPadding = PaddingValues(start = BcrSpace.Lg, end = BcrSpace.Lg, bottom = BcrSpace.Section),
        ) {
            val profile = state.profile
            val failure = state.failure
            if (profile == null) {
                item("state") {
                    if (failure == null) BcrLoading(Modifier.padding(top = 80.dp))
                    else BcrFailure(failure.text(), Modifier.padding(top = BcrSpace.Lg), model::load)
                }
                return@LazyColumn
            }
            item("header") { Header(profile, state, avatar, model::choose) }
            item("badges") { Badges(state.badges, links.onEdition) }
            item("division") {
                if (tab != Tab.Ranks) DivisionSummary(state.pool, profile.rating(state.pool), Modifier.padding(top = BcrSpace.Lg))
            }
            item("claim") { if (claim) ClaimButton(links.onClaim) }
            stickyHeader("tabs") {
                Tabs(tab) { next ->
                    view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                    tab = next
                    // Le nouvel onglet se lit depuis son début, sous la barre restée en haut.
                    if (list.firstVisibleItemIndex > TabsAt) scope.launch { list.scrollToItem(TabsAt) }
                }
            }
            when (tab) {
                Tab.Photos -> photos(photos, model, links.onPhoto)
                Tab.Progress -> progress(state, own, model)
                Tab.Matches -> matches(state, model)
                Tab.HeadToHead -> opponents(opponents, model, links.onDuel)
                Tab.Ranks -> ranks(profile)
            }
            if (!own) {
                item("report") {
                    // Photo de profil, « À propos » et photos viennent des utilisateurs.
                    Row(
                        Modifier.fillMaxWidth().padding(top = BcrSpace.Lg).clip(MaterialTheme.shapes.small)
                            .clickable(role = Role.Button) { mail(subject, "BCR: ${profile.id}") }
                            .heightIn(min = BcrSpace.Target),
                        Arrangement.spacedBy(BcrSpace.Sm, Alignment.CenterHorizontally), Alignment.CenterVertically,
                    ) {
                        Icon(painterResource(R.drawable.bcr_flag), null, Modifier.size(16.dp), BcrColors.Soft)
                        BcrCaption(stringResource(R.string.report_player))
                    }
                }
            }
        }
    }
}

// En-tête

@Composable
private fun Header(profile: Profile, state: PlayerState, avatar: (@Composable () -> Unit)?, onPool: (Pool) -> Unit) {
    val photo = avatar ?: { BcrAvatar(84.dp, profile.id) }
    Column(Modifier.fillMaxWidth().padding(top = BcrSpace.Lg), verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
        val ratings: @Composable (Modifier) -> Unit = { modifier ->
            Row(modifier.selectableGroup()) {
                Pool.entries.forEach { pool ->
                    RatingChoice(pool, profile.rating(pool), pool == state.pool, Modifier.weight(1f)) { onPool(pool) }
                }
            }
        }
        if (largeText()) {
            photo()
            ratings(Modifier.fillMaxWidth())
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Xl), verticalAlignment = Alignment.CenterVertically) {
                photo()
                ratings(Modifier.weight(1f))
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            val spoken = spoken(profile.name, profile.id)
            Text(
                profile.name, Modifier.clearAndSetSemantics { contentDescription = spoken; heading() },
                style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold).elite(profile.id),
            )
            if (profile.amateur) BcrCaption(stringResource(R.string.player_amateur))
            val declared = profile.declared
            declared.place?.let { Text(it, color = BcrColors.Soft, style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Normal)) }
            state.season?.rate?.let { rate ->
                val full = stringResource(R.string.season_rate, rate, state.season.year)
                Text(
                    stringResource(R.string.player_winrate, rate), Modifier.clearAndSetSemantics { contentDescription = full },
                    style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Bold),
                )
            }
            declared.bio?.let {
                Text(
                    it, Modifier.padding(top = BcrSpace.Xs), color = Color.White.copy(alpha = 0.9f),
                    style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Normal, lineHeight = 20.sp),
                )
            }
        }
    }
}

/** Une cote à toucher. Sans cote, un tiret et jamais une valeur par défaut. Provisoire, en gris. */
@Composable
private fun RatingChoice(pool: Pool, rating: PlayerRating?, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val locale = currentLocale()
    val name = stringResource(pool.title)
    val value = rating?.let { Format.whole(it.rating, locale) }
    val rank = when {
        rating == null -> stringResource(R.string.rating_none)
        rating.division != null -> stringResource(R.string.division_a11y, rating.division.name.text(locale.english))
        rating.provisional -> stringResource(R.string.rating_provisional)
        else -> null
    }
    val spoken = listOfNotNull(name, value, rank).joinToString(", ")
    Column(
        modifier.clip(MaterialTheme.shapes.small).selectable(selected, role = Role.RadioButton, onClick = onClick)
            .heightIn(min = BcrSpace.Target).padding(vertical = BcrSpace.Xs)
            .clearAndSetSemantics { contentDescription = spoken },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(3.dp, Alignment.CenterVertically),
    ) {
        BasicText(
            value ?: "—", maxLines = 1, softWrap = false,
            style = MaterialTheme.typography.headlineSmall.copy(
                fontWeight = FontWeight.Bold, fontFeatureSettings = "tnum",
                color = if (rating != null && !rating.provisional) Color.White else BcrColors.Soft,
            ),
            autoSize = TextAutoSize.StepBased(10.sp, MaterialTheme.typography.headlineSmall.fontSize, 1.sp),
        )
        Row(horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically) {
            rating?.division?.let { BcrDivisionMark(it, 9.dp) }
            Text(name, style = MaterialTheme.typography.bodySmall, maxLines = 1, softWrap = false)
        }
        Spacer(Modifier.size(18.dp, 2.dp).background(if (selected) Color.White else Color.Transparent, CircleShape))
    }
}

@Composable
private fun Badges(badges: List<Appearance>, onEdition: (String) -> Unit) {
    if (badges.isEmpty()) return
    val english = currentLocale().english
    Row(
        Modifier.fillMaxWidth().padding(top = BcrSpace.Md).horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
    ) {
        badges.forEach { badge ->
            Box(
                Modifier.clip(CircleShape).clickable(role = Role.Button) { onEdition(badge.month) }.heightIn(min = BcrSpace.Target),
                contentAlignment = Alignment.Center,
            ) {
                Row(
                    Modifier.background(BcrColors.Hero, CircleShape).padding(horizontal = BcrSpace.Md, vertical = BcrSpace.Sm),
                    horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(painterResource(if (badge.cover == true) R.drawable.bcr_star_fill else R.drawable.bcr_news), null, Modifier.size(16.dp))
                    Text(badge.badge.text(english), style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Bold))
                }
            }
        }
    }
}

@Composable
private fun ClaimButton(onClaim: () -> Unit) {
    val spoken = stringResource(R.string.player_claim)
    val shape = MaterialTheme.shapes.small
    Box(
        Modifier.fillMaxWidth().padding(top = BcrSpace.Lg).clip(shape).background(BcrColors.Pill)
            .clickable(onClickLabel = spoken, role = Role.Button, onClick = onClaim).heightIn(min = BcrSpace.Target),
        contentAlignment = Alignment.Center,
    ) { Text(stringResource(R.string.player_claim_short), style = MaterialTheme.typography.labelLarge) }
}

/** Division et prochain palier. Tous les chiffres viennent du serveur. */
@Composable
internal fun DivisionSummary(pool: Pool, rating: PlayerRating?, modifier: Modifier = Modifier) {
    val english = currentLocale().english
    val name = stringResource(pool.title)
    val soft = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Normal)
    val strong = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Bold)
    Column(
        modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
    ) {
        val division = rating?.division
        when {
            rating == null -> Text(stringResource(R.string.division_none, name), color = BcrColors.Soft, style = soft)
            division != null -> {
                Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically) {
                    DivisionLabel(division.tier, division.name.text(english), strong)
                    Text(name, Modifier.weight(1f), color = BcrColors.Soft, style = soft)
                    rating.uncertainty?.let {
                        val points = Math.round(it).toInt()
                        val spoken = stringResource(R.string.rating_uncertainty, points)
                        BcrCaption("± $points", Modifier.clearAndSetSemantics { contentDescription = spoken })
                    }
                }
                BcrGauge(division.progress, divisionColor(division.next?.tier ?: division.tier))
                BcrCaption(
                    division.next?.let { stringResource(R.string.division_next, it.name.text(english), it.points) }
                        ?: stringResource(R.string.division_top),
                )
            }
            rating.missing > 0 -> {
                Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                    Text(stringResource(R.string.rating_provisional), style = strong)
                    Text(name, color = BcrColors.Soft, style = soft)
                }
                BcrGauge(rating.matches.toFloat() / (rating.matches + rating.missing), BcrColors.Soft)
                BcrCaption(pluralStringResource(R.plurals.division_first, rating.missing, rating.missing))
            }
            // Assez de matchs, mais la division n’est pas encore calculée.
            else -> Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                Text(name, style = soft)
                Text(stringResource(R.string.position_pending), color = BcrColors.Soft, style = soft)
            }
        }
    }
}

/** Écusson et nom du palier. Le nom suffit au lecteur d’écran. */
@Composable
internal fun DivisionLabel(tier: Int, name: String, style: TextStyle) {
    Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(painterResource(R.drawable.bcr_shield), null, Modifier.size(13.dp), divisionColor(tier))
        Text(name, style = style)
    }
}

/** Cinq onglets, icône et mot. La barre reste en haut pendant le défilement. En grand texte, elle glisse. */
@Composable
private fun Tabs(selected: Tab, onTab: (Tab) -> Unit) {
    val large = largeText()
    Column(Modifier.fillMaxWidth().background(Color.Black).padding(top = BcrSpace.Lg)) {
        Row(if (large) Modifier.horizontalScroll(rememberScrollState()).selectableGroup() else Modifier.selectableGroup()) {
            Tab.entries.forEach { tab ->
                val active = tab == selected
                val color = if (active) Color.White else BcrColors.Soft
                Column(
                    (if (large) Modifier.width(IntrinsicSize.Max) else Modifier.weight(1f))
                        .selectable(active, role = Role.Tab) { if (!active) onTab(tab) }.heightIn(min = 50.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(3.dp, Alignment.CenterVertically),
                ) {
                    Icon(painterResource(tab.icon), null, Modifier.size(20.dp), color)
                    BasicText(
                        stringResource(tab.title), Modifier.padding(horizontal = if (large) BcrSpace.Md else 0.dp),
                        maxLines = 1, softWrap = false,
                        style = MaterialTheme.typography.labelSmall.copy(
                            color = color, textAlign = TextAlign.Center,
                            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                        ),
                        autoSize = if (large) null else TextAutoSize.StepBased(7.sp, MaterialTheme.typography.labelSmall.fontSize, 0.5.sp),
                    )
                    Spacer(Modifier.fillMaxWidth().height(2.dp).background(if (active) Color.White else Color.Transparent))
                }
            }
        }
        BcrLine()
        Spacer(Modifier.height(BcrSpace.Lg))
    }
}

private fun LazyListScope.ranks(profile: Profile) {
    item("ranks") { BcrSection(stringResource(R.string.player_ranks), Modifier.padding(bottom = BcrSpace.Md)) }
    items(Pool.entries, { it.code }) { pool ->
        DivisionSummary(
            pool, profile.rating(pool),
            Modifier.padding(bottom = BcrSpace.Md).background(BcrColors.Raised, MaterialTheme.shapes.medium).padding(BcrSpace.Lg),
        )
    }
}
