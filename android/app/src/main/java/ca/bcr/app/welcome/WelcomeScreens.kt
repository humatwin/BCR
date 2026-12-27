package ca.bcr.app.welcome

import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import ca.bcr.app.R
import ca.bcr.app.account.AccountState
import ca.bcr.app.account.Eligibility
import ca.bcr.app.account.EmailRule
import ca.bcr.app.account.Follower
import ca.bcr.app.account.Mode
import ca.bcr.app.account.Notice
import ca.bcr.app.design.BcrButton
import ca.bcr.app.design.BcrButtonKind
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.BcrTitle
import java.text.Collator

@get:DrawableRes
private val Mode.icon: Int
    get() = when (this) {
        Mode.Athlete -> R.drawable.bcr_athlete
        Mode.Follower -> R.drawable.bcr_people
        Mode.Photographer -> R.drawable.bcr_camera
    }

@get:StringRes
internal val Mode.title: Int
    get() = when (this) {
        Mode.Athlete -> R.string.account_mode_athlete
        Mode.Follower -> R.string.account_mode_follower
        Mode.Photographer -> R.string.account_mode_photographer
    }

@get:StringRes
private val Mode.summary: Int
    get() = when (this) {
        Mode.Athlete -> R.string.account_mode_athlete_summary
        Mode.Follower -> R.string.account_mode_follower_summary
        Mode.Photographer -> R.string.account_mode_photographer_summary
    }

private val Mode.features: List<Int>
    get() = when (this) {
        Mode.Athlete -> listOf(
            R.string.account_mode_athlete_f1, R.string.account_mode_athlete_f2,
            R.string.account_mode_athlete_f3, R.string.account_mode_athlete_f4,
        )
        Mode.Follower -> listOf(
            R.string.account_mode_follower_f1, R.string.account_mode_follower_f2, R.string.account_mode_follower_f3,
        )
        Mode.Photographer -> listOf(
            R.string.account_mode_photographer_f1, R.string.account_mode_photographer_f2,
            R.string.account_mode_photographer_f3,
        )
    }

@Composable
internal fun NoticeCard(notice: Notice) {
    val text = when (notice) {
        Notice.SessionEnded -> R.string.account_auth_error_ended
        Notice.DeletionUnknown -> R.string.account_notice_deletion_unknown
        Notice.Deleted -> R.string.account_notice_deleted
    }
    Note(R.drawable.bcr_info, stringResource(text), important = true)
}

@Composable
internal fun HomeStep(account: AccountState, model: WelcomeViewModel) {
    val card = RoundedCornerShape(22.dp)
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        Image(
            painterResource(R.drawable.bcr_mark), null,
            Modifier.align(Alignment.TopEnd).offset(x = 110.dp, y = 40.dp).size(300.dp),
            alpha = 0.06f, colorFilter = ColorFilter.tint(Color.White),
        )
        Box(Modifier.fillMaxSize().safeDrawingPadding(), contentAlignment = Alignment.TopCenter) {
            Column(
                Modifier.widthIn(max = BcrSpace.MaxWidth).fillMaxWidth().verticalScroll(rememberScrollState())
                    .padding(horizontal = BcrSpace.Lg).padding(bottom = BcrSpace.Section),
                verticalArrangement = Arrangement.spacedBy(BcrSpace.Lg),
            ) {
                Row(
                    Modifier.fillMaxWidth().padding(top = BcrSpace.Sm).heightIn(min = BcrSpace.Target),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    BcrTitle(stringResource(R.string.language_brand), Modifier.weight(1f), heading = false)
                    if (!account.signedIn) {
                        IconButton(model::changeLanguage, Modifier.size(BcrSpace.Target)) {
                            Icon(
                                painterResource(R.drawable.bcr_globe),
                                stringResource(R.string.account_settings_language), Modifier.size(24.dp),
                            )
                        }
                    }
                }
                Column(
                    Modifier.padding(top = BcrSpace.Section),
                    verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
                ) {
                    BcrTitle(stringResource(R.string.account_welcome_title).uppercase())
                    Text(
                        stringResource(R.string.account_welcome_body), color = BcrColors.Soft,
                        style = MaterialTheme.typography.bodyLarge,
                    )
                }
                account.notice?.let { NoticeCard(it) }
                Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                    for (mode in Mode.entries) {
                        ModeCard(mode.icon, stringResource(mode.title), stringResource(mode.summary), card) {
                            model.openMode(mode)
                        }
                    }
                    if (!account.signedIn) {
                        ModeCard(
                            R.drawable.bcr_eye, stringResource(R.string.account_welcome_guest),
                            stringResource(R.string.account_welcome_guest_detail), card, quiet = true,
                            onClick = model::guest,
                        )
                    } else if (account.canReturn || account.me?.ready == true) {
                        BcrButton(
                            stringResource(R.string.account_welcome_back), model::returnToApp,
                            kind = BcrButtonKind.Secondary,
                        )
                    }
                }
                BcrCaption(stringResource(R.string.account_welcome_footer))
            }
        }
    }
}

