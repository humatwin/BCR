package ca.bcr.app.journal

import ca.bcr.app.FakeSport
import ca.bcr.app.Loop
import ca.bcr.app.data.BcrJson
import ca.bcr.app.data.LocalizedName
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class JournalTest {
    @get:Rule internal val loop = Loop()
    private val title = LocalizedName("Titre", "Title")

    @Test fun theCardFollowsTheNews() {
        val next = JournalHome.Next(3, title)
        fun latest(fresh: Boolean, month: String = "2026-12-01") = JournalHome.Latest(month, title, fresh)
        assertNull(JournalHome().card)
        assertTrue(JournalHome(next, latest(true)).card is JournalHome.Card.Fresh)
        assertEquals(JournalHome.Card.Countdown(next, true), JournalHome(next, latest(false)).card)
        assertEquals(JournalHome.Card.Countdown(next, false), JournalHome(next).card)
        assertTrue(JournalHome(null, latest(false)).card is JournalHome.Card.Older)
        assertNull(JournalHome(null, latest(true, "2026-12-15")).card)
    }

    @Test fun monthsAreCheckedBeforeAnyRequest() {
        assertTrue(JournalMonth.isValid("2026-12-01"))
        for (bad in listOf(null, "", "2026-13-01", "2026-12-02", "2024-12-01", "2026-12", "2026-12-01x")) assertFalse(JournalMonth.isValid(bad))
    }

    @Test fun anUnreadableElementDoesNotHideTheEdition() {
        val edition = BcrJson.decodeFromString(
            JournalEdition.serializer(),
            """{"month":"2026-12-01","month_name":{"fr":"a","en":"a"},"title":{"fr":"t","en":"t"},"mentions":[null,{"type":"x"},
                {"type":"closest_match","title":{"fr":"m","en":"m"},"games":[[21,19]],"players":[{"id_bcr":"1","name":"A"},null]}],"rankings":null}""",
        )
        val mention = edition.mentions.single()
        assertEquals(1, mention.players.size)
        // Un joueur retiré : l’app ne devine pas les côtés.
        assertNull(mention.sides)
    }

    @Test fun anEditionIsReadInOneRequestThenItsFaces() {
        val model = EditionViewModel(loop.rig.client, loop.services.people, "2026-12-01")
        loop.until { model.state.value is EditionState.Ready }
        val edition = (model.state.value as EditionState.Ready).edition
        assertEquals(listOf(2, 1), edition.groups.map { it.size })
        assertEquals(FakeSport.id(2), edition.mentions.last().sides!!.first.single().id)
        loop.until { loop.server.calls.size == 3 }
        loop.settle()
        assertEquals(1, loop.server.count("bcr_journal_edition_v1"))
        assertEquals(3, loop.server.calls.size)
    }

    @Test fun aMissingEditionIsNotAFailure() {
        val model = EditionViewModel(loop.rig.client, loop.services.people, "2027-01-01")
        loop.until { model.state.value == EditionState.Missing }
        loop.server.before = { 500 to "" }
        model.load()
        loop.until { model.state.value is EditionState.Failed }
    }

    @Test fun theArchiveStopsOnAShortPage() {
        val model = ArchiveViewModel(loop.rig.client, loop.services.people)
        loop.until { model.issues.value.head != null }
        assertEquals(2, model.issues.value.items.size)
        assertNull(model.issues.value.next)
    }
}
