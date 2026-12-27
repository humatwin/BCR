package ca.bcr.app.reels

import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.pager.VerticalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.compose.PlayerSurface
import androidx.media3.ui.compose.SURFACE_TYPE_TEXTURE_VIEW
import androidx.media3.ui.compose.modifiers.resizeWithContentScale
import androidx.media3.ui.compose.state.rememberPresentationState
import ca.bcr.app.R
import ca.bcr.app.data.Failure
import ca.bcr.app.design.BcrButton
import ca.bcr.app.design.BcrButtonKind
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrOverlay
import ca.bcr.app.design.BcrRound
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.english
import ca.bcr.app.design.toEdges
import coil3.compose.AsyncImage
import coil3.request.CachePolicy
import coil3.request.ImageRequest
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** Vidéos de l’app. Absentes, aucun moment fort ne se propose. */
internal val LocalClips = staticCompositionLocalOf<ClipStore?> { null }

/**
 * Affiche d’un moment fort. Le serveur signe un lien à la fois : une rangée montre seulement les
 * affiches déjà gardées, et [fetch] n’est demandé que pour la vidéo ouverte.
 */
@Composable
private fun Poster(id: String, fetch: Boolean, modifier: Modifier = Modifier) {
    val link = LocalClips.current?.link ?: return
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var url by remember(id) { mutableStateOf<String?>(null) }
    val request = remember(id, url) {
        val key = "clip.$id"
        ImageRequest.Builder(context).data(url ?: link.plain(id, ClipPart.Poster)).memoryCacheKey(key).diskCacheKey(key)
            .networkCachePolicy(if (url == null) CachePolicy.DISABLED else CachePolicy.ENABLED).build()
    }
    AsyncImage(
        request, null, modifier, contentScale = ContentScale.Crop,
        onError = {
            if (fetch && url == null) scope.launch {
                try {
                    url = link.sign(id, ClipPart.Poster)
                } catch (_: Failure) {
                    // Sans affiche, le fond BCR suffit.
                }
            }
        },
    )
}

/** Carte verticale. Un toucher ouvre le lecteur. */
@Composable
internal fun ClipCard(clip: Clip, modifier: Modifier = Modifier, spoken: String? = null, onOpen: () -> Unit) {
    val title = clip.title.text(currentLocale().english)
    val open = stringResource(R.string.reels_open)
    Box(
        modifier.size(132.dp, 235.dp).clip(RoundedCornerShape(22.dp)).background(BcrColors.Hero)
            .clickable(onClickLabel = open, role = Role.Button, onClick = onOpen),
    ) {
        Poster(clip.id, fetch = false, Modifier.fillMaxSize())
        Spacer(Modifier.fillMaxSize().background(Shade))
        Box(Modifier.align(Alignment.Center).size(44.dp).background(Color.White, CircleShape), contentAlignment = Alignment.Center) {
            Icon(painterResource(R.drawable.bcr_play), null, Modifier.size(22.dp), BcrColors.Maple)
        }
        Text(
            title, Modifier.align(Alignment.BottomStart).padding(BcrSpace.Md).clearAndSetSemantics { contentDescription = spoken ?: title },
            maxLines = 3, overflow = TextOverflow.Ellipsis,
            style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Bold),
        )
    }
}

/** Rangée qui ouvre son lecteur sur la carte touchée. */
@Composable
internal fun ClipRow(clips: List<Clip>, spoken: (Clip) -> String? = { null }, onOpen: (Clip) -> Unit) {
    Row(
        Modifier.toEdges().horizontalScroll(rememberScrollState()).padding(horizontal = BcrSpace.Lg),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md),
    ) {
        for (clip in clips) ClipCard(clip, spoken = spoken(clip)) { onOpen(clip) }
    }
}

/**
 * Lecteur plein écran : une vidéo par page, en boucle, avec le son. Glisser passe à la suivante,
 * toucher met en pause. Un seul lecteur sert toutes les pages, donc deux sons ne se croisent jamais.
 */