@Composable
private fun ModeCard(
    @DrawableRes icon: Int,
    title: String,
    detail: String,
    shape: RoundedCornerShape,
    quiet: Boolean = false,
    onClick: () -> Unit,
) {
    Row(
        Modifier.fillMaxWidth().clip(shape).background(if (quiet) Color.Transparent else BcrColors.Raised)
            .border(1.dp, BcrColors.Hairline, shape).clickable(role = Role.Button, onClick = onClick)
            .padding(BcrSpace.Lg),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Lg),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconTile(icon, 48, if (quiet) Color.White.copy(alpha = 0.8f) else BcrColors.Action)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
            Text(title.uppercase(), style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Black))
            BcrCaption(detail)
        }
        Icon(painterResource(R.drawable.bcr_chevron), null, tint = BcrColors.Soft)
    }
}

@Composable
internal fun ModeStep(state: WelcomeState, account: AccountState, model: WelcomeViewModel, locale: String) {
    WelcomeScaffold(
        state.mode.icon, stringResource(state.mode.title), model::back,
        actions = {
            if (account.signedIn) {
                BcrButton(
                    stringResource(R.string.account_welcome_use), { model.useMode(locale) },
                    kind = BcrButtonKind.Important, working = state.working,
                )
            } else {
                BcrButton(
                    stringResource(R.string.account_auth_create), model::startSignUp, kind = BcrButtonKind.Important,
                )
                BcrButton(
                    stringResource(R.string.account_auth_have), model::haveAccount, kind = BcrButtonKind.Secondary,
                )
            }
        },
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
            for (feature in state.mode.features) {
                Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                    Icon(
                        painterResource(R.drawable.bcr_check), null,
                        Modifier.padding(top = 4.dp).size(14.dp), BcrColors.Action,
                    )
                    Text(
                        stringResource(feature), color = Color.White.copy(alpha = 0.9f),
                        style = MaterialTheme.typography.bodyLarge,
                    )
                }
            }
        }
        if (state.mode == Mode.Follower) {
            Group(stringResource(R.string.account_mode_follower_which)) {
                Row(Modifier.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                    Pill(stringResource(R.string.account_mode_parent), state.follower == Follower.Parent) {
                        model.follower(Follower.Parent)
                    }
                    Pill(stringResource(R.string.account_mode_coach), state.follower == Follower.Coach) {
                        model.follower(Follower.Coach)
                    }
                }
            }
        }
        state.error?.let { ErrorLine(it.text()) }
    }
}

@Composable
private fun Pill(label: String, active: Boolean, onClick: () -> Unit) {
    Box(
        Modifier.clip(CircleShape).background(if (active) BcrColors.Action else Color.Transparent)
            .border(1.dp, if (active) Color.Transparent else BcrColors.Hairline, CircleShape)
            .selectable(active, role = Role.RadioButton, onClick = onClick)
            .heightIn(min = BcrSpace.Target).padding(horizontal = BcrSpace.Lg),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            label.uppercase(), color = Color.White.copy(alpha = if (active) 1f else 0.75f),
            style = MaterialTheme.typography.labelLarge,
        )
    }
}

