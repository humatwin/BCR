package ca.bcr.app.design

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import ca.bcr.app.R
import java.util.Locale

/** Langue réellement affichée, y compris juste après un changement dans l’app. */
@Composable
internal fun currentLocale(): Locale = LocalConfiguration.current.locales[0]

internal val Locale.english: Boolean get() = language == "en"

/** Écran ouvert depuis un onglet : flèche de retour, titre centré, puis le contenu. */
@Composable
internal fun BcrPage(
    title: String,
    onBack: () -> Unit,
    action: @Composable () -> Unit = {},
    content: @Composable BoxScope.() -> Unit,
) {
    BcrPage(title, R.drawable.bcr_back, stringResource(R.string.account_back), onBack, action = action, content = content)
}

@Composable
internal fun BcrPage(
    title: String,
    @DrawableRes icon: Int,
    label: String,
    onIcon: () -> Unit,
    tint: Color = Color.White,
    /** Un ou deux boutons à droite du titre, de la taille d’une cible. */
    action: @Composable () -> Unit = {},
    content: @Composable BoxScope.() -> Unit,
) {
    Column(Modifier.fillMaxSize().background(Color.Black).safeDrawingPadding()) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = BcrSpace.Lg, vertical = BcrSpace.Sm),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            BcrRound(icon, label, tint, onIcon)
            Text(
                title, Modifier.weight(1f).padding(horizontal = BcrSpace.Sm).semantics { heading() },
                style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center,
            )
            Row(Modifier.widthIn(min = BcrSpace.Target)) { action() }
        }
        Box(Modifier.weight(1f).fillMaxWidth(), content = content)
    }
}

@Composable
internal fun BcrRound(@DrawableRes icon: Int, label: String, tint: Color = Color.White, onClick: () -> Unit) {
    Box(
        Modifier.size(BcrSpace.Target).clip(CircleShape).background(BcrColors.Chrome)
            .border(1.dp, BcrColors.Hairline, CircleShape).clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { Icon(painterResource(icon), label, Modifier.size(22.dp), tint) }
}

/** Grand titre centré d’un onglet. */
@Composable
internal fun BcrHeading(text: String, modifier: Modifier = Modifier) {
    Text(
        text.uppercase(), modifier.fillMaxWidth().padding(top = BcrSpace.Xl, bottom = BcrSpace.Sm).semantics { heading() },
        style = MaterialTheme.typography.displayLarge, textAlign = TextAlign.Center,
    )
}

@Composable
internal fun BcrSection(text: String, modifier: Modifier = Modifier) {
    Text(text.uppercase(), modifier.semantics { heading() }, style = MaterialTheme.typography.displayMedium)
}

@Composable
internal fun BcrSubsection(text: String, modifier: Modifier = Modifier) {
    Text(
        text, modifier.semantics { heading() },
        style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold),
    )
}

/** Petit surtitre en majuscules. */
@Composable
internal fun BcrEyebrow(text: String, modifier: Modifier = Modifier, color: Color = BcrColors.Soft) {
    Text(
        text.uppercase(), modifier, color = color,
        style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Bold),
    )
}

@Composable
internal fun BcrLine() = HorizontalDivider(color = BcrColors.Hairline)