@OptIn(UnstableApi::class)
@Composable
internal fun Reels(clips: List<Clip>, start: String, onClose: () -> Unit) {
    val store = LocalClips.current ?: return
    // Une liste relue pendant la lecture ne déplace pas la vidéo ouverte.
    val shown = remember { clips }
    val pager = rememberPagerState(shown.indexOfFirst { it.id == start }.coerceAtLeast(0)) { shown.size }
    val player = remember { store.player() }
    val id = shown[pager.settledPage].id
    var visible by remember { mutableStateOf(false) }
    var paused by remember(id) { mutableStateOf(false) }
    var failed by remember(id) { mutableStateOf(false) }
    var attempt by remember(id) { mutableIntStateOf(0) }
    /** Vidéo dont une image est déjà affichée. Jusque-là, l’affiche reste devant. */
    var drawn by remember { mutableStateOf<String?>(null) }
    var playing by remember { mutableStateOf(false) }

    LifecycleStartEffect(Unit) {
        visible = true
        onStopOrDispose { visible = false }
    }
    DisposableEffect(player) {
        val listener = object : Player.Listener {
            override fun onRenderedFirstFrame() {
                drawn = player.currentMediaItem?.mediaId
            }

            override fun onPlayerError(error: PlaybackException) {
                if (store.recovers(error)) player.prepare() else failed = true
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                playing = isPlaying
            }

            override fun onPlayWhenReadyChanged(ready: Boolean, reason: Int) {
                // Un appel, une autre app ou des écouteurs débranchés : la reprise attend un toucher.
                if (!ready && reason != Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST) paused = true
            }
        }
        player.addListener(listener)
        onDispose { player.release() }
    }
    LaunchedEffect(id, attempt) {
        failed = false
        drawn = null
        player.setMediaItem(store.item(id))
        player.prepare()
    }
    LaunchedEffect(id, visible, paused) { player.playWhenReady = visible && !paused }
    LaunchedEffect(id) {
        // La vidéo ouverte garde le réseau pour elle au départ.
        snapshotFlow { drawn }.first { it == id }
        delay(1_000)
        store.prepare(shown.drop(pager.settledPage + 1).take(2).map { it.id })
    }

    BcrOverlay(onClose, inset = false) {
        AwakeWhile(playing)
        VerticalPager(pager, Modifier.fillMaxSize(), key = { shown[it].id }) { page ->
            val clip = shown[page]
            val active = clip.id == id
            Page(
                clip, page, shown.size, active, ready = active && drawn == id, paused = active && paused,
                failed = active && failed, player = player, onToggle = { if (active) paused = !paused },
                onRetry = { attempt++ },
            )
        }
        Row(
            Modifier.fillMaxWidth().safeDrawingPadding().padding(horizontal = BcrSpace.Lg, vertical = BcrSpace.Sm),
            horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(stringResource(R.string.reels).uppercase(), Modifier.weight(1f), style = MaterialTheme.typography.displayMedium)
            BcrRound(R.drawable.bcr_close, stringResource(R.string.reels_close), onClick = onClose)
        }
    }
}

@OptIn(UnstableApi::class)
@Composable
private fun Page(
    clip: Clip,
    page: Int,
    count: Int,
    active: Boolean,
    ready: Boolean,
    paused: Boolean,
    failed: Boolean,
    player: Player,
    onToggle: () -> Unit,
    onRetry: () -> Unit,
) {
    val title = clip.title.text(currentLocale().english)
    val action = stringResource(if (paused) R.string.reels_play else R.string.reels_pause)
    val position = stringResource(R.string.reels_position, page + 1, count)
    Box(Modifier.fillMaxSize().clipToBounds().background(Color.Black)) {
        if (active) {
            val picture = rememberPresentationState(player)
            PlayerSurface(
                player, Modifier.align(Alignment.Center).resizeWithContentScale(ContentScale.Crop, picture.videoSizeDp),
                SURFACE_TYPE_TEXTURE_VIEW,
            )
        }
        if (!ready) {
            Spacer(Modifier.fillMaxSize().background(BcrColors.Hero))
            Poster(clip.id, fetch = active, Modifier.fillMaxSize())
        }
        Spacer(Modifier.fillMaxSize().background(Shade))
        Spacer(
            Modifier.fillMaxSize().clickable(remember { MutableInteractionSource() }, indication = null, onClick = onToggle)
                .clearAndSetSemantics {
                    contentDescription = listOfNotNull(title, clip.caption, position).joinToString(", ")
                    role = Role.Button
                    onClick(action) { onToggle(); true }
                },
        )
        if (paused && !failed) {
            Box(Modifier.align(Alignment.Center).size(88.dp).background(Color.Black.copy(alpha = 0.45f), CircleShape), contentAlignment = Alignment.Center) {
                Icon(painterResource(R.drawable.bcr_play), null, Modifier.size(40.dp))
            }
        }
        if (failed) {
            Column(
                Modifier.align(Alignment.Center).padding(BcrSpace.Xl).background(Color.Black.copy(alpha = 0.8f), RoundedCornerShape(22.dp))
                    .padding(BcrSpace.Lg).semantics { liveRegion = LiveRegionMode.Polite },
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(BcrSpace.Md),
            ) {
                Text(stringResource(R.string.reels_failed), style = MaterialTheme.typography.titleMedium)
                BcrButton(stringResource(R.string.retry), onRetry, kind = BcrButtonKind.Secondary)
            }
        } else if (active && !ready && !paused) {
            Waiting(Modifier.align(Alignment.Center))
        }
        Column(
            Modifier.align(Alignment.BottomStart).fillMaxWidth().safeDrawingPadding().padding(BcrSpace.Lg).clearAndSetSemantics {},
            verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
        ) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            clip.caption?.takeIf { it.isNotBlank() }?.let { Text(it, style = MaterialTheme.typography.bodyLarge) }
            Row(Modifier.padding(top = BcrSpace.Sm)) {
                if (page < count - 1) BcrCaption(stringResource(R.string.reels_next))
                Spacer(Modifier.weight(1f))
                BcrCaption("${page + 1} / $count")
            }
        }
    }
}

/** Une attente courte garde l’affiche seule. La roue n’arrive qu’après deux secondes. */
@Composable
private fun Waiting(modifier: Modifier) {
    var slow by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        delay(2_000)
        slow = true
    }
    if (slow) CircularProgressIndicator(modifier.size(36.dp), Color.White, 3.dp)
}

/** L’écran reste allumé seulement pendant la lecture. À appeler dans la fenêtre du lecteur, celle qui est devant. */
@Composable
private fun AwakeWhile(playing: Boolean) {
    val view = LocalView.current
    DisposableEffect(view, playing) {
        view.keepScreenOn = playing
        onDispose { view.keepScreenOn = false }
    }
}

private val Shade = Brush.verticalGradient(0.5f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.85f))
