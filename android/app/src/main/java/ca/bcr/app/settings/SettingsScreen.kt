package ca.bcr.app.settings

import androidx.annotation.DrawableRes
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.BuildConfig
import ca.bcr.app.R
import ca.bcr.app.account.AccountState
import ca.bcr.app.account.Follower
import ca.bcr.app.account.Mode
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrCard
import ca.bcr.app.design.BcrChoice
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrPage
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.openWeb
import ca.bcr.app.design.rememberMail
import ca.bcr.app.shop.Shop
import ca.bcr.app.shop.manageSubscriptions
import ca.bcr.app.welcome.Group
import ca.bcr.app.welcome.text
import ca.bcr.app.welcome.title

/** Compte, langue et version. Les autres rubriques arrivent avec leurs écrans. */
@Composable
internal fun SettingsScreen(
    account: AccountState,
    state: SettingsState,
    model: SettingsViewModel,
    shop: Shop,
    language: String?,
    onLanguage: (String) -> Unit,
    onProfile: () -> Unit,
    onAlerts: () -> Unit,
    onShop: () -> Unit,
    onBack: () -> Unit,
) {
    val mail = rememberMail()
    val context = LocalContext.current
    val sales by shop.state.collectAsStateWithLifecycle()
    BcrPage(stringResource(R.string.account_more_settings), onBack) {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(BcrSpace.Lg),
            verticalArrangement = Arrangement.spacedBy(BcrSpace.Section),
        ) {
            Group(stringResource(R.string.account_me_group_account)) {
                BcrCard {
                    Column {
                        Line(R.drawable.bcr_person, stringResource(R.string.account_me_mode), account.label())
                        Divider()
                        if (account.athlete) {
                            if (account.ownProfile == null) Line(R.drawable.bcr_link, stringResource(R.string.me_claim), onClick = onProfile)
                            else Line(R.drawable.bcr_athlete, stringResource(R.string.about_section), onClick = onProfile)
                            Divider()
                        }
                        if (account.signedIn) {
                            Line(R.drawable.bcr_swap, stringResource(R.string.account_settings_switch), enabled = !state.working) {
                                model.ask(Ask.Switch)
                            }
                        } else {
                            Line(R.drawable.bcr_person_add, stringResource(R.string.account_me_signin), enabled = !state.working) {
                                model.welcome()
                            }
                        }
                        Divider()
                        Line(
                            R.drawable.bcr_trash, stringResource(R.string.account_settings_erase),
                            danger = true, enabled = !state.working,
                        ) { model.ask(Ask.Erase) }
                    }
                }
                BcrCaption(stringResource(account.eraseDetail))
            }
            BcrCard {
                Column {
                    Line(R.drawable.bcr_bell, stringResource(R.string.alerts_title), onClick = onAlerts)
                    if (sales.open) {
                        Divider()
                        Line(R.drawable.bcr_chart, stringResource(R.string.shop_title), onClick = onShop)
                    }
                }
            }
            if (account.signedIn) {
                Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                    BcrCard {
                        Line(
                            R.drawable.bcr_person_remove, stringResource(R.string.account_settings_delete),
                            danger = true, enabled = !state.working, working = state.deleting,
                        ) { model.ask(Ask.Delete) }
                    }
                    BcrCaption(stringResource(R.string.account_settings_delete_detail))
                }
            }
            Group(stringResource(R.string.account_settings_language)) {
                Column(Modifier.selectableGroup(), verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                    BcrChoice(
                        stringResource(R.string.language_french), language == "fr", { onLanguage("fr") }, languageTag = "fr",
                    )
                    BcrChoice(
                        stringResource(R.string.language_english), language == "en", { onLanguage("en") }, languageTag = "en",
                    )
                }
            }
            Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                val staging = BuildConfig.BCR_ENVIRONMENT == "staging"
                BcrCard {
                    Column {
                        Line(R.drawable.bcr_mail, stringResource(R.string.account_report_contact)) { mail("BCR", null) }
                        Divider()
                        Line(R.drawable.bcr_hand, stringResource(R.string.account_settings_privacy)) { openWeb(context, Privacy) }
                        Divider()
                        if (staging) {
                            Line(
                                R.drawable.bcr_server, stringResource(R.string.account_settings_source),
                                stringResource(R.string.account_settings_source_value),
                            )
                            Divider()
                        }
                        Line(
                            R.drawable.bcr_info, stringResource(R.string.account_settings_version),
                            "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})",
                        )
                    }
                }
                if (staging) BcrCaption(stringResource(R.string.account_settings_source_footer))
            }
        }
    }
    Dialogs(account, state, model, subscribed = sales.rights?.member == true || sales.suspended, managed = sales.rights?.playMember == true || sales.suspended)
}

/** Page publique en français et en anglais, commune à l’iPhone. Google Play exige ce lien dans l’app. */
internal const val Privacy = "https://bcrapp.ca/confidentialite"