/** État vide : ce n’est pas une panne. */
@Composable
internal fun BcrEmpty(@DrawableRes icon: Int, title: String, message: String, modifier: Modifier = Modifier) {
    Column(
        modifier.fillMaxWidth().background(BcrColors.Raised, RoundedCornerShape(22.dp))
            .padding(horizontal = BcrSpace.Section, vertical = 56.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(BcrSpace.Md),
    ) {
        Icon(painterResource(icon), null, Modifier.size(38.dp), Color.White.copy(alpha = 0.9f))
        Text(title, style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
        Text(
            message, color = Color.White.copy(alpha = 0.8f),
            style = MaterialTheme.typography.bodyLarge, textAlign = TextAlign.Center,
        )
    }
}

@Composable
internal fun BcrFailure(message: String, modifier: Modifier = Modifier, onRetry: () -> Unit) {
    Column(
        modifier.fillMaxWidth().background(BcrColors.Raised, MaterialTheme.shapes.medium).padding(BcrSpace.Section),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(BcrSpace.Md),
    ) {
        Icon(painterResource(R.drawable.bcr_alert), null, Modifier.size(30.dp))
        Text(
            message, Modifier.semantics { liveRegion = LiveRegionMode.Polite },
            style = MaterialTheme.typography.bodyLarge, textAlign = TextAlign.Center,
        )
        BcrButton(stringResource(R.string.retry), onRetry, Modifier.widthIn(max = 220.dp), BcrButtonKind.Important)
    }
}

/** Silhouette des lignes attendues. Immobile : rien ne clignote si l’animation est réduite. */
@Composable
internal fun BcrSkeleton(rows: Int, modifier: Modifier = Modifier) {
    val label = stringResource(R.string.state_loading)
    Column(
        modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = label },
        verticalArrangement = Arrangement.spacedBy(BcrSpace.Lg),
    ) {
        repeat(rows) { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically) {
                Bone(24.dp, 18.dp)
                Bone(46.dp, 46.dp, 23.dp)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
                    Bone(listOf(148, 112, 164, 124, 136)[row % 5].dp, 14.dp)
                    Bone(72.dp, 10.dp)
                }
                Bone(44.dp, 16.dp)
            }
        }
    }
}

@Composable
private fun Bone(width: Dp, height: Dp, radius: Dp = 6.dp) =
    Spacer(Modifier.size(width, height).background(BcrColors.Pill, RoundedCornerShape(radius)))

@Composable
internal fun BcrLoading(modifier: Modifier = Modifier) {
    val label = stringResource(R.string.state_loading)
    Box(modifier.fillMaxWidth().heightIn(min = 160.dp), contentAlignment = Alignment.Center) {
        CircularProgressIndicator(Modifier.size(36.dp).semantics { contentDescription = label }, Color.White, 3.dp)
    }
}

/** « Afficher plus ». Après un échec, la liste reste et le même bouton réessaie. */
@Composable
internal fun BcrMore(loading: Boolean, failed: Boolean, onMore: () -> Unit) {
    Column(
        Modifier.fillMaxWidth().padding(vertical = BcrSpace.Sm),
        verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
    ) {
        if (failed) {
            Text(
                stringResource(R.string.list_more_failed),
                Modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite },
                color = BcrColors.Accent, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center,
            )
        }
        BcrButton(
            stringResource(if (failed) R.string.retry else R.string.list_more), onMore,
            kind = BcrButtonKind.Secondary, working = loading,
        )
    }
}

@Composable
internal fun BcrSearchField(hint: String, text: String, modifier: Modifier = Modifier, onText: (String) -> Unit) {
    val focus = LocalFocusManager.current
    Row(
        modifier.fillMaxWidth().heightIn(min = 52.dp).background(BcrColors.Pill, CircleShape)
            .padding(start = BcrSpace.Lg, end = BcrSpace.Xs),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(R.drawable.bcr_search), null, Modifier.size(20.dp), BcrColors.Soft)
        BasicTextField(
            text, onText,
            Modifier.weight(1f).padding(horizontal = BcrSpace.Md, vertical = BcrSpace.Md)
                .semantics { contentDescription = hint },
            textStyle = MaterialTheme.typography.bodyLarge.copy(color = Color.White),
            singleLine = true,
            cursorBrush = SolidColor(BcrColors.Accent),
            keyboardOptions = KeyboardOptions(
                capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Search,
            ),
            keyboardActions = KeyboardActions(onSearch = { focus.clearFocus() }),
            decorationBox = { field ->
                Box {
                    if (text.isEmpty()) {
                        Text(
                            hint, Modifier.clearAndSetSemantics {},
                            color = BcrColors.Soft, style = MaterialTheme.typography.bodyLarge,
                        )
                    }
                    field()
                }
            },
        )
        if (text.isNotEmpty()) {
            Box(
                Modifier.size(BcrSpace.Target).clip(CircleShape).clickable(role = Role.Button) { onText("") },
                contentAlignment = Alignment.Center,
            ) { Icon(painterResource(R.drawable.bcr_close), stringResource(R.string.search_clear), Modifier.size(20.dp), BcrColors.Soft) }
        }
    }
}

