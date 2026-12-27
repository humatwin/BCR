package ca.bcr.app.design

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/** Page web, dans l’onglet intégré du navigateur s’il en offre un. L’adresse reste visible. */
internal fun openWeb(context: Context, address: String) {
    val tab = Bundle().apply { putBinder("android.support.customtabs.extra.SESSION", null) }
    try {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(address)).putExtras(tab))
    } catch (_: ActivityNotFoundException) {
        // Aucun navigateur sur l’appareil : rien d’autre à faire.
    }
}
