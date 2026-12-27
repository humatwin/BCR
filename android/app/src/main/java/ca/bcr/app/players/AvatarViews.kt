package ca.bcr.app.players

import android.graphics.Bitmap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.design.BcrAvatar
import ca.bcr.app.design.BcrButton
import ca.bcr.app.design.BcrButtonKind
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrNotice
import ca.bcr.app.design.BcrOverlay
import ca.bcr.app.design.BcrSection
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.LocalFaces
import ca.bcr.app.welcome.text
import kotlin.math.roundToInt

/** Photo du titulaire : un toucher propose de la choisir ou de la retirer. */
@Composable
internal fun AvatarEditor(player: String, model: AvatarViewModel) {
    val state by model.state.collectAsStateWithLifecycle()
    val resolver = LocalContext.current.contentResolver
    val picker = rememberLauncherForActivityResult(PickVisualMedia()) { it?.let { photo -> model.choose(resolver, photo) } }
    var open by remember { mutableStateOf(false) }
    val label = stringResource(R.string.avatar_edit)
    val choose = stringResource(R.string.avatar_choose)
    val remove = stringResource(R.string.avatar_remove)
    val present = LocalFaces.current.avatars[player] != null
    Box {
        Box(
            Modifier.clickable(enabled = !state.working, role = Role.Button) { open = true }
                .clearAndSetSemantics { contentDescription = label },
        ) {
            BcrAvatar(84.dp, player)
            if (state.working) {
                Box(Modifier.matchParentSize().background(Color.Black.copy(alpha = 0.5f), CircleShape), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(Modifier.size(28.dp), Color.White, 3.dp)
                }
            } else {
                Box(
                    Modifier.align(Alignment.BottomEnd).size(26.dp).background(BcrColors.Action, CircleShape),
                    contentAlignment = Alignment.Center,
                ) { Icon(painterResource(R.drawable.bcr_camera), null, Modifier.size(14.dp)) }
            }
        }
        DropdownMenu(open, { open = false }, containerColor = BcrColors.Chrome) {
            DropdownMenuItem(
                { Text(choose, style = MaterialTheme.typography.bodyLarge) },
                {
                    open = false
                    picker.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly))
                },
            )
            if (present) {
                DropdownMenuItem(
                    { Text(remove, color = BcrColors.Accent, style = MaterialTheme.typography.bodyLarge) },
                    {
                        open = false
                        model.remove()
                    },
                )
            }
        }
    }
    state.photo?.let { CropScreen(it, model::cancel, model::publish) }
    state.error?.let { BcrNotice(stringResource(R.string.avatar_error), it.text(), model::dismissError) }
}

/** Le cercle montre exactement ce que les autres verront. */
@Composable
private fun CropScreen(photo: Bitmap, onCancel: () -> Unit, onApply: (Crop) -> Unit) = BcrOverlay(onCancel) {
    var crop by remember(photo) { mutableStateOf(Crop()) }
    val image = remember(photo) { photo.asImageBitmap() }
    val zoom = stringResource(R.string.avatar_zoom)
    val help = stringResource(R.string.avatar_crop_help)
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(BcrSpace.Lg),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(BcrSpace.Lg),
    ) {
        BcrSection(stringResource(R.string.avatar_crop))
        Text(help, color = BcrColors.Soft, style = MaterialTheme.typography.bodyLarge)
        Canvas(
            Modifier.widthIn(max = 420.dp).fillMaxWidth().aspectRatio(1f).semantics { contentDescription = help }
                .pointerInput(photo) {
                    detectTransformGestures { _, pan, change, _ ->
                        crop = crop.adjusted(photo.width, photo.height, crop.zoom * change, pan.x / size.width, pan.y / size.width)
                    }
                },
        ) {
            val area = crop.area(photo.width, photo.height, size.width)
            clipRect {
                drawImage(
                    image, dstOffset = IntOffset(area.left.roundToInt(), area.top.roundToInt()),
                    dstSize = IntSize(area.width.roundToInt(), area.height.roundToInt()),
                )
            }
            val circle = Path().apply { addOval(androidx.compose.ui.geometry.Rect(center, size.width / 2)) }
            clipPath(circle, ClipOp.Difference) { drawRect(Color.Black.copy(alpha = 0.6f), size = Size(size.width, size.height)) }
            drawPath(circle, Color.White, style = Stroke(2.dp.toPx()))
        }
        Slider(
            crop.zoom, { crop = crop.adjusted(photo.width, photo.height, it) },
            Modifier.widthIn(max = 420.dp).semantics { contentDescription = zoom }, valueRange = 1f..Crop.MaxZoom,
            colors = SliderDefaults.colors(Color.White, BcrColors.Action, inactiveTrackColor = BcrColors.Pill),
        )
        Column(Modifier.widthIn(max = 420.dp), verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
            BcrButton(stringResource(R.string.avatar_apply), { onApply(crop) }, kind = BcrButtonKind.Important)
            BcrButton(stringResource(R.string.avatar_reset), { crop = Crop() }, kind = BcrButtonKind.Secondary, enabled = crop != Crop())
            BcrButton(stringResource(R.string.account_action_cancel), onCancel, kind = BcrButtonKind.Secondary)
        }
    }
}