/** Choix unique dans un menu ancré à [anchor]. Les libellés sont lus avant d’ouvrir la fenêtre. */
@Composable
internal fun <T> BcrMenu(
    options: List<Pair<T, String>>,
    selected: T,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    anchor: @Composable (open: () -> Unit) -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        anchor { open = true }
        DropdownMenu(open, { open = false }, containerColor = BcrColors.Chrome, shape = MaterialTheme.shapes.medium) {
            for ((value, label) in options) {
                val active = value == selected
                DropdownMenuItem(
                    text = { Text(label, color = Color.White, style = MaterialTheme.typography.bodyLarge) },
                    onClick = {
                        open = false
                        onSelect(value)
                    },
                    modifier = Modifier.semantics { this.selected = active; role = Role.RadioButton },
                    trailingIcon = if (active) {
                        { Icon(painterResource(R.drawable.bcr_check), null, Modifier.size(18.dp), BcrColors.Accent) }
                    } else null,
                )
            }
        }
    }
}

/** Pastille de filtre. Rouge si le choix n’est pas celui par défaut. */
@Composable
internal fun <T> BcrFilter(
    name: String,
    label: String,
    options: List<Pair<T, String>>,
    selected: T,
    active: Boolean,
    onSelect: (T) -> Unit,
) {
    val spoken = stringResource(R.string.sport_choose_state, name, label)
    BcrMenu(options, selected, onSelect) { open ->
        Box(
            Modifier.heightIn(min = BcrSpace.Target).clickable(role = Role.DropdownList, onClick = open)
                .clearAndSetSemantics { contentDescription = spoken; role = Role.DropdownList; clickable(open) },
            contentAlignment = Alignment.Center,
        ) {
            Row(
                Modifier.heightIn(min = 36.dp).background(if (active) BcrColors.Action else BcrColors.Pill, CircleShape)
                    .padding(horizontal = BcrSpace.Md),
                horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(label, style = MaterialTheme.typography.labelLarge, maxLines = 1)
                Icon(painterResource(R.drawable.bcr_expand), null, Modifier.size(14.dp))
            }
        }
    }
}

private fun androidx.compose.ui.semantics.SemanticsPropertyReceiver.clickable(action: () -> Unit) {
    this[androidx.compose.ui.semantics.SemanticsActions.OnClick] =
        androidx.compose.ui.semantics.AccessibilityAction(null) { action(); true }
}

/** Carte rouge avec terrain en filigrane, commune à l’accueil et à Ma fiche. */
@Composable
internal fun BcrHero(modifier: Modifier = Modifier, back: Brush = BcrColors.Hero, content: @Composable BoxScope.() -> Unit) {
    val shape = MaterialTheme.shapes.large
    Box(
        modifier.fillMaxWidth().clip(shape).background(back)
            .border(1.dp, Color.White.copy(alpha = 0.12f), shape),
        content = content,
    )
}

/** Terrain à sa pleine taille, que la carte découpe comme sur l’iPhone. */
@Composable
internal fun BoxScope.BcrHeroCourt() {
    Box(Modifier.matchParentSize().wrapContentSize(Alignment.TopEnd, unbounded = true)) {
        BcrCourt(Modifier.offset(60.dp, (-40).dp), 190.dp)
    }
}

/** À partir de 150 %, une ligne serrée passe ses chiffres sous le nom au lieu de couper les mots. */
@Composable
internal fun largeText(): Boolean = LocalDensity.current.fontScale >= 1.5f