@Composable
internal fun AdmissionStep(state: WelcomeState, model: WelcomeViewModel, locale: String) {
    val value = state.eligibility
    WelcomeScaffold(
        R.drawable.bcr_card, stringResource(R.string.account_eligibility_title), model::back,
        lead = stringResource(R.string.account_eligibility_lead),
        actions = {
            BcrButton(
                stringResource(R.string.account_auth_continue), { model.admit(locale) },
                kind = BcrButtonKind.Important, enabled = value.isValid, working = state.working,
            )
        },
    ) {
        val age = stringResource(R.string.account_eligibility_age)
        Group(age) {
            Field(
                age, stringResource(R.string.account_eligibility_age_hint), value.age?.toString().orEmpty(),
                model::age, KeyboardType.Number, last = true,
            )
            if (value.tooYoung) Note(R.drawable.bcr_hand, stringResource(R.string.account_eligibility_young))
        }
        val province = stringResource(R.string.account_eligibility_province)
        Group(province) { ProvinceMenu(province, value.province, model::province) }
        val shape = MaterialTheme.shapes.medium
        Row(
            Modifier.fillMaxWidth().clip(shape).background(BcrColors.Raised).border(1.dp, BcrColors.Hairline, shape)
                .toggleable(value.understood, role = Role.Switch, onValueChange = model::understood)
                .padding(BcrSpace.Lg),
            horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
                Text(
                    stringResource(R.string.account_eligibility_understood),
                    style = MaterialTheme.typography.labelLarge,
                )
                BcrCaption(stringResource(R.string.account_eligibility_understood_detail))
            }
            BcrSwitch(value.understood)
        }
        state.error?.let { ErrorLine(it.text()) }
    }
}

/** La rangée entière porte l’action et l’état pour le lecteur d’écran. */
@Composable
private fun BcrSwitch(checked: Boolean) = Switch(
    checked, onCheckedChange = null,
    colors = SwitchDefaults.colors(
        checkedTrackColor = BcrColors.Action, checkedThumbColor = Color.White,
        uncheckedTrackColor = BcrColors.Pill, uncheckedThumbColor = Color.White,
        uncheckedBorderColor = BcrColors.Soft,
    ),
)

private val provinceNames = mapOf(
    "AB" to R.string.account_province_ab, "BC" to R.string.account_province_bc,
    "MB" to R.string.account_province_mb, "NB" to R.string.account_province_nb,
    "NL" to R.string.account_province_nl, "NS" to R.string.account_province_ns,
    "NT" to R.string.account_province_nt, "NU" to R.string.account_province_nu,
    "ON" to R.string.account_province_on, "PE" to R.string.account_province_pe,
    "QC" to R.string.account_province_qc, "SK" to R.string.account_province_sk,
    "YT" to R.string.account_province_yt,
)

@Composable
private fun ProvinceMenu(label: String, selected: String?, onSelect: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val focus = LocalFocusManager.current
    val names = Eligibility.Provinces.associateWith { stringResource(provinceNames.getValue(it)) }
    val locale = LocalConfiguration.current.locales[0]
    val sorted = remember(names, locale) { names.entries.sortedWith(compareBy(Collator.getInstance(locale)) { it.value }) }
    val shown = selected?.let(names::get)
    val none = stringResource(R.string.account_eligibility_province_none)
    Box {
        Row(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(BcrColors.Pill)
                .clickable(role = Role.DropdownList) {
                    focus.clearFocus()
                    open = true
                }
                .semantics(mergeDescendants = true) { contentDescription = label }
                .heightIn(min = 52.dp).padding(horizontal = BcrSpace.Lg, vertical = BcrSpace.Md),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                shown ?: none, Modifier.weight(1f), color = if (shown == null) BcrColors.Soft else Color.White,
                style = MaterialTheme.typography.bodyLarge,
            )
            Icon(painterResource(R.drawable.bcr_expand), null, Modifier.size(20.dp), BcrColors.Soft)
        }
        DropdownMenu(open, { open = false }, containerColor = BcrColors.Chrome) {
            for ((code, name) in sorted) {
                DropdownMenuItem(
                    text = { Text(name, style = MaterialTheme.typography.bodyLarge) },
                    onClick = {
                        open = false
                        onSelect(code)
                    },
                )
            }
        }
    }
}

