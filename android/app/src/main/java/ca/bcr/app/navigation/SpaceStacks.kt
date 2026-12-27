package ca.bcr.app.navigation

import androidx.navigation3.runtime.NavKey
import kotlinx.serialization.Serializable

@Serializable
enum class Space { Home, Rankings, Me, Tournaments, More }

// L'identifiant distingue deux visites d'une même destination, même entre deux onglets.
// Il ne contient aucune donnée de la route.
@Serializable
internal data class Visit<T : NavKey>(val id: String, val route: T?) : NavKey

/** Les cinq piles et l'onglet actif se sauvegardent en un seul état. */
@Serializable
internal data class SpaceStacks<T : NavKey>(
    val selected: Space = Space.Home,
    private val stacks: Map<Space, List<Visit<T>>> = Space.entries.associateWith {
        listOf(Visit<T>(it.name, null))
    },
    private val nextId: Long = 0,
) {
    fun stack(space: Space): List<Visit<T>> = stacks.getValue(space)

    val current: Visit<T> get() = stack(selected).last()

    fun select(space: Space): SpaceStacks<T> {
        // Le bouton central revient à la racine, y compris depuis un autre onglet.
        if (space == Space.Me && stack(space).size > 1) {
            return copy(selected = space, stacks = stacks + (space to stack(space).take(1)))
        }
        return if (space == selected) this else copy(selected = space)
    }

    /** Écran demandé hors de l’app : l’onglet repart de sa racine, les autres ne bougent pas. */
    fun open(space: Space, route: T?): SpaceStacks<T> {
        val path = stack(space).take(1) + listOfNotNull(route?.let { Visit(nextId.toString(), it) })
        return copy(selected = space, stacks = stacks + (space to path), nextId = nextId + 1)
    }

    fun push(from: Visit<T>, route: T): SpaceStacks<T> {
        // Une action de la vue sortante ne doit jamais modifier la pile qui vient de s'ouvrir.
        if (from != current) return this
        val path = stack(selected) + Visit(nextId.toString(), route)
        return copy(stacks = stacks + (selected to path), nextId = nextId + 1)
    }

    fun back(from: Visit<T>): SpaceStacks<T> {
        if (from != current) return this
        val path = stack(selected)
        if (path.size == 1) return select(Space.Home)
        return copy(stacks = stacks + (selected to path.dropLast(1)))
    }
}
