package ca.bcr.app.shop

import android.content.Context
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.design.BcrButton
import ca.bcr.app.design.BcrButtonKind
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrCard
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrFailure
import ca.bcr.app.design.BcrLoading
import ca.bcr.app.design.BcrPage
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.Format
import ca.bcr.app.design.openWeb
import ca.bcr.app.settings.Privacy
import ca.bcr.app.welcome.text
import java.time.Instant
import java.time.ZoneId

/** Page de Google qui arrête, reprend ou règle un abonnement. */
internal fun manageSubscriptions(context: Context) =
    openWeb(context, "https://play.google.com/store/account/subscriptions?package=${context.packageName}")

/** Droits du compte et achats Google Play. Absent tant que le serveur n’ouvre pas la vente. */
@Composable
internal fun ShopScreen(shop: Shop, onBack: () -> Unit) {
    val state by shop.state.collectAsStateWithLifecycle()
    val activity = LocalActivity.current
    val context = LocalContext.current
    val scroll = rememberScrollState()
    LaunchedEffect(shop) { shop.load() }
    // Le résultat s’affiche en haut, le bouton touché est souvent plus bas.
    LaunchedEffect(state.thanks, state.pending, state.error) {
        if (state.thanks || state.pending || state.error != null) scroll.animateScrollTo(0)
    }
    BcrPage(stringResource(R.string.shop_title), onBack) {
        Column(
            Modifier.fillMaxSize().verticalScroll(scroll).padding(BcrSpace.Lg),
            verticalArrangement = Arrangement.spacedBy(BcrSpace.Lg),
        ) {
            val rights = state.rights
            state.error?.let { BcrFailure(it.text(), onRetry = shop::load) }
            if (state.thanks) Notice(R.string.shop_thanks, BcrColors.Gain)
            if (state.pending) Notice(R.string.shop_pending)
            if (state.suspended) Notice(R.string.shop_suspended)
            if (rights == null) {
                if (state.error == null) BcrLoading()
                return@Column
            }
            Balance(rights)
            val offers = state.offers.filter { state.sells(it.product) }
            for (offer in offers) OfferCard(offer, state.busy) { activity?.let { shop.buy(it, offer.product) } }
            if (offers.isEmpty() && state.loading) BcrLoading()
            if (offers.isEmpty() && !state.busy && state.error == null && Product.entries.any(state::sells)) BcrCaption(stringResource(R.string.shop_empty))
            if (offers.any { it.product.subscription }) BcrCaption(stringResource(R.string.shop_renewal))
            Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                if (rights.playMember || state.suspended) Secondary(R.string.shop_manage) { manageSubscriptions(context) }
                Secondary(R.string.shop_restore, enabled = !state.busy, onClick = shop::load)
                Secondary(R.string.account_settings_privacy) { openWeb(context, Privacy) }
            }
        }
    }
}

@Composable
private fun Secondary(label: Int, enabled: Boolean = true, onClick: () -> Unit) =
    BcrButton(stringResource(label), onClick, Modifier.fillMaxWidth(), BcrButtonKind.Secondary, enabled)

/** Lu à voix haute dès qu’il apparaît : la fenêtre de Google vient de se fermer. */
@Composable
private fun Notice(text: Int, color: Color = Color.White) = Text(
    stringResource(text), Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = color, style = MaterialTheme.typography.bodyLarge,
)

/** Ce que le compte peut encore utiliser, selon le serveur. */
@Composable
private fun Balance(rights: Rights) = Card {
    val locale = LocalConfiguration.current.locales[0]
    if (rights.member) {
        Text(
            stringResource(if (rights.coach) R.string.shop_coach else R.string.shop_monthly), Modifier.semantics { heading() },
            color = BcrColors.Gain, style = MaterialTheme.typography.headlineSmall,
        )
    }
    val left = (if (rights.member) rights.remaining else 0) + rights.credits
    Text(
        when {
            rights.unlimited || rights.coach -> stringResource(R.string.shop_unlimited)
            left > 0 -> pluralStringResource(R.plurals.shop_left, left, left)
            rights.free -> stringResource(R.string.shop_free)
            else -> stringResource(R.string.shop_none)
        },
        style = MaterialTheme.typography.titleMedium,
    )
    if (rights.member) {
        if (!rights.coach) BcrCaption(stringResource(R.string.shop_reset))
        rights.expires?.let {
            val day = Instant.ofEpochMilli(it).atZone(ZoneId.systemDefault()).toLocalDate().toString()
            BcrCaption(stringResource(R.string.shop_valid, Format.day(day, locale)))
        }
        if (!rights.playMember) BcrCaption(stringResource(R.string.shop_elsewhere))
    }
}

@Composable
private fun OfferCard(offer: Offer, busy: Boolean, onBuy: () -> Unit) = Card {
    val (title, detail, count) = when (offer.product) {
        Product.Monthly -> Triple(R.string.shop_monthly, R.string.shop_monthly_detail, R.string.shop_monthly_count)
        Product.Coach -> Triple(R.string.shop_coach, R.string.shop_coach_detail, R.string.shop_coach_count)
        Product.Single -> Triple(R.string.shop_single, R.string.shop_single_detail, R.string.shop_single_count)
    }
    Text(stringResource(title), Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineSmall)
    Text(stringResource(detail), color = BcrColors.Soft, style = MaterialTheme.typography.bodyLarge)
    Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically) {
        Icon(painterResource(R.drawable.bcr_check), null, Modifier.size(20.dp), BcrColors.Gain)
        Text(stringResource(count), style = MaterialTheme.typography.bodyLarge)
    }
    BcrButton(
        stringResource(if (offer.product.subscription) R.string.shop_subscribe else R.string.shop_buy, offer.price),
        onBuy, Modifier.fillMaxWidth(), BcrButtonKind.Important, enabled = !busy,
    )
}

@Composable
private fun Card(content: @Composable ColumnScope.() -> Unit) = BcrCard(Modifier.fillMaxWidth()) {
    Column(Modifier.padding(BcrSpace.Xl), verticalArrangement = Arrangement.spacedBy(BcrSpace.Md), content = content)
}