@Composable
private fun EmailField(state: WelcomeState, model: WelcomeViewModel, last: Boolean = false) {
    val label = stringResource(R.string.account_auth_email)
    Group(label) {
        Field(
            label, stringResource(R.string.account_auth_email_hint), state.email, model::email,
            KeyboardType.Email, ContentType.Username, last,
        )
    }
}

/** Nouveau mot de passe et confirmation. Le message d’écart remplace la règle. */
@Composable
private fun NewPassword(label: String, state: WelcomeState, model: WelcomeViewModel) {
    Group(label) {
        val new = stringResource(R.string.account_auth_password_new)
        val again = stringResource(R.string.account_auth_password_again)
        Field(new, new, state.password, model::password, KeyboardType.Password, ContentType.NewPassword)
        Field(
            again, again, state.confirmation, model::confirmation, KeyboardType.Password,
            ContentType.NewPassword, last = true,
        )
        if (state.mismatch) {
            ErrorLine(stringResource(R.string.account_auth_password_mismatch))
        } else {
            Rule(stringResource(R.string.account_auth_password_rule))
        }
    }
}

@Composable
internal fun CredentialsStep(signUp: Boolean, state: WelcomeState, model: WelcomeViewModel, locale: String) {
    val focus = LocalFocusManager.current
    // Le clavier ouvert cacherait la réponse sous les champs.
    val submit = {
        focus.clearFocus()
        if (signUp) model.signUp() else model.signIn(locale)
    }
    WelcomeScaffold(
        if (signUp) R.drawable.bcr_person_add else R.drawable.bcr_person,
        stringResource(if (signUp) R.string.account_auth_signup_title else R.string.account_auth_signin_title),
        model::back,
        lead = if (signUp) stringResource(R.string.account_auth_signup_lead) else null,
        actions = {
            BcrButton(
                stringResource(
                    if (signUp) R.string.account_auth_signup_action else R.string.account_auth_signin_action,
                ),
                submit, kind = BcrButtonKind.Important,
                enabled = if (signUp) state.canSignUp else state.canSignIn, working = state.working,
            )
        },
    ) {
        EmailField(state, model)
        val label = stringResource(R.string.account_auth_password)
        if (signUp) {
            NewPassword(label, state, model)
        } else {
            Group(label) {
                Field(
                    label, stringResource(R.string.account_auth_password_hint), state.password, model::password,
                    KeyboardType.Password, ContentType.Password, last = true, onDone = submit,
                )
            }
            Text(
                stringResource(R.string.account_auth_forgot),
                Modifier.clickable(enabled = !state.working, role = Role.Button, onClick = model::forgot)
                    .heightIn(min = BcrSpace.Target).padding(vertical = BcrSpace.Lg),
                style = MaterialTheme.typography.bodySmall.copy(textDecoration = TextDecoration.Underline),
            )
        }
        state.error?.let { ErrorLine(it.text()) }
    }
}

@Composable
internal fun CheckEmailStep(state: WelcomeState, model: WelcomeViewModel, locale: String) {
    WelcomeScaffold(
        R.drawable.bcr_mail, stringResource(R.string.account_auth_check_title), model::back,
        actions = {
            BcrButton(
                stringResource(R.string.account_auth_check_done), { model.confirmed(locale) },
                kind = BcrButtonKind.Important, working = state.working,
            )
            BcrButton(
                stringResource(R.string.account_auth_check_resend), model::resend,
                kind = BcrButtonKind.Secondary, enabled = state.canResend && !state.working,
            )
        },
    ) {
        Text(
            stringResource(R.string.account_auth_check_body, state.email.trim()),
            color = Color.White.copy(alpha = 0.9f), style = MaterialTheme.typography.bodyLarge,
        )
        Note(R.drawable.bcr_tray, stringResource(R.string.account_auth_check_note), important = true)
        Note(R.drawable.bcr_person, stringResource(R.string.account_auth_check_existing))
        if (state.error != null) {
            ErrorLine(state.error.text())
        } else if (state.resent) {
            Note(R.drawable.bcr_check, stringResource(R.string.account_auth_check_resent))
        }
    }
}

