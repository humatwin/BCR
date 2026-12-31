package ca.bcr.app.analyst

import androidx.compose.animation.core.withInfiniteAnimationFrameNanos
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.video.VideoFrameMetadataListener
import androidx.media3.ui.compose.PlayerSurface
import androidx.media3.ui.compose.SURFACE_TYPE_TEXTURE_VIEW
import androidx.media3.ui.compose.modifiers.resizeWithContentScale
import androidx.media3.ui.compose.state.rememberPresentationState
import ca.bcr.app.R
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrMenu
import ca.bcr.app.design.BcrOverlay
import ca.bcr.app.design.BcrRound
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.currentLocale
import kotlinx.coroutines.delay

/** Points à tracer à l’instant [time], du plus récent au plus ancien. Vide si le volant n’est plus suivi. */
internal fun trail(dots: List<ShuttleDot>, time: Double): List<ShuttleDot> {
    var low = 0
    var high = dots.size
    while (low < high) {
        val mid = (low + high) / 2
        if (dots[mid].time <= time + 0.015) low = mid + 1 else high = mid
    }
    val shown = ArrayList<ShuttleDot>()
    var next = time
    for (i in low - 1 downTo 0) {
        val dot = dots[i]
        if (next - dot.time > 0.075 || time - dot.time > 0.22) break
        shown += dot
        next = dot.time
    }
    return shown
}

/**
 * Instant de l’image vraiment affichée. La position du lecteur suit le son : en lecture, elle s’écarte de
 * l’image de quelques dizaines de millisecondes, assez pour décaler le tracé d’un volant rapide.
 */
internal class ShownFrame {
    private val coming = ArrayDeque<Pair<Long, Double>>()
    private var time = 0.0

    /** Le lecteur annonce une image, montrée à partir de [release], en nanosecondes. */
    @Synchronized fun announce(release: Long, seconds: Double) {
        coming.addLast(release to seconds)
        if (coming.size > 120) coming.removeFirst()
    }

    /** En secondes, dans la vidéo. */
    @Synchronized fun at(now: Long): Double {
        while (coming.isNotEmpty() && coming.first().first <= now) time = coming.removeFirst().second
        return time
    }
}

/** Lecteur du rapport, avec le volant suivi. Un seul lecteur sert aussi au plein écran. */
@androidx.annotation.OptIn(UnstableApi::class)
@Composable
internal fun AnalystStage(player: ExoPlayer, duration: Double, dots: List<ShuttleDot>, modifier: Modifier = Modifier) {
    var shown by remember { mutableStateOf(true) }
    var full by remember { mutableStateOf(false) }
    val track = if (shown) dots else emptyList()
    // Gardé en passant au plein écran, où aucune image nouvelle n’arrive si la vidéo est en pause.
    val frame = remember(player) { ShownFrame() }
    DisposableEffect(player) {
        val listener = VideoFrameMetadataListener { time, release, _, _ -> frame.announce(release, time / 1e6) }
        player.setVideoFrameMetadataListener(listener)
        onDispose { player.clearVideoFrameMetadataListener(listener) }
    }
    Column(modifier.clip(MaterialTheme.shapes.medium).background(BcrColors.Raised)) {
        Box(Modifier.fillMaxWidth().aspectRatio(16f / 9).background(Color.Black)) {
            if (!full) Replay(player, frame, duration, track, false) { full = true }
        }
        Row(Modifier.padding(horizontal = BcrSpace.Md), verticalAlignment = Alignment.CenterVertically) {
            Tools(player)
            Spacer(Modifier.weight(1f))
            if (dots.isNotEmpty()) {
                val name = stringResource(R.string.analyst_shuttle_trail)
                Row(
                    Modifier.toggleable(shown, role = Role.Switch) { shown = it }.heightIn(min = BcrSpace.Target).semantics { contentDescription = name },
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
                ) {
                    BcrCaption(stringResource(R.string.analyst_replay_trail), Modifier.clearAndSetSemantics {})
                    Switch(shown, null, colors = SwitchDefaults.colors(checkedTrackColor = BcrColors.Action, checkedThumbColor = Color.White))
                }
            }
        }
    }
    if (full) BcrOverlay({ full = false }, inset = false) { Replay(player, frame, duration, track, true) { full = false } }
}

