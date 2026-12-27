package ca.bcr.app.players

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import ca.bcr.app.R
import ca.bcr.app.design.BcrButton
import ca.bcr.app.design.BcrButtonKind
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrFailure
import ca.bcr.app.design.BcrLoading
import ca.bcr.app.design.BcrMenu
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.welcome.ErrorLine
import ca.bcr.app.welcome.Field
import ca.bcr.app.welcome.Group
import ca.bcr.app.welcome.Note
import ca.bcr.app.welcome.WelcomeScaffold
import ca.bcr.app.welcome.text

/** « Associe ta fiche » : nom et numéro exacts. [onLater] existe seulement à l’inscription. */
@Composable
internal fun ClaimScreen(model: ClaimViewModel, onDone: () -> Unit, onBack: (() -> Unit)?, onLater: (() -> Unit)? = null) {
    val state by model.state.collectAsStateWithLifecycle()
    val focus = LocalFocusManager.current
    LaunchedEffect(state.done) { if (state.done) onDone() }
    val submit = {
        focus.clearFocus()
        model.submit()
    }
    WelcomeScaffold(
        R.drawable.bcr_link, stringResource(R.string.claim_title), onBack, stringResource(R.string.claim_lead),
        actions = {
            BcrButton(
                stringResource(R.string.claim_action), submit, kind = BcrButtonKind.Important,
                enabled = state.ready, working = state.working,
            )
            if (onLater != null) {
                BcrButton(
                    stringResource(R.string.account_claim_later), onLater, kind = BcrButtonKind.Secondary, enabled = !state.working,
                )
            }
        },
    ) {
        val name = stringResource(R.string.claim_name)
        Group(name) {
            Field(name, stringResource(R.string.claim_name_hint), state.name, model::name, capitals = KeyboardCapitalization.Words)
        }
        val member = stringResource(R.string.claim_member)
        Group(member) {
            Field(
                member, stringResource(R.string.claim_member_hint), state.member, model::member,
                last = true, capitals = KeyboardCapitalization.Characters, onDone = submit,
            )
            BcrCaption(stringResource(R.string.claim_member_detail))
        }
        state.error?.let { ErrorLine(it.text()) }
    }
}

/** « Présente-toi » : tout est facultatif et modifiable plus tard. */
@Composable
internal fun AboutScreen(model: AboutViewModel, onDone: () -> Unit, onBack: (() -> Unit)?, onLater: (() -> Unit)? = null) {
    val state by model.state.collectAsStateWithLifecycle()
    val focus = LocalFocusManager.current
    LaunchedEffect(state.saved) { if (state.saved) onDone() }
    val save = {
        focus.clearFocus()
        model.save()
    }
    WelcomeScaffold(
        R.drawable.bcr_person, stringResource(if (onLater != null) R.string.about_title else R.string.about_section), onBack,
        stringResource(R.string.about_lead),
        actions = {
            BcrButton(
                stringResource(R.string.about_save), save, kind = BcrButtonKind.Important,
                enabled = state.ready && state.changed && state.valid, working = state.saving,
            )
            if (onLater != null) {
                BcrButton(
                    stringResource(R.string.account_claim_later), onLater, kind = BcrButtonKind.Secondary, enabled = !state.saving,
                )
            }
        },
    ) {
        val failure = state.failure
        when {
            failure != null -> BcrFailure(failure.text(), onRetry = model::load)
            !state.ready -> BcrLoading()
            else -> Questions(state, model, save)
        }
    }
}

@Composable
private fun Questions(state: AboutState, model: AboutViewModel, save: () -> Unit) {
    val draft = state.draft
    val age = stringResource(R.string.about_age)
    Group(age) {
        // Une valeur déjà enregistrée hors des choix reste visible.
        val ages = (About.Ages.toList() + listOfNotNull(draft.age)).distinct().sortedDescending()
        Choice(age, ages.map { it to stringResource(R.string.about_age_value, it) }, draft.age) { model.edit(draft.copy(age = it)) }
    }
    val city = stringResource(R.string.about_city)
    Group(city) {
        Field(
            city, stringResource(R.string.about_city_hint), draft.city, { model.edit(draft.copy(city = it)) },
            capitals = KeyboardCapitalization.Words,
        )
    }
    val since = stringResource(R.string.about_since)
    Group(since) {
        Choice(since, (model.year downTo About.FirstYear).map { it to "$it" }, draft.since) { model.edit(draft.copy(since = it)) }
    }
    val idol = stringResource(R.string.about_idol)
    Group(idol) {
        Field(
            idol, stringResource(R.string.about_idol_hint), draft.idol, { model.edit(draft.copy(idol = it)) },
            capitals = KeyboardCapitalization.Words,
        )
    }
    val style = stringResource(R.string.about_style)
    Group(style) {
        Field(
            style, stringResource(R.string.about_style_hint), draft.style, { model.edit(draft.copy(style = it)) },
            last = true, capitals = KeyboardCapitalization.Sentences, onDone = save,
        )
    }
    Note(R.drawable.bcr_eye, stringResource(R.string.about_visibility))
    if (!state.valid) ErrorLine(stringResource(R.string.about_invalid))
    state.error?.let { ErrorLine(it.text()) }
}

@Composable
private fun Choice(label: String, options: List<Pair<Int, String>>, selected: Int?, onSelect: (Int?) -> Unit) {
    val focus = LocalFocusManager.current
    val none = stringResource(R.string.about_none)
    val value = options.firstOrNull { it.first == selected }?.second ?: selected?.toString()
    val shown = value ?: stringResource(R.string.about_choose)
    BcrMenu(listOf<Pair<Int?, String>>(null to none) + options, selected, onSelect, Modifier.fillMaxWidth()) { open ->
        Row(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(BcrColors.Pill)
                .clickable(role = Role.DropdownList) {
                    focus.clearFocus()
                    open()
                }
                .semantics(mergeDescendants = true) { contentDescription = "$label, $shown" }
                .heightIn(min = 52.dp).padding(horizontal = BcrSpace.Lg, vertical = BcrSpace.Md),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                shown, Modifier.weight(1f), color = if (value == null) BcrColors.Soft else Color.White,
                style = MaterialTheme.typography.bodyLarge,
            )
            Icon(painterResource(R.drawable.bcr_expand), null, Modifier.size(20.dp), BcrColors.Soft)
        }
    }
}
