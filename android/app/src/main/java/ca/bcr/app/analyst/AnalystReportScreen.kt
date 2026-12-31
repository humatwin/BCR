package ca.bcr.app.analyst

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import ca.bcr.app.R
import ca.bcr.app.design.BcrButton
import ca.bcr.app.design.BcrButtonKind
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrEmpty
import ca.bcr.app.design.BcrEyebrow
import ca.bcr.app.design.BcrGauge
import ca.bcr.app.design.BcrHero
import ca.bcr.app.design.BcrHeroCourt
import ca.bcr.app.design.BcrLine
import ca.bcr.app.design.BcrLoading
import ca.bcr.app.design.BcrPage
import ca.bcr.app.design.BcrSection
import ca.bcr.app.design.BcrSegmented
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.largeText
import ca.bcr.app.reels.Decoders
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

@Composable
internal fun AnalystReportScreen(model: AnalystReportViewModel, onBack: () -> Unit) {
    val view by model.state.collectAsStateWithLifecycle()
    BcrPage(stringResource(R.string.analyst_report), onBack) {
        val report = view.report
        when {
            report != null -> Report(report, view, model)
            view.missing -> BcrEmpty(
                R.drawable.bcr_chart, stringResource(R.string.analyst_report), stringResource(R.string.analyst_missing), Modifier.padding(BcrSpace.Lg),
            )
            else -> BcrLoading()
        }
    }
}

@Composable
private fun Report(report: AnalystReport, view: AnalystReportViewModel.View, model: AnalystReportViewModel) {
    val player = view.video?.let { rememberPlayer(it) }
    val scroll = rememberScrollState()
    val scope = rememberCoroutineScope()
    // Sur un petit écran ou en grand texte, toute la hauteur va aux statistiques.
    val pinned = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() } >= 600.dp && !largeText()
    val play: ((Double) -> Unit)? = player?.let {
        { time ->
            if (!pinned) scope.launch { scroll.animateScrollTo(0) }
            it.seekTo((max(0.0, time - 1) * 1000).toLong())
            it.play()
        }
    }
    var opponent by rememberSaveable { mutableStateOf(false) }
    Column(Modifier.fillMaxSize()) {
        if (pinned && player != null) AnalystStage(player, report.duration, view.dots, Modifier.padding(horizontal = BcrSpace.Md))
        Column(
            Modifier.weight(1f).verticalScroll(scroll).padding(BcrSpace.Lg), verticalArrangement = Arrangement.spacedBy(BcrSpace.Lg),
        ) {
            if (!pinned && player != null) AnalystStage(player, report.duration, view.dots)
            if (model.sample) IconLine(R.drawable.bcr_info, stringResource(R.string.analyst_sample_note))
            else if (player == null) Reattach(view, model::attach)
            Summary(report, opponent) { opponent = it }
            val review = report.shuttle
            if (review != null) Guide(remember(report, opponent) { profile(report, opponent) })
            val stats = if (opponent) report.opponent ?: report.mine else report.mine
            // Déplacements mesurés de façon fiable pour le côté affiché.
            val moves = review?.limited != true && (!opponent || report.opponent != null)
            AnalystFold(stringResource(R.string.coach_more)) {
                if (review != null) Statistics(report, opponent, play)
                if (moves) Moments(stats, report.doubles, play)
                if (review != null) Rallies(review, opponent, play)
                if (moves) {
                    Heat(stats)
                    Details(stats, report.doubles)
                }
            }
            BcrCaption(stringResource(R.string.analyst_limitations))
        }
    }
}

private fun profile(report: AnalystReport, opponent: Boolean) =
    MatchProfile(report.shuttle!!, opponent, report.doubles, if (opponent) report.opponent else report.mine)