@androidx.annotation.OptIn(UnstableApi::class)
@Composable
private fun Replay(player: Player, frame: ShownFrame, duration: Double, dots: List<ShuttleDot>, full: Boolean, onResize: () -> Unit) {
    var position by remember { mutableDoubleStateOf(player.currentPosition / 1000.0) }
    var drawn by remember { mutableDoubleStateOf(frame.at(System.nanoTime())) }
    var playing by remember { mutableStateOf(player.isPlaying) }
    var failed by remember { mutableStateOf(false) }
    var scrubbing by remember { mutableStateOf(false) }
    var resume by remember { mutableStateOf(false) }
    var controls by remember { mutableStateOf(true) }
    var touch by remember { mutableIntStateOf(0) }
    // Commandes masquées, seul le tracé se redessine à chaque image.
    val ended by remember(duration) { derivedStateOf { position >= duration - 0.04 } }
    fun seek(to: Double) {
        position = to.coerceIn(0.0, duration)
        touch++
        player.seekTo((position * 1000).toLong())
    }
    KeepAwake(playing)
    LaunchedEffect(player) {
        while (true) {
            val active = player.playWhenReady && player.playbackState != Player.STATE_ENDED && player.playbackState != Player.STATE_IDLE
            if (active != playing) {
                playing = active
                controls = true
                touch++
            }
            if (!scrubbing) position = (player.currentPosition / 1000.0).coerceIn(0.0, duration)
            failed = player.playerError != null
            // Le tracé suit chaque image ; à l’arrêt, quelques lectures par seconde suffisent.
            if (active) withInfiniteAnimationFrameNanos { drawn = frame.at(it) }
            else {
                drawn = frame.at(System.nanoTime())
                delay(200)
            }
        }
    }
    LaunchedEffect(touch, playing, scrubbing) {
        if (!playing || !controls || scrubbing) return@LaunchedEffect
        delay(3_000)
        controls = false
    }
    Box(Modifier.fillMaxSize().clipToBounds().background(Color.Black)) {
        val picture = rememberPresentationState(player)
        val size = Modifier.align(Alignment.Center).resizeWithContentScale(ContentScale.Fit, picture.videoSizeDp)
        PlayerSurface(player, size, SURFACE_TYPE_TEXTURE_VIEW)
        if (dots.isNotEmpty() && picture.videoSizeDp != null) Canvas(size.fillMaxSize().testTag("trace")) {
            val points = trail(dots, drawn).map { androidx.compose.ui.geometry.Offset((it.image.x * this.size.width).toFloat(), (it.image.y * this.size.height).toFloat()) }
            val head = points.firstOrNull() ?: return@Canvas
            val path = Path().apply {
                moveTo(head.x, head.y)
                points.drop(1).forEach { lineTo(it.x, it.y) }
            }
            drawPath(path, BcrColors.Accent, style = Stroke(2.dp.toPx()))
            drawCircle(Color.White, 6.dp.toPx(), head, style = Stroke(2.dp.toPx()))
        }
        Spacer(
            Modifier.fillMaxSize().clickable(remember { MutableInteractionSource() }, indication = null) { controls = !controls; touch++ }.clearAndSetSemantics {},
        )
        if (failed) {
            Text(stringResource(R.string.analyst_replay_failed), Modifier.align(Alignment.Center).padding(BcrSpace.Lg), style = MaterialTheme.typography.bodyLarge)
        } else if (controls || !playing || scrubbing) {
            Row(
                Modifier.align(Alignment.Center), horizontalArrangement = Arrangement.spacedBy(BcrSpace.Xl), verticalAlignment = Alignment.CenterVertically,
            ) {
                Jump("−5", stringResource(R.string.analyst_replay_back)) { seek(position - 5) }
                val name = stringResource(if (playing) R.string.analyst_replay_pause else if (ended) R.string.analyst_replay_restart else R.string.analyst_replay_play)
                Box(
                    Modifier.size(58.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.68f)).clickable(role = Role.Button) {
                        if (playing) player.pause() else {
                            if (ended) seek(0.0)
                            player.play()
                        }
                        touch++
                    }.semantics { contentDescription = name },
                    contentAlignment = Alignment.Center,
                ) { Icon(painterResource(if (playing) R.drawable.bcr_pause else R.drawable.bcr_play), null, Modifier.size(28.dp)) }
                Jump("+5", stringResource(R.string.analyst_replay_ahead)) { seek(position + 5) }
            }
            Row(
                Modifier.align(Alignment.BottomCenter).fillMaxWidth()
                    .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.84f))))
                    .then(if (full) Modifier.safeDrawingPadding() else Modifier).padding(horizontal = BcrSpace.Md),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
            ) {
                BcrCaption(clock(position))
                AnalystSlider(
                    position, duration, stringResource(R.string.analyst_seek), Modifier.weight(1f),
                    onDone = {
                        scrubbing = false
                        if (resume && !ended) player.play()
                    },
                ) {
                    if (!scrubbing) {
                        resume = playing
                        player.pause()
                        scrubbing = true
                    }
                    seek(it)
                }
                BcrCaption(clock(duration))
                if (!full) BcrRound(R.drawable.bcr_full, stringResource(R.string.analyst_replay_expand), onClick = onResize)
            }
        }
        if (full) Row(Modifier.fillMaxWidth().safeDrawingPadding().padding(BcrSpace.Sm), verticalAlignment = Alignment.CenterVertically) {
            if (controls || !playing) Tools(player)
            Spacer(Modifier.weight(1f))
            BcrRound(R.drawable.bcr_close, stringResource(R.string.analyst_replay_collapse), onClick = onResize)
        }
    }
}

