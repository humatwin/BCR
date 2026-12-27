package ca.bcr.app.share

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.view.HapticFeedbackConstants
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import ca.bcr.app.R
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.LocalFaces
import coil3.SingletonImageLoader
import coil3.request.ImageRequest
import coil3.request.SuccessResult
import coil3.request.allowHardware
import coil3.toBitmap
import java.io.File
import java.io.IOException
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonPrimitive

/** Remis à la feuille de partage du téléphone. Les tests l’interceptent. */
internal val LocalSend = staticCompositionLocalOf<(Context, Intent) -> Unit> { { context, intent -> context.startActivity(intent) } }

/** Partage d’une fiche en image. Rien n’est lu ni dessiné avant le toucher. Quitter l’écran annule. */
@Composable
internal fun ShareButton(client: BcrClient, player: String) {
    val context = LocalContext.current
    val view = LocalView.current
    val send = LocalSend.current
    val avatar = LocalFaces.current.avatars[player]
    val scope = rememberCoroutineScope()
    var preparing by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    val label = stringResource(R.string.share_profile)
    Box(
        Modifier.size(BcrSpace.Target).clip(CircleShape).semantics { contentDescription = label }
            .clickable(!preparing, role = Role.Button) {
                preparing = true
                scope.launch {
                    try {
                        val card = client.call("bcr_profile_card_v1", ProfileCard.serializer(), mapOf("p_player" to JsonPrimitive(player)))
                        val image = story(context, card, avatar?.let { photo(context, it) })
                        view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                        send(context, chooser(context, image, card.name))
                    } catch (_: Failure) {
                        failed = true
                    } catch (_: IOException) {
                        failed = true
                    } catch (_: ActivityNotFoundException) {
                        failed = true
                    } finally {
                        preparing = false
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        if (preparing) CircularProgressIndicator(Modifier.size(22.dp), Color.White, 2.dp)
        else Icon(painterResource(R.drawable.bcr_share), null, Modifier.size(24.dp), Color.White)
    }
    if (failed) {
        // Textes lus ici : la fenêtre d’un dialogue ne reprend pas la langue de l’écran.
        val body = stringResource(R.string.share_failed)
        val ok = stringResource(R.string.account_action_ok)
        AlertDialog(
            onDismissRequest = { failed = false }, containerColor = BcrColors.Chrome,
            text = { Text(body, style = MaterialTheme.typography.bodyLarge) },
            confirmButton = {
                TextButton({ failed = false }, Modifier.heightIn(min = BcrSpace.Target)) {
                    Text(ok, color = Color.White, style = MaterialTheme.typography.labelLarge)
                }
            },
        )
    }
}

/** Photo de profil publiée. Son absence n’empêche jamais le partage. */
private suspend fun photo(context: Context, address: String): Bitmap? {
    val request = ImageRequest.Builder(context).data(address).size(440).allowHardware(false).build()
    return (SingletonImageLoader.get(context).execute(request) as? SuccessResult)?.image?.toBitmap()
}

/**
 * L’image va dans un dossier temporaire à elle : un second partage ne remplace pas celle qu’une autre
 * app lit encore. Les anciennes partent au partage suivant.
 */
private suspend fun story(context: Context, card: ProfileCard, photo: Bitmap?): Uri {
    val image = withContext(Dispatchers.Default) { Story(card, photo, context.resources).draw() }
    return withContext(Dispatchers.IO) {
        val folder = File(context.cacheDir, "share")
        val old = System.currentTimeMillis() - Kept
        folder.listFiles()?.filter { it.lastModified() < old }?.forEach { it.deleteRecursively() }
        val file = File(folder, "${UUID.randomUUID()}/BCR.png")
        if (!file.parentFile!!.mkdirs()) throw IOException()
        file.outputStream().use { if (!image.compress(Bitmap.CompressFormat.PNG, 100, it)) throw IOException() }
        FileProvider.getUriForFile(context, "${context.packageName}.share", file)
    }
}

/** Seule l’app choisie peut lire l’image, et seulement elle. */
private fun chooser(context: Context, image: Uri, name: String): Intent {
    val send = Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, image).putExtra(Intent.EXTRA_TITLE, name)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    send.clipData = ClipData.newUri(context.contentResolver, name, image)
    return Intent.createChooser(send, null)
}

private const val Kept = 60 * 60_000L