/** Lecteur de la vidéo choisie. Il s’arrête quand l’app passe derrière et disparaît avec l’écran. */
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
@Composable
private fun rememberPlayer(uri: String): ExoPlayer {
    val context = LocalContext.current
    val player = remember(uri) {
        val decoders = Decoders(context.applicationContext)
        ExoPlayer.Builder(context.applicationContext, decoders.renderers)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), true)
            .setHandleAudioBecomingNoisy(true).setSeekParameters(SeekParameters.EXACT)
            .build().apply {
                addListener(object : Player.Listener {
                    override fun onPlayerError(error: PlaybackException) {
                        if (decoders.recovers(error)) prepare()
                    }
                })
                setMediaItem(MediaItem.fromUri(uri))
                prepare()
            }
    }
    DisposableEffect(player) { onDispose { player.release() } }
    LifecycleStartEffect(player) { onStopOrDispose { player.pause() } }
    return player
}

/** Même place que le lecteur : la vidéo suivie est le premier élément du rapport. */
@Composable
private fun Reattach(view: AnalystReportViewModel.View, onAttach: (String) -> Unit) {
    val picker = rememberLauncherForActivityResult(PickVisualMedia()) { uri -> uri?.let { onAttach(it.toString()) } }
    AnalystCard {
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(BcrSpace.Sm), Alignment.CenterHorizontally) {
            Icon(painterResource(R.drawable.bcr_play), null, Modifier.size(28.dp), BcrColors.Accent)
            Text(stringResource(R.string.analyst_replay_title), style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
            BcrButton(
                stringResource(R.string.analyst_replay_choose), { picker.launch(PickVisualMediaRequest(PickVisualMedia.VideoOnly)) },
                kind = BcrButtonKind.Secondary, working = view.attaching,
            )
            Text(
                stringResource(if (view.mismatch) R.string.analyst_replay_mismatch else R.string.analyst_replay_hint),
                Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = if (view.mismatch) BcrColors.Accent else BcrColors.Soft,
                style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center,
            )
        }
    }
}

// Vue d’ensemble

@Composable
private fun Summary(report: AnalystReport, opponent: Boolean, onSide: (Boolean) -> Unit) {
    val locale = currentLocale()
    val stats = if (opponent) report.opponent ?: report.mine else report.mine
    val review = report.shuttle
    Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
        BcrSection(stringResource(R.string.analyst_recap))
        if (report.opponent != null || review != null) BcrSegmented(
            listOf(false to stringResource(R.string.analyst_my_side), true to stringResource(R.string.analyst_other_side)), opponent, onSelect = onSide,
        )
        BcrHero {
            BcrHeroCourt()
            Column(Modifier.padding(BcrSpace.Lg), verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                BcrEyebrow(stringResource(if (review == null) R.string.analyst_estimate else R.string.analyst_shuttle_title), color = Color.White)
                if (review != null) {
                    val counts = remember(review, opponent) { RallyHighlights(review, opponent) }
                    val strokes = review.sequences.sumOf { it.strokes.size }
                    Metrics(
                        Triple(R.string.analyst_recap_rallies_count, "${counts.rallies}", ""),
                        Triple(R.string.analyst_recap_shots, "${counts.shots}", ""),
                        Triple(R.string.analyst_recap_per_rally, if (counts.rallies > 0) decimal(strokes.toDouble() / counts.rallies, locale) else "0", ""),
                    )
                }
                // Caméra basse : la profondeur est trop imprécise pour une distance.
                if (review?.limited != true) {
                    val people = if (report.doubles) 2 else 1
                    Metrics(
                        Triple(if (report.doubles) R.string.analyst_recap_team else R.string.analyst_recap_distance, "${stats.distance.roundToInt()}", "m"),
                        Triple(R.string.analyst_recap_average, decimal(stats.speed / people, locale), "m/s"),
                        if (stats.peak > 0) Triple(R.string.analyst_recap_peak, decimal(stats.peak, locale), "m/s") else null,
                    )
                }
            }
        }
        if (report.doubles) BcrCaption(stringResource(R.string.analyst_team_info))
    }
}

@Composable
private fun Metrics(vararg items: Triple<Int, String, String>?) {
    val shown = items.filterNotNull()
    val one: @Composable (Triple<Int, String, String>, Modifier) -> Unit = { (label, value, unit), modifier ->
        val name = stringResource(label)
        Column(modifier.clearAndSetSemantics { contentDescription = "$name, $value $unit".trim() }) {
            Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(value, Modifier.alignByBaseline(), style = MaterialTheme.typography.displayMedium.copy(fontFeatureSettings = "tnum"), maxLines = 1)
                if (unit.isNotEmpty()) Text(unit, Modifier.alignByBaseline(), style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Bold))
            }
            Text(name, style = MaterialTheme.typography.bodySmall)
        }
    }
    if (largeText()) Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) { shown.forEach { one(it, Modifier.fillMaxWidth()) } }
    else Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) { shown.forEach { one(it, Modifier.weight(1f)) } }
}