@Composable
private fun Jump(label: String, name: String, onClick: () -> Unit) = Box(
    Modifier.size(BcrSpace.Target).clip(CircleShape).background(Color.Black.copy(alpha = 0.54f)).clickable(role = Role.Button, onClick = onClick)
        .clearAndSetSemantics {
            contentDescription = name
            this.role = Role.Button
            onClick(null) { onClick(); true }
        },
    contentAlignment = Alignment.Center,
) { Text(label, style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold)) }

/** Son et vitesse, portés par le lecteur : ils restent au passage en plein écran. */
@Composable
private fun Tools(player: Player) {
    val locale = currentLocale()
    var muted by remember { mutableStateOf(player.volume == 0f) }
    var speed by remember { mutableFloatStateOf(player.playbackParameters.speed) }
    fun name(value: Float) = java.text.NumberFormat.getInstance(locale).format(value) + "×"
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier.size(BcrSpace.Target).clip(CircleShape).clickable(role = Role.Button) {
                muted = !muted
                player.volume = if (muted) 0f else 1f
            },
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                painterResource(if (muted) R.drawable.bcr_sound_off else R.drawable.bcr_sound),
                stringResource(if (muted) R.string.analyst_replay_unmute else R.string.analyst_replay_mute), Modifier.size(22.dp),
            )
        }
        val label = stringResource(R.string.analyst_replay_speed)
        BcrMenu(listOf(0.25f, 0.5f, 0.75f, 1f, 1.5f, 2f).map { it to name(it) }, speed, { speed = it; player.setPlaybackSpeed(it) }) { open ->
            Box(
                Modifier.size(BcrSpace.Target).clip(CircleShape).clickable(role = Role.DropdownList, onClick = open)
                    .semantics { contentDescription = label; stateDescription = name(speed) },
                contentAlignment = Alignment.Center,
            ) { Text(name(speed), Modifier.clearAndSetSemantics {}, style = MaterialTheme.typography.labelLarge) }
        }
    }
}
