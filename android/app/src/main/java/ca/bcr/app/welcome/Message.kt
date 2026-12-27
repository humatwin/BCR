package ca.bcr.app.welcome

import androidx.annotation.StringRes
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import ca.bcr.app.R
import ca.bcr.app.data.AuthReason
import ca.bcr.app.data.Failure

/** Texte résolu à l’affichage, pour suivre la langue même si elle change ensuite. */
internal sealed interface Message {
    data class Local(@param:StringRes val id: Int, val argument: String? = null) : Message
    data class Server(val fr: String?, val en: String?) : Message
}

internal fun Failure.message(): Message = when (this) {
    is Failure.Refused ->
        if (fr == null && en == null) Message.Local(R.string.account_error_generic) else Message.Server(fr, en)
    is Failure.Offline -> Message.Local(R.string.account_error_offline)
    is Failure.Http, is Failure.Format -> Message.Local(R.string.account_error_generic)
    is Failure.Storage -> Message.Local(R.string.account_settings_account_error)
    is Failure.Auth -> Message.Local(
        when (reason) {
            AuthReason.Credentials -> R.string.account_auth_error_credentials
            AuthReason.Unconfirmed -> R.string.account_auth_error_unconfirmed
            AuthReason.WeakPassword -> R.string.account_auth_error_weak
            AuthReason.InvalidCode -> R.string.account_auth_error_code
            AuthReason.InvalidEmail -> R.string.account_auth_error_email
            AuthReason.RateLimited -> R.string.account_auth_error_rate
            AuthReason.SignupClosed -> R.string.account_auth_error_closed
            AuthReason.SessionEnded -> R.string.account_auth_error_ended
            AuthReason.SamePassword, AuthReason.Unavailable -> R.string.account_error_generic
        },
    )
}

@Composable
internal fun Message.text(): String = when (this) {
    is Message.Local -> if (argument == null) stringResource(id) else stringResource(id, argument)
    is Message.Server -> {
        val english = LocalConfiguration.current.locales[0].language == "en"
        (if (english) en ?: fr else fr ?: en).orEmpty()
    }
}