// Profil et conseils

@get:StringRes
private val ShotGroup.label: Int
    get() = when (this) {
        ShotGroup.Attack -> R.string.coach_group_attack
        ShotGroup.Net -> R.string.coach_group_net
        ShotGroup.Build -> R.string.coach_group_build
        ShotGroup.Defence -> R.string.coach_group_defence
    }

private val ShotGroup.style: Pair<Int, Int>
    get() = when (this) {
        ShotGroup.Attack -> R.string.coach_style_attack to R.string.coach_style_attack_detail
        ShotGroup.Net -> R.string.coach_style_net to R.string.coach_style_net_detail
        ShotGroup.Build -> R.string.coach_style_build to R.string.coach_style_build_detail
        ShotGroup.Defence -> R.string.coach_style_defence to R.string.coach_style_defence_detail
    }

private val Advice.text: Pair<Int, Int>
    get() = when (this) {
        Advice.LowerLifts -> R.string.coach_advice_lower_lifts to R.string.coach_advice_lower_lifts_drill
        Advice.Attack -> R.string.coach_advice_attack to R.string.coach_advice_attack_drill
        Advice.Vary -> R.string.coach_advice_vary to R.string.coach_advice_vary_drill
        Advice.Net -> R.string.coach_advice_net to R.string.coach_advice_net_drill
        Advice.Rear -> R.string.coach_advice_rear to R.string.coach_advice_rear_drill
        Advice.Front -> R.string.coach_advice_front to R.string.coach_advice_front_drill
        Advice.Rotation -> R.string.coach_advice_rotation to R.string.coach_advice_rotation_drill
        Advice.Defence -> R.string.coach_advice_defence to R.string.coach_advice_defence_drill
        Advice.Start -> R.string.coach_advice_start to R.string.coach_advice_start_drill
        Advice.Finish -> R.string.coach_advice_finish to R.string.coach_advice_finish_drill
        Advice.Split -> R.string.coach_advice_split to R.string.coach_advice_split_drill
    }

/** Le chiffre du match qui justifie le conseil, quand il existe. */
private fun Advice.fact(p: MatchProfile): Pair<Int, Double>? = when (this) {
    Advice.LowerLifts -> R.string.coach_fact_lift to p.share(ShotGroup.Defence)
    Advice.Attack -> R.string.coach_fact_attack to p.share(ShotGroup.Attack)
    Advice.Vary -> R.string.coach_fact_build to p.share(ShotGroup.Build)
    Advice.Net -> R.string.coach_fact_net to p.share(ShotGroup.Net)
    Advice.Rear -> p.rear?.let { R.string.coach_fact_rear to it }
    Advice.Front -> p.front?.let { R.string.coach_fact_front to it }
    Advice.Rotation, Advice.Defence -> p.parallel?.let { R.string.coach_fact_parallel to it }
    // Le rythme des échanges est déjà affiché juste au-dessus.
    Advice.Start, Advice.Finish, Advice.Split -> null
}

