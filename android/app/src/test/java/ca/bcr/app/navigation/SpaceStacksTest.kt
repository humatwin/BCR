package ca.bcr.app.navigation

import androidx.navigation3.runtime.NavKey
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test

class SpaceStacksTest {
    private data class Route(val level: Int) : NavKey

    private fun SpaceStacks<Route>.open(level: Int) = push(current, Route(level))

    @Test
    fun fiveDifferentRootsStartOnHome() {
        val state = SpaceStacks<Route>()
        assertEquals(
            listOf(Space.Home, Space.Rankings, Space.Me, Space.Tournaments, Space.More),
            Space.entries,
        )
        val roots = Space.entries.map { state.stack(it).single() }
        assertEquals(5, roots.map { it.id }.distinct().size)
        roots.forEach { assertNull(it.route) }
        assertEquals(Space.Home, state.selected)
        assertSame(state, state.back(state.current))
    }

    @Test
    fun switchingSpacesPreservesEveryPathUntilTheCentreIsPressed() {
        var state = SpaceStacks<Route>()
        Space.entries.forEach { space -> state = state.select(space).open(1).open(2) }
        val paths = Space.entries.associateWith { state.stack(it) }
        paths.values.forEach { path ->
            assertEquals(listOf(null, Route(1), Route(2)), path.map { it.route })
        }
        assertEquals(15, paths.values.flatten().map { it.id }.distinct().size)

        Space.entries.filterNot { it == Space.Me }.forEach { space ->
            state = state.select(space)
            assertEquals(paths.getValue(space).last(), state.current)
            assertSame(state, state.select(space))
        }

        state = state.select(Space.Me)
        assertEquals(Space.Me, state.selected)
        assertEquals(paths.getValue(Space.Me).first(), state.stack(Space.Me).single())
        Space.entries.filterNot { it == Space.Me }.forEach { space ->
            assertEquals(paths.getValue(space), state.stack(space))
        }
    }

    @Test
    fun pressingCentreAgainResetsOnlyTheCurrentPath() {
        val state = SpaceStacks<Route>().open(1).select(Space.Me).open(2).open(3)
        val reset = state.select(Space.Me)
        assertEquals(Space.Me, reset.selected)
        assertNull(reset.current.route)
        assertEquals(1, reset.stack(Space.Me).size)
        assertEquals(state.stack(Space.Home), reset.stack(Space.Home))
    }

    @Test
    fun backPopsOneEntryThenReturnsThroughHomeWithoutDroppingItsPath() {
        val home = SpaceStacks<Route>().open(1)
        var state = home.select(Space.Rankings).open(2).open(3)
        state = state.back(state.current)
        assertEquals(Route(2), state.current.route)
        assertEquals(Space.Rankings, state.selected)
        state = state.back(state.current)
        assertNull(state.current.route)
        assertEquals(Space.Rankings, state.selected)
        state = state.back(state.current)
        assertEquals(Space.Home, state.selected)
        assertEquals(home.current, state.current)
        state = state.back(state.current)
        assertNull(state.current.route)
        assertSame(state, state.back(state.current))
    }

    @Test
    fun actionsFromAHiddenOrPoppedEntryAreIgnored() {
        val home = SpaceStacks<Route>().open(1)
        val other = home.select(Space.More).open(1)
        assertSame(other, other.push(home.current, Route(2)))
        assertSame(other, other.back(home.current))

        val returned = other.back(other.current)
        assertSame(returned, returned.back(other.current))
        assertSame(returned, returned.push(other.current, Route(2)))
    }

    @Test
    fun aRequestFromOutsideReplacesOnlyItsOwnTab() {
        val before = SpaceStacks<Route>().open(1).select(Space.Rankings).open(2)
        val edition = before.open(Space.Home, Route(3))
        assertEquals(Space.Home, edition.selected)
        assertEquals(listOf(null, Route(3)), edition.stack(Space.Home).map { it.route })
        assertEquals(before.stack(Space.Rankings), edition.stack(Space.Rankings))
        val root = edition.open(Space.Rankings, null)
        assertEquals(Space.Rankings to 1, root.selected to root.stack(Space.Rankings).size)
        // Une visite fermée ne rend jamais son identifiant à la suivante.
        assertNotEquals(edition.current.id, root.open(Space.Home, Route(3)).current.id)
    }

    @Test
    fun identicalRoutesDoNotShareVisitsOrReusePoppedState() {
        val first = SpaceStacks<Route>().open(1)
        val second = first.open(1)
        assertNotEquals(first.current.id, second.current.id)
        val again = second.back(second.current).open(1)
        assertNotEquals(second.current.id, again.current.id)
        assertSame(again, again.back(second.current))
        assertEquals(first.current, again.back(again.current).current)
    }
}
