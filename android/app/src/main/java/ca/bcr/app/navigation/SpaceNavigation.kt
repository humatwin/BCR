package ca.bcr.app.navigation

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSerializable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.navigation3.rememberViewModelStoreNavEntryDecorator
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.runtime.NavKey
import androidx.navigation3.runtime.rememberDecoratedNavEntries
import androidx.navigation3.runtime.rememberSaveableStateHolderNavEntryDecorator
import androidx.navigation3.ui.NavDisplay
import kotlinx.serialization.KSerializer

/**
 * L'hôte fournit une famille de clés sérialisables, la barre et les écrans.
 * Une racine reçoit une route nulle et aucune flèche. Les clés doivent se limiter aux
 * identifiants nécessaires à la navigation, sans contenu privé ni jeton.
 */
@Composable
fun <T : NavKey> SpaceNavigation(
    routeSerializer: KSerializer<T>,
    bar: @Composable (Space, (Space) -> Unit) -> Unit,
    modifier: Modifier = Modifier,
    /** Onglet et écran demandés par une alerte ou un widget. */
    jump: Pair<Space, T?>? = null,
    onJump: () -> Unit = {},
    content: @Composable (space: Space, route: T?, push: (T) -> Unit, back: (() -> Unit)?) -> Unit,
) {
    var state by rememberSerializable(stateSerializer = SpaceStacks.serializer(routeSerializer)) {
        mutableStateOf(SpaceStacks<T>())
    }
    val render by rememberUpdatedState(content)
    val jumped by rememberUpdatedState(onJump)
    LaunchedEffect(jump) {
        jump?.let { (space, route) ->
            state = state.open(space, route)
            jumped()
        }
    }

    // Chaque pile garde ses propres états Compose et ViewModels, même hors écran.
    val entries = Space.entries.associateWith { space ->
        key(space) {
            rememberDecoratedNavEntries(
                backStack = state.stack(space),
                entryDecorators = listOf(
                    rememberSaveableStateHolderNavEntryDecorator<Visit<T>>(),
                    rememberViewModelStoreNavEntryDecorator<Visit<T>>(),
                ),
            ) { visit ->
                NavEntry(visit, contentKey = visit.id) {
                    val back: (() -> Unit)? = if (visit.route == null) null else {
                        { state = state.back(visit) }
                    }
                    render(space, visit.route, { route -> state = state.push(visit, route) }, back)
                }
            }
        }
    }

    // Depuis la racine d'un autre espace, le geste système retrouve l'Accueil tel que laissé.
    // À la racine d'Accueil, NavDisplay laisse le système gérer la sortie.
    val selected = state.selected
    val current = state.current
    val home = entries.getValue(Space.Home)
    // La hauteur du clavier vaut zéro avant la première mesure. Sa visibilité vaut « vrai », ce qui
    // cachait la barre pendant une image à l’ouverture.
    val keyboard = WindowInsets.ime
    val density = LocalDensity.current
    val typing by remember(keyboard, density) { derivedStateOf { keyboard.getBottom(density) > 0 } }
    val visible = if (selected == Space.Home) home else home + entries.getValue(selected)
    Box(modifier.fillMaxSize().safeDrawingPadding(), contentAlignment = Alignment.TopCenter) {
        // Ni Column ni weight : sur Android 8, leur partage de la hauteur rend parfois zéro pour les
        // pages, et l’app reste vide. Voir `docs/DECISIONS.md`.
        Layout(
            content = {
                Box { NavDisplay(entries = visible, modifier = Modifier.fillMaxSize(), onBack = { state = state.back(current) }) }
                Box { if (!typing) bar(selected) { space -> state = state.select(space) } }
            },
            modifier = Modifier.widthIn(max = 720.dp).fillMaxSize(),
        ) { (pages, tabs), space ->
            val foot = tabs.measure(space.copy(minHeight = 0))
            val body = pages.measure(Constraints.fixed(space.maxWidth, (space.maxHeight - foot.height).coerceAtLeast(0)))
            layout(space.maxWidth, space.maxHeight) {
                body.place(0, 0)
                foot.place(0, body.height)
            }
        }
    }
}