@Composable
private fun Guide(profile: MatchProfile) {
    val locale = currentLocale()
    AnalystCard {
        AnalystHeading(stringResource(R.string.coach_title))
        profile.style?.let { group ->
            Point(R.string.coach_style, stringResource(group.style.first), stringResource(group.style.second))
            for (each in ShotGroup.entries) Bar(stringResource(each.label), percent(profile.share(each), locale), profile.share(each))
        }
        if (profile.rallies > 0) {
            val rhythm = when (RallyLength.of(profile.average.roundToInt())) {
                RallyLength.Short -> R.string.coach_rhythm_short
                RallyLength.Medium -> R.string.coach_rhythm_medium
                RallyLength.Long -> R.string.coach_rhythm_long
            }
            Point(R.string.coach_rhythm, stringResource(rhythm), stringResource(R.string.coach_average, decimal(profile.average, locale)))
        }
        if (profile.advice.isNotEmpty()) {
            BcrLine()
            Text(stringResource(R.string.coach_practice), style = MaterialTheme.typography.titleMedium)
            profile.advice.forEachIndexed { i, advice ->
                Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(BcrSpace.Xs)) {
                    val (title, drill) = advice.text
                    Text("${i + 1}. " + stringResource(title), style = MaterialTheme.typography.titleMedium)
                    advice.fact(profile)?.let { (text, value) ->
                        Text(stringResource(text, percent(value, locale)), color = BcrColors.Accent, style = MaterialTheme.typography.bodyLarge)
                    }
                    Text(stringResource(drill), style = MaterialTheme.typography.bodyLarge)
                }
            }
        }
    }
}

@Composable
private fun Point(@StringRes label: Int, title: String, detail: String) =
    Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(BcrSpace.Xs)) {
        Text(stringResource(label), color = BcrColors.Accent, style = MaterialTheme.typography.labelLarge)
        Text(title, style = MaterialTheme.typography.titleMedium)
        Text(detail, style = MaterialTheme.typography.bodyLarge)
    }

@Composable
private fun Bar(label: String, value: String, share: Double) = Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
    AnalystRow(label, value)
    BcrGauge(share.toFloat(), BcrColors.Action)
}

// Détails

@Composable
private fun Statistics(report: AnalystReport, opponent: Boolean, play: ((Double) -> Unit)?) {
    val locale = currentLocale()
    val a = remember(report) { profile(report, false) }
    val b = remember(report) { profile(report, true) }
    val shown = if (opponent) b else a
    AnalystCard {
        AnalystFold(stringResource(R.string.analyst_compare)) {
            Pair(stringResource(R.string.analyst_recap_shots), "${a.shots}", "${b.shots}", opponent)
            if (!shown.limited) {
                for (shot in listOf(Shot.Smash, Shot.Drive, Shot.Clear, Shot.Drop, Shot.Net, Shot.Block, Shot.Lift)) {
                    Pair(stringResource(shot.label), "${a.counts[shot] ?: 0}", "${b.counts[shot] ?: 0}", opponent)
                }
                fun share(p: MatchProfile, group: ShotGroup) = if (p.reliable) percent(p.share(group), locale) else "—"
                for (group in ShotGroup.entries) Pair(stringResource(group.label), share(a, group), share(b, group), opponent)
            }
        }
    }
    AnalystCard {
        AnalystFold(stringResource(R.string.coach_length)) {
            Text(stringResource(R.string.coach_average, decimal(shown.average, locale)), style = MaterialTheme.typography.bodyLarge)
            for ((length, label) in listOf(RallyLength.Short to R.string.coach_short, RallyLength.Medium to R.string.coach_medium, RallyLength.Long to R.string.coach_long)) {
                val count = shown.lengths[length] ?: 0
                Bar(stringResource(label), "$count/${shown.rallies}", count.toDouble() / max(1, shown.rallies))
            }
            shown.longest?.let { Moment(stringResource(R.string.coach_longest, it.strokes.size, clock(it.start)), it.start, play, time = false) }
        }
    }
}

@Composable
private fun Pair(title: String, left: String, right: String, opponent: Boolean) = Column(Modifier.semantics(mergeDescendants = true) {}) {
    Text(title, style = MaterialTheme.typography.bodyLarge)
    Row {
        for ((label, value, active) in listOf(
            Triple(R.string.analyst_my_side, left, !opponent), Triple(R.string.analyst_other_side, right, opponent),
        )) Column(Modifier.weight(1f)) {
            Text(stringResource(label), color = if (active) BcrColors.Accent else BcrColors.Soft, style = MaterialTheme.typography.bodySmall)
            Text(value, color = if (active) BcrColors.Accent else Color.White, style = MaterialTheme.typography.titleMedium)
        }
    }
}

