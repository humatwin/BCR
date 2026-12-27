package ca.bcr.app.design

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import ca.bcr.app.R

private const val Contact = "bcrinfos@gmail.com"

/**
 * Prépare un courriel à BCR, que la personne relit et envoie elle-même. [reference] permet de
 * retrouver l’élément signalé. Sans app de courriel, l’adresse s’affiche.
 */
@Composable
internal fun rememberMail(): (subject: String, reference: String?) -> Unit {
    val context = LocalContext.current
    var none by rememberSaveable { mutableStateOf(false) }
    if (none) BcrNotice(null, stringResource(R.string.account_settings_contact_none, Contact)) { none = false }
    return { subject, reference ->
        val address = "mailto:$Contact?subject=${Uri.encode(subject)}" +
            reference?.let { "&body=${Uri.encode("\n\n$it")}" }.orEmpty()
        try {
            context.startActivity(Intent(Intent.ACTION_SENDTO, Uri.parse(address)))
        } catch (_: ActivityNotFoundException) {
            none = true
        }
    }
}

/** Message à fermer. Le texte est lu avant d’ouvrir la fenêtre, qui n’a pas la langue de l’écran. */
@Composable
internal fun BcrNotice(title: String?, text: String, onClose: () -> Unit) {
    val ok = stringResource(R.string.account_action_ok)
    AlertDialog(
        onDismissRequest = onClose,
        containerColor = BcrColors.Chrome,
        title = title?.let { { Text(it, style = MaterialTheme.typography.headlineSmall) } },
        text = { Text(text, color = Color.White, style = MaterialTheme.typography.bodyLarge) },
        confirmButton = {
            TextButton(onClose, Modifier.heightIn(min = BcrSpace.Target)) {
                Text(ok, color = Color.White, style = MaterialTheme.typography.labelLarge)
            }
        },
    )
}
