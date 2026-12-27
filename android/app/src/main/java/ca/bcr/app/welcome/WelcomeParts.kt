package ca.bcr.app.welcome

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import ca.bcr.app.R
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.BcrTitle

private val fieldShape = RoundedCornerShape(14.dp)

/**
 * Gabarit des étapes : retour, icône, titre, contenu et boutons en bas. Si la hauteur manque
 * (clavier, paysage, grand texte), les boutons suivent le contenu au lieu de le cacher.
 */
@Composable
internal fun WelcomeScaffold(
    @DrawableRes icon: Int,
    title: String,
    onBack: (() -> Unit)?,
    lead: String? = null,
    actions: @Composable ColumnScope.() -> Unit,
    content: @Composable ColumnScope.() -> Unit,
) {
    BoxWithConstraints(
        Modifier.fillMaxSize().background(Color.Black).safeDrawingPadding(),
        contentAlignment = Alignment.TopCenter,
    ) {
        val pinned = maxHeight >= 420.dp * LocalDensity.current.fontScale
        Column(Modifier.widthIn(max = BcrSpace.MaxWidth).fillMaxSize()) {
            if (onBack != null) BackButton(onBack)
            Column(
                Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(BcrSpace.Lg),
                verticalArrangement = Arrangement.spacedBy(BcrSpace.Xl),
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
                    IconTile(icon, 56)
                    BcrTitle(title.uppercase())
                    if (lead != null) {
                        Text(lead, color = BcrColors.Soft, style = MaterialTheme.typography.bodyLarge)
                    }
                }
                content()
                if (!pinned) Actions(actions)
            }
            if (pinned) {
                Box(Modifier.padding(horizontal = BcrSpace.Lg).padding(top = BcrSpace.Md, bottom = BcrSpace.Sm)) {
                    Actions(actions)
                }
            }
        }
    }
}

@Composable
private fun Actions(actions: @Composable ColumnScope.() -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm), content = actions)
}

@Composable
internal fun BackButton(onBack: () -> Unit) {
    val label = stringResource(R.string.account_back)
    Box(
        Modifier.padding(start = BcrSpace.Lg, top = BcrSpace.Sm).size(BcrSpace.Target).clip(CircleShape)
            .background(BcrColors.Chrome).border(1.dp, BcrColors.Hairline, CircleShape)
            .clickable(onClickLabel = label, onClick = onBack),
        contentAlignment = Alignment.Center,
    ) {
        Icon(painterResource(R.drawable.bcr_back), label, Modifier.size(22.dp))
    }
}

@Composable
internal fun IconTile(@DrawableRes icon: Int, side: Int, tint: Color = BcrColors.Action) {
    Box(
        Modifier.size(side.dp).background(BcrColors.Pill, RoundedCornerShape((side / 3.5f).dp)),
        contentAlignment = Alignment.Center,
    ) {
        Icon(painterResource(icon), null, Modifier.size((side * 0.5f).dp), tint)
    }
}

@Composable
internal fun Group(label: String, content: @Composable ColumnScope.() -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
        Text(
            label.uppercase(), color = BcrColors.Soft,
            style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold, letterSpacing = 1.2.sp),
        )
        content()
    }
}

/** [label] est lu avec le champ. [secret] masque la saisie et la garde hors du clavier prédictif. */
@Composable
internal fun Field(
    label: String,
    hint: String,
    value: String,
    onChange: (String) -> Unit,
    keyboard: KeyboardType = KeyboardType.Text,
    content: ContentType? = null,
    last: Boolean = false,
    capitals: KeyboardCapitalization = KeyboardCapitalization.None,
    onDone: () -> Unit = {},
) {
    val secret = keyboard == KeyboardType.Password
    BasicTextField(
        value = value,
        onValueChange = onChange,
        singleLine = true,
        textStyle = MaterialTheme.typography.bodyLarge.copy(color = Color.White),
        cursorBrush = SolidColor(BcrColors.Accent),
        visualTransformation = if (secret) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardOptions = KeyboardOptions(
            capitalization = capitals,
            autoCorrectEnabled = false,
            keyboardType = keyboard,
            imeAction = if (last) ImeAction.Done else ImeAction.Next,
        ),
        keyboardActions = KeyboardActions(onDone = {
            defaultKeyboardAction(ImeAction.Done)
            onDone()
        }),
        modifier = Modifier.fillMaxWidth().semantics {
            contentDescription = if (label == hint) label else "$label, $hint"
            if (content != null) contentType = content
        },
        decorationBox = { field ->
            Box(
                Modifier.heightIn(min = 52.dp).background(BcrColors.Pill, fieldShape)
                    .padding(horizontal = BcrSpace.Lg, vertical = BcrSpace.Md),
                contentAlignment = Alignment.CenterStart,
            ) {
                if (value.isEmpty()) Text(hint, color = BcrColors.Soft, style = MaterialTheme.typography.bodyLarge)
                field()
            }
        },
    )
}

@Composable
internal fun Note(@DrawableRes icon: Int, text: String, important: Boolean = false) {
    Row(
        Modifier.fillMaxWidth().background(BcrColors.Raised, fieldShape)
            .then(if (important) Modifier.border(1.dp, BcrColors.Action, fieldShape) else Modifier)
            .padding(BcrSpace.Md),
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md),
    ) {
        Icon(painterResource(icon), null, Modifier.size(20.dp), BcrColors.Action)
        Text(
            text, color = Color.White.copy(alpha = if (important) 1f else 0.85f),
            style = if (important) MaterialTheme.typography.labelLarge else MaterialTheme.typography.bodySmall,
        )
    }
}

/** Annoncé par le lecteur d’écran dès qu’il apparaît. */
@Composable
internal fun ErrorLine(text: String) {
    Row(
        Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
    ) {
        Icon(painterResource(R.drawable.bcr_alert), null, Modifier.size(16.dp), BcrColors.Accent)
        Text(text, color = BcrColors.Accent, style = MaterialTheme.typography.bodySmall)
    }
}

@Composable
internal fun Rule(text: String) = BcrCaption(text)