/** Instant à revoir. Sans vidéo, seulement une information. */
@Composable
private fun Moment(label: String, at: Double, play: ((Double) -> Unit)?, detail: String? = null, time: Boolean = true) = Row(
    Modifier.fillMaxWidth().then(if (play != null) Modifier.clickable(role = Role.Button) { play(at) } else Modifier.semantics(mergeDescendants = true) {})
        .heightIn(min = BcrSpace.Target),
    horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
) {
    if (time) Text(clock(at), color = BcrColors.Accent, style = MaterialTheme.typography.labelLarge.copy(fontFeatureSettings = "tnum"))
    Column(Modifier.weight(1f)) {
        Text(label, style = MaterialTheme.typography.bodyLarge)
        if (detail != null) BcrCaption(detail)
    }
    if (play != null) Icon(painterResource(R.drawable.bcr_play), null, Modifier.size(22.dp), BcrColors.Accent)
}

@Composable
private fun Moments(stats: Movement, doubles: Boolean, play: ((Double) -> Unit)?) {
    if (stats.peak <= 0 && stats.reach <= 0) return
    AnalystCard {
        AnalystHeading(stringResource(R.string.analyst_review))
        if (stats.peak > 0) Moment(stringResource(R.string.analyst_peak), stats.peakTime, play)
        if (stats.reach > 0) Moment(stringResource(R.string.analyst_reach), stats.widestTime, play)
        val cue = when {
            doubles && stats.parallel > stats.seconds / 2 -> R.string.analyst_cue_parallel
            doubles -> R.string.analyst_cue_stack
            stats.zones.subList(6, 9).sum() > stats.seconds * 0.4 -> R.string.analyst_cue_back
            stats.zones.subList(0, 3).sum() > stats.seconds * 0.4 -> R.string.analyst_cue_net
            stats.lateral > stats.depth -> R.string.analyst_cue_lateral
            else -> R.string.analyst_cue_depth
        }
        Text(stringResource(cue), style = MaterialTheme.typography.bodyLarge)
    }
}

@Composable
private fun Rallies(review: ShuttleReview, opponent: Boolean, play: ((Double) -> Unit)?) {
    var limit by remember { mutableIntStateOf(10) }
    if (!review.limited) AnalystCard {
        // Répartition calculée sur les frappes reconnues de ce côté.
        val shots = remember(review, opponent) {
            review.sequences.flatMap { it.strokes }.filter { it.mine != opponent && it.shot != Shot.Unknown }.groupingBy { it.shot }.eachCount()
        }
        AnalystHeading(stringResource(R.string.analyst_shuttle_mix))
        val total = shots.values.sum()
        for (shot in Shot.entries) shots[shot]?.let { Bar(stringResource(shot.label), "$it", it.toDouble() / total) }
        if (total == 0) BcrCaption(stringResource(R.string.analyst_shuttle_none))
    }
    AnalystCard {
        AnalystHeading(stringResource(R.string.analyst_shuttle_timeline))
        BcrCaption(stringResource(R.string.analyst_shuttle_help))
        for (rally in review.sequences.take(limit)) {
            BcrLine()
            AnalystFold(clock(rally.start) + " – " + clock(rally.end), pluralStringResource(R.plurals.analyst_strokes, rally.strokes.size, rally.strokes.size)) {
                for (stroke in rally.strokes) {
                    val side = stringResource(if (stroke.mine) R.string.analyst_my_side else R.string.analyst_other_side)
                    // Type inconnu par construction avec une caméra basse : n’afficher que le joueur.
                    if (review.limited && stroke.shot != Shot.Serve) Moment(side, stroke.time, play)
                    else Moment(stringResource(stroke.shot.label), stroke.time, play, side)
                }
                if (play != null) BcrButton(stringResource(R.string.analyst_shuttle_replay), { play(rally.end - 0.75) }, kind = BcrButtonKind.Secondary)
            }
        }
        if (review.sequences.size > limit) BcrButton(stringResource(R.string.analyst_shuttle_more), { limit += 20 }, kind = BcrButtonKind.Secondary)
    }
}

