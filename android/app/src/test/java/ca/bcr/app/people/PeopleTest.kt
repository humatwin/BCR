package ca.bcr.app.people

import ca.bcr.app.FakeSport
import ca.bcr.app.Loop
import ca.bcr.app.account.Follower
import ca.bcr.app.account.Mode
import ca.bcr.app.data.Person
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class PeopleTest {
    @get:Rule internal val loop = Loop()
    private val server get() = loop.server
    private val people get() = loop.services.people
    private val favorites get() = loop.services.favorites
    private fun kept() = runBlocking { favorites.players.first() }
    private fun player(n: Int) = Person(FakeSport.id(n), FakeSport.name(n))

    // Recherche

    @Test fun searchWaitsForTwoLettersAndAPause() {
        val model = PlayersViewModel(loop.rig.client, people)
        model.type(" a ")
        loop.advance(1_000)
        loop.settle()
        assertEquals(0, server.count("bcr_find_profiles_v1"))
        model.type("al")
        loop.advance(200)
        model.type("ali")
        loop.advance(299)
        loop.settle()
        assertEquals(0, server.count("bcr_find_profiles_v1"))
        loop.advance(2)
        loop.until { model.results.value.head != null }
        // Une espace ajoutée ne relance rien.
        model.type("ali ")
        loop.advance(1_000)
        loop.settle()
        assertEquals(listOf("ali"), server.calls.toList().filter { it.name == "bcr_find_profiles_v1" }.map { it.body.getValue("p_query").jsonPrimitive.content })
        assertEquals(30, model.results.value.items.size)
        model.more()
        loop.until { model.results.value.items.size == 34 }
        assertEquals(null, model.results.value.next)
        model.type("a")
        loop.settle()
        assertTrue(model.results.value.items.isEmpty())
    }

    // Avatars et Élite

    @Test fun facesAreReadByBatchesAndOnlyOnce() {
        people.show((1..150).map(FakeSport::id) + listOf(null, FakeSport.id(1)))
        loop.until { server.count("bcr_avatars_v1") == 2 && server.count("bcr_elite_players_v1") == 2 }
        assertTrue(server.calls.toList().all { it.body.getValue("p_players").jsonArray.size <= 100 })
        loop.until { people.faces.value.elite == setOf(FakeSport.id(1), FakeSport.id(7)) }
        people.show(listOf(FakeSport.id(1), FakeSport.id(150)))
        loop.settle()
        assertEquals(4, server.calls.size)
        loop.time.addAndGet(5 * 60_000)
        people.show(listOf(FakeSport.id(1)))
        loop.until { server.calls.size == 6 }
    }

    @Test fun onlyPicturesFromTheProjectAreAccepted() {
        val good = "/storage/v1/object/public/bcr-avatars/a.jpg"
        val urls = listOf(good, "https://essai.supabase.co$good", "https://ailleurs.ca$good", "http://essai.supabase.co$good", "/auth/v1/user", "/storage/v1/object/public/bcr-avatars/../../../../auth/v1/user")
        server.before = { call ->
            if (call.name != "bcr_avatars_v1") null else 200 to
                """{"items":[${urls.mapIndexed { i, url -> """{"id_bcr":"p$i","avatar_url":"$url"}""" }.joinToString(",")}]}"""
        }
        people.show(urls.indices.map { "p$it" })
        loop.until { people.faces.value.avatars.isNotEmpty() }
        assertEquals(setOf("p0", "p1"), people.faces.value.avatars.keys)
        assertEquals("https://essai.supabase.co$good", people.faces.value.avatars["p0"])
    }

    // Favoris

    private fun enterGuest() = runBlocking {
        loop.rig.store.refresh()
        loop.rig.store.continueAsGuest()
    }

    private fun signIn(email: String) = runBlocking {
        loop.rig.store.signIn(email, "motdepasse", Mode.Follower, Follower.Coach, "fr")
        loop.rig.store.finish()
    }

    @Test fun favoritesBelongToOneOwnerAndSurviveSignOut() {
        server.user("a@exemple.ca", "motdepasse", true, "coach")
        enterGuest()
        loop.until { favorites.toggle(player(1)); kept().isNotEmpty() }
        loop.until { loop.secrets.values["favorites.guest"]?.contains(FakeSport.id(1)) == true }
        signIn("a@exemple.ca")
        loop.until { kept().isEmpty() }
        loop.settle()
        favorites.toggle(player(2))
        favorites.toggle(player(3))
        loop.until { loop.secrets.values.any { (key, value) -> key != "favorites.guest" && FakeSport.id(3) in value } }
        runBlocking { loop.rig.store.signOut(false) }
        loop.until { kept().isEmpty() }
        signIn("a@exemple.ca")
        loop.until { kept().map { it.id } == listOf(FakeSport.id(2), FakeSport.id(3)) }
        runBlocking { loop.rig.store.signOut(true) }
        loop.settle()
        // Effacer un compte ne touche pas à la liste de l’invité.
        assertEquals(setOf("favorites.guest"), loop.secrets.values.keys.filter { it.startsWith("favorites.") }.toSet())
    }

    @Test fun aStarThatCouldNotBeSavedIsRemoved() {
        enterGuest()
        loop.until { favorites.toggle(player(1)); kept().isNotEmpty() }
        loop.until { loop.secrets.values.containsKey("favorites.guest") }
        loop.secrets.failWrites = true
        favorites.toggle(player(2))
        loop.until { kept().map { it.id } == listOf(FakeSport.id(1)) }
    }
}
