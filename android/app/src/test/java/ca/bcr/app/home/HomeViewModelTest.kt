package ca.bcr.app.home

import ca.bcr.app.FakeSport
import ca.bcr.app.Loop
import java.util.Base64
import kotlinx.coroutines.Dispatchers
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class HomeViewModelTest {
    @get:Rule internal val loop = Loop()
    private val server get() = loop.server
    private fun model() = HomeViewModel(loop.rig.client, loop.secrets, Dispatchers.IO, loop.time::get)
    private fun locales() = server.calls.toList().filter { it.name == "bcr_home_announcements_v1" }
        .map { it.body.getValue("p_locale").jsonPrimitive.content }

    @Test fun announcementsAreKeptFiveMinutesForTheirLanguage() {
        val model = model()
        model.show("fr")
        loop.until { model.state.value.announcements.size == 2 && server.count("bcr_journal_home_v1") == 1 }
        loop.until { model.state.value.journal.next != null && server.count("bcr_highlights_v1") == 1 }
        loop.settle()
        assertEquals(3, server.calls.size)
        loop.time.addAndGet(299_000)
        model.show("fr")
        loop.settle()
        assertEquals(3, server.calls.size)
        model.show("en")
        loop.until { model.state.value.announcements.singleOrNull()?.locale == "en" }
        assertEquals(listOf("fr", "en"), locales())
        // Le Journal porte les deux langues : il n’est pas relu.
        assertEquals(1, server.count("bcr_journal_home_v1"))
        loop.time.addAndGet(300_000)
        model.show("en")
        loop.until { locales().size == 3 && server.count("bcr_journal_home_v1") == 2 }
    }

    @Test fun anAnnouncementForAMissingFeatureStaysHidden() {
        server.before = {
            if (it.name == "bcr_home_announcements_v1") {
                200 to """{"items":[{"id":"${Announcement.Analyst}","title":"Analyse IA"},{"id":"a2","title":"Autre"}]}"""
            } else {
                null
            }
        }
        val model = model()
        model.show("fr")
        loop.until { model.state.value.announcements.isNotEmpty() }
        assertEquals(listOf("a2"), model.state.value.announcements.map { it.id })
    }

    @Test fun aLostReplyKeepsWhatIsKnown() {
        val model = model()
        model.show("fr")
        loop.until { model.state.value.announcements.size == 2 }
        server.before = { 500 to "{}" }
        model.refresh()
        assertTrue(model.state.value.refreshing)
        loop.until { !model.state.value.refreshing }
        assertEquals(2, model.state.value.announcements.size)
    }

    @Test fun onlyTheVisiblePhotoIsReadAndOnlyOnce() {
        val picture = byteArrayOf(1, 2, 3)
        server.before = {
            if (it.name == "bcr_announcement_photo_v1") 200 to """{"jpeg":"${Base64.getEncoder().encodeToString(picture)}"}""" else null
        }
        val model = model()
        model.showPhoto("p1")
        model.showPhoto("p1")
        loop.until { model.state.value.photos.isNotEmpty() }
        model.showPhoto("p1")
        loop.settle()
        assertEquals(1, server.count("bcr_announcement_photo_v1"))
        assertArrayEquals(picture, model.state.value.photos["p1"])
    }

    @Test fun aFreshEditionOpensOncePerDevice() {
        var month = "2026-12-01"
        server.before = {
            if (it.name == "bcr_journal_home_v1") 200 to """{"next":null,"latest":{"month":"$month","title":{"fr":"T","en":"T"},"fresh":true}}""" else null
        }
        val model = model()
        model.show("fr")
        loop.until { model.state.value.opening == month }
        model.opened()
        assertNull(model.state.value.opening)
        val later = model()
        later.show("fr")
        loop.until { later.state.value.journal.latest != null }
        loop.settle()
        assertNull(later.state.value.opening)
        month = "2027-01-01"
        val next = model()
        next.show("fr")
        loop.until { next.state.value.opening == "2027-01-01" }
    }

    @Test fun onlySecureWebLinksOpen() {
        fun web(target: String?, kind: String = "url") = Announcement("a", "t", link = Announcement.Link(kind, target)).web
        assertEquals("https://bcrapp.ca/a?b=1", web("https://bcrapp.ca/a?b=1"))
        for (bad in listOf(null, "", "http://bcrapp.ca", "javascript:alert(1)", "https://", "https://bcrapp.ca/a b", "https://bcrapp.ca@ailleurs.ca/", "intent://x")) {
            assertNull(bad, web(bad))
        }
        assertNull(web(FakeSport.id(1), "player"))
    }

    @Test fun onlyARealProfileLinkOpensAPlayer() {
        fun player(target: String?, kind: String = "player") = Announcement("a", "t", link = Announcement.Link(kind, target)).player
        assertEquals(FakeSport.id(7), player(FakeSport.id(7)))
        for (bad in listOf(null, "", "BCR-1", "https://bcrapp.ca", FakeSport.id(7) + "/x")) assertNull(bad, player(bad))
        assertNull(player(FakeSport.id(7), "event"))
    }

    @Test fun publishedHighlightsAreListedInOneRequest() {
        server.clips.published = 4
        val model = model()
        model.show("fr")
        loop.until { model.state.value.clips.size == 4 }
        loop.settle()
        // La liste seule : aucune signature, donc aucune demande par carte.
        assertEquals(1, server.calls.toList().count { "highlight" in it.name })
        // Un moment fort retiré disparaît à la lecture suivante.
        server.clips.published = 1
        model.refresh()
        loop.until { model.state.value.clips.size == 1 }
        server.before = { if (it.name == "bcr_highlights_v1") 200 to """{"items":[{"clip_id":"../x","title":{"fr":"T","en":"T"}},{"clip_id":3}]}""" else null }
        model.refresh()
        loop.until { model.state.value.clips.isEmpty() }
    }
}
