package ca.bcr.app.account

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import ca.bcr.app.R

private val provinceNames = mapOf(
    "AB" to R.string.account_province_ab, "BC" to R.string.account_province_bc,
    "MB" to R.string.account_province_mb, "NB" to R.string.account_province_nb,
    "NL" to R.string.account_province_nl, "NS" to R.string.account_province_ns,
    "NT" to R.string.account_province_nt, "NU" to R.string.account_province_nu,
    "ON" to R.string.account_province_on, "PE" to R.string.account_province_pe,
    "QC" to R.string.account_province_qc, "SK" to R.string.account_province_sk,
    "YT" to R.string.account_province_yt,
)


/** Nom dans la langue de l’app. Un code inconnu reste affiché tel que reçu. */
@Composable
internal fun provinceName(code: String): String = provinceNames[code]?.let { stringResource(it) } ?: code

/** Hors d’un écran : notification ou widget. */
internal fun provinceName(context: Context, code: String): String = provinceNames[code]?.let(context::getString) ?: code
