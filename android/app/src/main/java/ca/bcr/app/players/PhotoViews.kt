package ca.bcr.app.players

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import ca.bcr.app.R
import ca.bcr.app.data.Failure
import ca.bcr.app.data.Listing
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrFailure
import ca.bcr.app.design.BcrLoading
import ca.bcr.app.design.BcrMore
import ca.bcr.app.design.BcrOverlay
import ca.bcr.app.design.BcrRound
import ca.bcr.app.design.BcrSkeleton
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.rememberMail
import coil3.compose.AsyncImage
import coil3.request.CachePolicy
import coil3.request.ImageRequest

private const val Columns = 3

/**
 * Photos publiées. Le serveur signe un lien par image : la grille montre donc des cases numérotées,
 * et un aperçu n’est demandé que pour la photo ouverte.
 */
internal fun LazyListScope.photos(state: Listing<String, Unit>, model: PlayerViewModel, onOpen: (String) -> Unit) {
    val failure = state.failure
    when {
        failure != null -> item("failure") { BcrFailure(stringResource(R.string.photos_error), onRetry = model::loadPhotos) }
        state.head == null -> item("loading") { BcrSkeleton(3) }
        state.items.isEmpty() -> item("none") {
            Text(
                stringResource(R.string.photos_none), Modifier.fillMaxWidth().padding(vertical = BcrSpace.Lg),
                color = BcrColors.Soft, style = MaterialTheme.typography.bodyLarge,
            )
        }
        else -> {
            item("note") { BcrCaption(stringResource(R.string.photos_note), Modifier.padding(bottom = BcrSpace.Md)) }
            itemsIndexed(state.items.chunked(Columns)) { line, photos ->
                Row(Modifier.padding(bottom = BcrSpace.Sm), horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                    photos.forEachIndexed { column, id ->
                        Tile(line * Columns + column + 1, Modifier.weight(1f)) { onOpen(id) }
                    }
                    repeat(Columns - photos.size) { Spacer(Modifier.weight(1f)) }
                }
            }
            if (state.next != null) item("more") { BcrMore(state.loadingMore, state.moreFailure != null, model::morePhotos) }
        }
    }
}

@Composable
private fun Tile(number: Int, modifier: Modifier, onClick: () -> Unit) {
    Column(
        modifier.clip(MaterialTheme.shapes.small).background(BcrColors.Raised).clickable(role = Role.Button, onClick = onClick)
            .aspectRatio(1f, matchHeightConstraintsFirst = false).heightIn(min = BcrSpace.Target).padding(BcrSpace.Xs),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs, Alignment.CenterVertically),
    ) {
        Icon(painterResource(R.drawable.bcr_camera), null, Modifier.size(24.dp), BcrColors.Soft)
        BcrCaption(stringResource(R.string.photo_number, number))
    }
}

/** Aperçu filigrané, agrandi avec deux doigts. L’image signée n’est jamais écrite sur l’appareil. */
@Composable
internal fun PhotoViewer(photo: String, link: PhotoLink, onClose: () -> Unit) = BcrOverlay(onClose) {
    var address by remember(photo) { mutableStateOf<String?>(null) }
    var failed by remember(photo) { mutableStateOf(false) }
    var attempt by remember(photo) { mutableIntStateOf(0) }
    LaunchedEffect(photo, attempt) {
        failed = false
        try {
            address = link.open(photo)
        } catch (_: Failure) {
            failed = true
        }
    }
    val mail = rememberMail()
    val subject = stringResource(R.string.report_photo_subject)
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(BcrSpace.Sm)) {
            BcrRound(R.drawable.bcr_close, stringResource(R.string.photo_close), onClick = onClose)
            Spacer(Modifier.weight(1f))
            BcrRound(R.drawable.bcr_flag, stringResource(R.string.report_photo)) { mail(subject, "BCR photo: $photo") }
        }
        Box(Modifier.weight(1f).fillMaxWidth().clipToBounds(), contentAlignment = Alignment.Center) {
            val shown = address
            when {
                failed -> BcrFailure(stringResource(R.string.photo_unavailable), Modifier.padding(BcrSpace.Lg)) { attempt++ }
                shown == null -> BcrLoading()
                else -> {
                    // Un lien vaut 60 secondes : un nouvel essai en demande un autre.
                    Zoomed(shown) {
                        address = null
                        failed = true
                    }
                }
            }
        }
    }
}

@Composable
private fun Zoomed(address: String, onError: () -> Unit) {
    var scale by remember { mutableFloatStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }
    val context = LocalContext.current
    val request = remember(address) {
        ImageRequest.Builder(context).data(address).diskCachePolicy(CachePolicy.DISABLED).build()
    }
    AsyncImage(
        request, stringResource(R.string.photos_title),
        Modifier.fillMaxSize()
            .pointerInput(Unit) {
                detectTransformGestures { _, pan, zoom, _ ->
                    scale = (scale * zoom).coerceIn(1f, 4f)
                    val reach = Offset(size.width * (scale - 1) / 2, size.height * (scale - 1) / 2)
                    offset = Offset((offset.x + pan.x).coerceIn(-reach.x, reach.x), (offset.y + pan.y).coerceIn(-reach.y, reach.y))
                }
            }
            .pointerInput(Unit) {
                detectTapGestures(onDoubleTap = {
                    scale = if (scale > 1f) 1f else 2.5f
                    offset = Offset.Zero
                })
            }
            .graphicsLayer(scaleX = scale, scaleY = scale, translationX = offset.x, translationY = offset.y),
        contentScale = ContentScale.Fit, onError = { onError() },
    )
}
