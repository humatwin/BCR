package ca.bcr.app.analyst

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.annotation.StringRes
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.design.BcrButton
import ca.bcr.app.design.BcrButtonKind
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrGauge
import ca.bcr.app.design.BcrHero
import ca.bcr.app.design.BcrHeroCourt
import ca.bcr.app.design.BcrLoading
import ca.bcr.app.design.BcrPage
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.currentLocale
import ca.bcr.app.shop.Rights
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

@get:StringRes
private val Trouble.message: Int
    get() = when (this) {
        Trouble.Account -> R.string.analyst_account
        Trouble.Used -> R.string.analyst_used
        Trouble.Unavailable -> R.string.analyst_unavailable
        Trouble.Storage -> R.string.analyst_storage
        Trouble.Unreadable -> R.string.analyst_unreadable
        Trouble.Insufficient -> R.string.analyst_insufficient
        Trouble.ShuttleLost -> R.string.analyst_shuttle_lost
        Trouble.Unsupported -> R.string.analyst_unsupported
    }

/** De la vidéo au rapport. [onReport] reçoit l’identifiant du rapport, ou [AnalystReportViewModel.Sample]. */
@Composable
internal fun AnalystScreen(
    model: AnalystViewModel,
    signedIn: Boolean,
    onSignIn: () -> Unit,
    onShop: () -> Unit,
    onReport: (String) -> Unit,
    onBack: () -> Unit,
) {
    val state by model.state.collectAsStateWithLifecycle()
    val step by model.step.collectAsStateWithLifecycle()
    val trouble by model.trouble.collectAsStateWithLifecycle()
    val opened by model.opened.collectAsStateWithLifecycle()
    val scroll = rememberScrollState()
    LifecycleStartEffect(signedIn) {
        if (signedIn) model.load()
        onStopOrDispose {}
    }
    LaunchedEffect(opened) {
        opened?.let {
            model.shown()
            onReport(it)
        }
    }
    val kind = step::class
    LaunchedEffect(kind, trouble, state.trouble) { scroll.animateScrollTo(0) }
    BcrPage(stringResource(R.string.analyst_title), onBack) {
        Column(
            Modifier.fillMaxSize().verticalScroll(scroll).padding(BcrSpace.Lg),
            verticalArrangement = Arrangement.spacedBy(BcrSpace.Lg),
        ) {
            (trouble ?: state.trouble)?.takeIf { signedIn }?.let { issue ->
                AnalystCard(Modifier.semantics { liveRegion = LiveRegionMode.Polite }) {
                    Text(stringResource(issue.message), color = BcrColors.Accent, style = MaterialTheme.typography.bodyLarge)
                }
            }
            when (val now = step.takeIf { signedIn } ?: Step.Choose) {
                Step.Choose -> Start(state, model, signedIn, onSignIn, onShop, onReport)
                Step.Opening -> Working(stringResource(R.string.analyst_wait), null, model::cancel)
                is Step.Court -> CourtSetup(now, state.rights?.run { unlimited || coach } == true, model)
                is Step.Running -> Running(now.progress, model::cancel)
                is Step.Partial -> Partial(now.report, model)
                Step.Saving -> Working(stringResource(R.string.analyst_saving), 1.0, null)
            }
        }
    }
}

@Composable
private fun Start(
    state: AnalystState,
    model: AnalystViewModel,
    signedIn: Boolean,
    onSignIn: () -> Unit,
    onShop: () -> Unit,
    onReport: (String) -> Unit,
) {
    var removing by remember { mutableStateOf<String?>(null) }
    BcrHero {
        BcrHeroCourt()
        Column(Modifier.padding(BcrSpace.Xl), verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
            Text(
                stringResource(if (signedIn) R.string.analyst_headline else R.string.analyst_guest_headline).uppercase(),
                Modifier.semantics { heading() }, style = MaterialTheme.typography.displayLarge,
            )
            val rights = state.rights
            val detail = when {
                !signedIn -> R.string.analyst_guest_detail
                rights != null && (!rights.free || rights.member) -> R.string.analyst_paid_detail
                else -> R.string.analyst_description
            }
            Text(stringResource(detail), style = MaterialTheme.typography.bodyLarge)
        }
    }
    if (signedIn) Access(state, model, onShop)
    else BcrButton(stringResource(R.string.account_me_signin), onSignIn, kind = BcrButtonKind.Important)
    AnalystCard {
        Row(
            Modifier.fillMaxWidth().clickable(role = Role.Button) { onReport(AnalystReportViewModel.Sample) }.heightIn(min = BcrSpace.Target),
            horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(painterResource(R.drawable.bcr_chart), null, Modifier.size(BcrSpace.Section), BcrColors.Action)
            Column(Modifier.weight(1f)) {
                Text(stringResource(R.string.analyst_sample), style = MaterialTheme.typography.titleMedium)
                BcrCaption(stringResource(R.string.analyst_sample_detail))
            }
            Icon(painterResource(R.drawable.bcr_chevron), null, tint = BcrColors.Soft)
        }
    }
    if (signedIn && state.reports.isNotEmpty()) {
        AnalystHeading(stringResource(R.string.analyst_history))
        for (report in state.reports) Entry(report, onOpen = { onReport(report.id) }) { removing = report.id }
    }
    IconLine(R.drawable.bcr_shield, stringResource(R.string.analyst_privacy))
    removing?.let { id ->
        AlertDialog(
            onDismissRequest = { removing = null },
            text = { Text(stringResource(R.string.analyst_delete_confirm), style = MaterialTheme.typography.bodyLarge) },
            confirmButton = {
                TextButton({ model.remove(id); removing = null }) { Text(stringResource(R.string.analyst_delete), color = BcrColors.Accent) }
            },
            dismissButton = { TextButton({ removing = null }) { Text(stringResource(R.string.analyst_cancel), color = BcrColors.Soft) } },
            containerColor = BcrColors.Chrome,
        )
    }
}