@Composable
private fun Heat(stats: Movement) = AnalystCard {
    val locale = currentLocale()
    fun share(vararg zones: Int) = zones.sumOf { stats.zones[it] } / max(stats.seconds, 0.001)
    AnalystHeading(stringResource(R.string.analyst_heat))
    BcrCaption(stringResource(R.string.analyst_heat_detail))
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(3.dp), Alignment.CenterHorizontally) {
        BcrEyebrow(stringResource(R.string.analyst_net), color = Color.White)
        Box(Modifier.fillMaxWidth().height(3.dp).background(Color.White))
        for (y in 0..2) Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
            for (x in 0..2) {
                val part = share(y * 3 + x)
                val name = stringResource(R.string.analyst_zone, y + 1, x + 1, percent(part, locale))
                Box(
                    Modifier.weight(1f).heightIn(min = 54.dp).background(BcrColors.Pill).background(BcrColors.Action.copy(alpha = min(1.0, part * 3.8).toFloat()))
                        .clearAndSetSemantics { contentDescription = name },
                    contentAlignment = Alignment.Center,
                ) { Text(percent(part, locale), style = MaterialTheme.typography.titleMedium.copy(fontFeatureSettings = "tnum"), maxLines = 1) }
            }
        }
    }
    AnalystRow(stringResource(R.string.analyst_front), percent(share(0, 1, 2), locale))
    AnalystRow(stringResource(R.string.analyst_middle), percent(share(3, 4, 5), locale))
    AnalystRow(stringResource(R.string.analyst_back), percent(share(6, 7, 8), locale))
    BcrLine()
    AnalystRow(stringResource(R.string.analyst_left_share), percent(share(0, 3, 6), locale))
    AnalystRow(stringResource(R.string.analyst_right_share), percent(share(2, 5, 8), locale))
}

@Composable
private fun Details(stats: Movement, doubles: Boolean) = AnalystCard {
    val locale = currentLocale()
    val people = if (doubles) 2 else 1
    fun metres(x: Double) = decimal(x, locale) + " m"
    fun pace(x: Double) = decimal(x, locale) + " m/s"
    AnalystHeading(stringResource(R.string.analyst_pace))
    AnalystRow(stringResource(if (doubles) R.string.analyst_recap_team else R.string.analyst_recap_distance), metres(stats.distance))
    AnalystRow(stringResource(R.string.analyst_average), pace(stats.speed / people))
    if (stats.peak > 0) AnalystRow(stringResource(R.string.analyst_peak), pace(stats.peak))
    AnalystRow(stringResource(R.string.analyst_lateral), metres(stats.lateral))
    AnalystRow(stringResource(R.string.analyst_depth), metres(stats.depth))
    stats.fastShare?.let {
        AnalystRow(stringResource(R.string.analyst_fast), percent(it, locale))
        AnalystRow(stringResource(R.string.analyst_bursts), "${stats.fastRuns}")
        BcrCaption(stringResource(R.string.analyst_fast_info))
    }
    val rest = stats.seconds - stats.firstTime
    if (min(stats.firstTime, rest) >= 2) {
        AnalystRow(stringResource(R.string.analyst_first), pace(stats.firstDistance / stats.firstTime / people))
        AnalystRow(stringResource(R.string.analyst_second), pace((stats.distance - stats.firstDistance) / rest / people))
    }
    BcrLine()
    if (doubles) {
        AnalystHeading(stringResource(R.string.analyst_formation))
        val seconds = max(stats.seconds, 0.001)
        AnalystRow(stringResource(R.string.analyst_spacing), metres(stats.spacing / seconds))
        AnalystRow(stringResource(R.string.analyst_parallel), percent(stats.parallel / seconds, locale))
        AnalystRow(stringResource(R.string.analyst_stack), percent(1 - stats.parallel / seconds, locale))
    } else {
        AnalystHeading(stringResource(R.string.analyst_footwork))
        AnalystRow(stringResource(R.string.analyst_net_visits), "${stats.netVisits}")
        AnalystRow(stringResource(R.string.analyst_rear_visits), "${stats.rearVisits}")
        AnalystRow(stringResource(R.string.analyst_reach), metres(stats.reach))
        AnalystRow(stringResource(R.string.analyst_returns), "${stats.recoveries.size}")
        stats.medianReturn?.let { AnalystRow(stringResource(R.string.analyst_median), decimal(it, locale) + " s") }
        BcrCaption(stringResource(R.string.analyst_return_info))
    }
}