@Composable
internal fun RecoverStep(state: WelcomeState, model: WelcomeViewModel, locale: String) {
    val focus = LocalFocusManager.current
    val sentTo = state.sentTo
    if (sentTo == null) {
        WelcomeScaffold(
            R.drawable.bcr_key, stringResource(R.string.account_auth_forgot), model::back,
            lead = stringResource(R.string.account_auth_recover_lead),
            actions = {
                BcrButton(
                    stringResource(R.string.account_auth_recover_action),
                    {
                        focus.clearFocus()
                        model.sendCode()
                    },
                    kind = BcrButtonKind.Important, working = state.working,
                    enabled = EmailRule.isPlausible(state.email),
                )
            },
        ) {
            EmailField(state, model, last = true)
            state.error?.let { ErrorLine(it.text()) }
        }
        return
    }
    WelcomeScaffold(
        R.drawable.bcr_mail, stringResource(R.string.account_auth_check_title), model::back,
        actions = {
            BcrButton(
                stringResource(R.string.account_auth_recover_change),
                {
                    focus.clearFocus()
                    model.changePassword(locale)
                },
                kind = BcrButtonKind.Important, enabled = state.canChangePassword, working = state.working,
            )
            BcrButton(
                stringResource(R.string.account_auth_recover_again), model::restartRecovery,
                kind = BcrButtonKind.Secondary, enabled = !state.working,
            )
        },
    ) {
        Text(
            stringResource(R.string.account_auth_recover_sent, sentTo),
            color = Color.White.copy(alpha = 0.9f), style = MaterialTheme.typography.bodyLarge,
        )
        if (!state.recovered) {
            Note(R.drawable.bcr_tray, stringResource(R.string.account_auth_check_note), important = true)
            val label = stringResource(R.string.account_auth_recover_code)
            Group(label) {
                Field(
                    label, stringResource(R.string.account_auth_recover_code_hint), state.code, model::code,
                    KeyboardType.Number, ContentType.SmsOtpCode,
                )
            }
        }
        NewPassword(stringResource(R.string.account_auth_recover_password), state, model)
        state.error?.let { ErrorLine(it.text()) }
    }
}

@Composable
internal fun ContractStep(state: WelcomeState, model: WelcomeViewModel) {
    val contract = state.contract
    WelcomeScaffold(
        R.drawable.bcr_sign, stringResource(R.string.account_contract_title), model::back,
        actions = {
            if (contract != null) {
                BcrButton(
                    stringResource(R.string.account_contract_sign), model::signContract,
                    kind = BcrButtonKind.Important, enabled = state.contractAccepted, working = state.working,
                )
            } else if (state.error != null) {
                BcrButton(
                    stringResource(R.string.account_retry), model::loadContract, kind = BcrButtonKind.Important,
                )
            }
            BcrButton(
                stringResource(
                    if (state.contractUnavailable) R.string.account_auth_continue else R.string.account_claim_later,
                ),
                model::skipContract,
                kind = if (state.contractUnavailable) BcrButtonKind.Important else BcrButtonKind.Secondary,
                enabled = !state.working,
            )
        },
    ) {
        if (contract != null) {
            val shape = MaterialTheme.shapes.medium
            SelectionContainer(Modifier.fillMaxWidth().background(BcrColors.Raised, shape).padding(BcrSpace.Md)) {
                Text(
                    contract.body.orEmpty(), color = Color.White.copy(alpha = 0.85f),
                    style = MaterialTheme.typography.bodySmall,
                )
            }
            Row(
                Modifier.fillMaxWidth().toggleable(
                    state.contractAccepted, enabled = !state.working, role = Role.Switch,
                    onValueChange = model::acceptContract,
                ).heightIn(min = BcrSpace.Target),
                horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    stringResource(R.string.account_contract_accept), Modifier.weight(1f),
                    style = MaterialTheme.typography.labelLarge,
                )
                BcrSwitch(state.contractAccepted)
            }
        } else if (state.contractUnavailable) {
            Note(R.drawable.bcr_clock, stringResource(R.string.account_contract_unavailable))
        } else if (state.error == null) {
            val loading = stringResource(R.string.account_loading)
            CircularProgressIndicator(
                Modifier.align(Alignment.CenterHorizontally).semantics { contentDescription = loading },
                color = Color.White,
            )
        }
        state.error?.let { ErrorLine(it.text()) }
    }
}