/** Ce que le compte peut utiliser. Aucun prix ni lien d’achat tant que le serveur n’ouvre pas la vente. */
@Composable
private fun Access(state: AnalystState, model: AnalystViewModel, onShop: () -> Unit) {
    val picker = rememberLauncherForActivityResult(PickVisualMedia()) { uri -> uri?.let { model.choose(it.toString()) } }
    val rights = state.rights
    Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
        when {
            state.busy -> BcrLoading()
            state.pending != null -> BcrButton(stringResource(R.string.analyst_recover), model::recover, kind = BcrButtonKind.Important)
            rights == null -> BcrButton(stringResource(R.string.analyst_retry), model::load, kind = BcrButtonKind.Secondary)
            rights.canAnalyze -> {
                Text(balance(rights), style = MaterialTheme.typography.titleMedium)
                BcrButton(
                    stringResource(R.string.analyst_choose), { picker.launch(PickVisualMediaRequest(PickVisualMedia.VideoOnly)) },
                    kind = BcrButtonKind.Important, icon = R.drawable.bcr_camera,
                )
                BcrCaption(stringResource(R.string.analyst_film))
            }
            else -> {
                Text(stringResource(R.string.analyst_used), style = MaterialTheme.typography.titleMedium)
                if (rights.play) BcrButton(stringResource(R.string.shop_title), onShop, kind = BcrButtonKind.Secondary)
            }
        }
    }
}

@Composable
private fun balance(rights: Rights): String = when {
    rights.unlimited -> stringResource(R.string.analyst_unlimited)
    rights.source == "included" -> stringResource(R.string.analyst_active)
    rights.free -> stringResource(R.string.analyst_free)
    else -> stringResource(R.string.analyst_credits, rights.credits)
}

@Composable
private fun Entry(report: AnalystReport, onOpen: () -> Unit, onRemove: () -> Unit) = AnalystCard {
    val locale = currentLocale()
    val date = remember(report.date, locale) {
        Instant.ofEpochMilli(AnalystStore.milliseconds(report.date)).atZone(ZoneId.systemDefault())
            .format(DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT).withLocale(locale))
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f).clickable(role = Role.Button, onClick = onOpen).heightIn(min = BcrSpace.Target), Arrangement.Center) {
            Text(date, style = MaterialTheme.typography.titleMedium)
            BcrCaption(stringResource(if (report.doubles) R.string.analyst_doubles else R.string.analyst_singles) + " · " + clock(report.duration))
        }
        IconButton(onRemove) { Icon(painterResource(R.drawable.bcr_trash), stringResource(R.string.analyst_delete), tint = BcrColors.Soft) }
    }
}

@Composable
private fun Running(progress: Double, onCancel: () -> Unit) {
    val start = remember { System.nanoTime() }
    val spent = (System.nanoTime() - start) / 1e9
    KeepAwake(true)
    // Une estimation trop hâtive serait fausse : la préparation ne suit pas le rythme du reste.
    val left = if (spent > 15 && progress > 0.04) (spent / progress * (1 - progress) / 60).toInt() + 1 else null
    Working(stringResource(R.string.analyst_running), progress, onCancel, left?.let { stringResource(R.string.analyst_time_left, "$it min") })
}

@Composable
private fun Working(title: String, progress: Double?, onCancel: (() -> Unit)?, detail: String? = null) = AnalystCard {
    AnalystHeading(title)
    if (progress == null) BcrLoading() else BcrGauge(progress.toFloat(), BcrColors.Action)
    if (detail != null) BcrCaption(detail)
    BcrCaption(stringResource(R.string.analyst_foreground))
    if (onCancel != null) BcrButton(stringResource(R.string.analyst_cancel), onCancel, kind = BcrButtonKind.Secondary)
}

/** Le résultat est annoncé avant d’utiliser une analyse. */
@Composable
private fun Partial(report: AnalystReport, model: AnalystViewModel) = AnalystCard {
    val review = report.shuttle ?: return@AnalystCard
    AnalystHeading(stringResource(R.string.analyst_preview_title), R.drawable.bcr_alert, BcrColors.Accent)
    Text(stringResource(R.string.analyst_preview_found, review.sequences.size), style = MaterialTheme.typography.titleMedium)
    BcrCaption(stringResource(if (review.limited) R.string.analyst_low_detail else R.string.analyst_preview_detail))
    BcrButton(stringResource(R.string.analyst_preview_open), model::openPartial, kind = BcrButtonKind.Important)
    BcrButton(stringResource(R.string.analyst_preview_adjust), model::adjust, kind = BcrButtonKind.Secondary)
    BcrButton(stringResource(R.string.analyst_cancel), model::cancel, kind = BcrButtonKind.Secondary)
}