@Composable
internal fun AccountState.label(): String = when {
    !signedIn -> stringResource(R.string.account_me_state_guest)
    mode == Mode.Follower && follower == Follower.Coach -> stringResource(R.string.account_mode_coach)
    mode == Mode.Follower -> stringResource(R.string.account_mode_parent)
    else -> mode?.let { stringResource(it.title) }.orEmpty()
}

private val AccountState.eraseDetail: Int
    get() = if (signedIn) R.string.account_settings_erase_account else R.string.account_settings_erase_guest

@Composable
private fun Divider() = HorizontalDivider(color = BcrColors.Hairline)

@Composable
private fun Line(
    @DrawableRes icon: Int,
    label: String,
    value: String? = null,
    danger: Boolean = false,
    enabled: Boolean = true,
    working: Boolean = false,
    onClick: (() -> Unit)? = null,
) {
    val color = if (danger) BcrColors.Accent else Color.White
    Row(
        Modifier.fillMaxWidth()
            .then(
                if (onClick != null) Modifier.clickable(enabled, role = Role.Button, onClick = onClick)
                else Modifier.semantics(mergeDescendants = true) {},
            )
            .heightIn(min = 52.dp).padding(horizontal = BcrSpace.Lg, vertical = BcrSpace.Md),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(icon), null, Modifier.size(22.dp), if (danger) BcrColors.Accent else BcrColors.Action)
        Text(label, Modifier.weight(1f), color = color, style = MaterialTheme.typography.bodyLarge)
        if (working) {
            val loading = stringResource(R.string.account_loading)
            CircularProgressIndicator(
                Modifier.size(20.dp).semantics { contentDescription = loading }, Color.White, 2.dp,
            )
        } else if (value != null) {
            Text(value, color = BcrColors.Soft, style = MaterialTheme.typography.bodyLarge)
        }
    }
}

@Composable
private fun Dialogs(account: AccountState, state: SettingsState, model: SettingsViewModel, subscribed: Boolean, managed: Boolean) {
    val context = LocalContext.current
    val close = { model.ask(null) }
    when (state.asking) {
        Ask.Switch -> Question(
            stringResource(R.string.account_settings_switch), null, close,
            stringResource(R.string.account_me_switch) to model::welcome,
            stringResource(R.string.account_settings_switchaccount) to model::switchAccount,
        )
        Ask.Erase -> Question(
            stringResource(R.string.account_settings_erase_confirm), stringResource(account.eraseDetail), close,
            stringResource(R.string.account_settings_erase) to model::erase,
        )
        Ask.Delete -> Question(
            stringResource(R.string.account_settings_delete_confirm),
            // Le serveur ne peut pas arrêter un abonnement payé à Google ou à Apple.
            if (subscribed) stringResource(R.string.account_settings_delete_detail) + "\n\n" + stringResource(R.string.shop_delete)
            else stringResource(R.string.account_settings_delete_detail),
            close,
            *(if (managed) arrayOf(stringResource(R.string.shop_manage) to { manageSubscriptions(context) }) else emptyArray()),
            stringResource(R.string.account_settings_delete_action) to model::delete,
        )
        null -> Unit
    }
    state.error?.let { error ->
        // Textes lus ici : la fenêtre d’un dialogue ne reprend pas la langue de l’écran.
        val title = stringResource(R.string.account_settings_delete_failed)
        val body = error.text()
        val ok = stringResource(R.string.account_action_ok)
        AlertDialog(
            onDismissRequest = model::dismissError,
            containerColor = BcrColors.Chrome,
            title = if (state.deletionFailed) {
                { Text(title, style = MaterialTheme.typography.headlineSmall) }
            } else null,
            text = { Text(body, style = MaterialTheme.typography.bodyLarge) },
            confirmButton = { Choice(ok, Color.White, model::dismissError) },
        )
    }
}

@Composable
private fun Question(title: String, text: String?, close: () -> Unit, vararg choices: Pair<String, () -> Unit>) {
    val cancel = stringResource(R.string.account_action_cancel)
    AlertDialog(
        onDismissRequest = close,
        containerColor = BcrColors.Chrome,
        title = { Text(title, style = MaterialTheme.typography.headlineSmall) },
        text = text?.let { { Text(it, Modifier.verticalScroll(rememberScrollState()), style = MaterialTheme.typography.bodyLarge) } },
        confirmButton = {
            Column(horizontalAlignment = Alignment.End) {
                for ((label, action) in choices) Choice(label, BcrColors.Accent, action)
                Choice(cancel, Color.White, close)
            }
        },
    )
}

@Composable
private fun Choice(label: String, color: Color, action: () -> Unit) {
    TextButton(action, Modifier.heightIn(min = BcrSpace.Target)) {
        Text(label, color = color, style = MaterialTheme.typography.labelLarge)
    }
}
