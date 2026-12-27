package ca.bcr.app.events

import ca.bcr.app.data.BcrJson
import ca.bcr.app.design.Format
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class EventsTest {
    private fun day(text: String) = LocalDate.parse(text)
    private fun event(start: String?, end: String?, id: String = "e", relation: String? = null) = EventSummary(id, id, start, end, null, relation)

    @Test fun datesDecideTheTiming() {
        val event = event("2026-12-12", "2026-12-14")
        assertEquals(Timing.Upcoming, event.timing(day("2026-12-11")))
        assertEquals(Timing.Ongoing, event.timing(day("2026-12-12")))
        assertEquals(Timing.Ongoing, event.timing(day("2026-12-14")))
        assertEquals(Timing.Finished, event.timing(day("2026-12-15")))
        assertEquals(Timing.Unknown, event(null, null).timing(day("2026-12-15")))
        // Fin absente, inconnue ou impossible : un seul jour.
        for (end in listOf(null, "9999-01-01", "2026-12-01", "?")) assertEquals(day("2026-12-12"), event("2026-12-12", end).last)
    }

    @Test fun winnersReplaceDaysFromTheFifteenthDay() {
        val event = event("2026-12-12", "2026-12-14")
        assertFalse(event.over(day("2026-12-28")))
        assertTrue(event.over(day("2026-12-29")))
        // Le passage à l’heure avancée, le 8 mars 2026, ne déplace pas la limite.
        val spring = event("2026-03-01", "2026-03-01")
        assertFalse(spring.over(day("2026-03-15")))
        assertTrue(spring.over(day("2026-03-16")))
    }

    @Test fun theNextDepartureComesFirstAndFarOnesWait() {
        val today = day("2026-12-27")
        val calendar = Calendar(
            listOf(event("2027-01-11", null, "J15"), event("2027-01-10", null, "J14"), event("2026-12-28", null, "demain"),
                event("2026-12-27", null, "aujourd’hui"), event("2026-12-01", null, "passé"), event(null, null, "sans date")), today,
        )
        assertEquals(listOf("demain", "J14"), calendar.upcoming.map { it.id })
        assertEquals(listOf("aujourd’hui", "passé", "sans date"), calendar.remaining.map { it.id })
        assertTrue(Calendar.isPartial(listOf(event("2026-12-28", null)), today))
        assertTrue(Calendar.isPartial(listOf(event("2026-12-01", null, relation = "played")), today))
        assertFalse(Calendar.isPartial(listOf(event("2026-12-28", null), event("2026-12-27", null)), today))
        assertFalse(Calendar.isPartial(emptyList(), today))
    }

    @Test fun drawsSortLikePeopleCount() =
        assertEquals(listOf("SM U9", "SM U11", "SM U19 A", "SM U19 B"), listOf("SM U19 B", "SM U11", "SM U19 A", "SM U9").sortedWith(Natural))

    @Test fun onlyACompleteTeamWins() {
        val detail = BcrJson.decodeFromString(
            EventDetail.serializer(),
            """{"event":{"id":"e","title":"t"},"draws":[
                {"draw":"SM","kind":"singles","champions":[{"id_bcr":"a","name":"A"}]},
                {"draw":"DM","kind":"doubles","champions":[{"id_bcr":"a","name":"A"},{"id_bcr":"b","name":"B"}]},
                {"draw":"retirée","kind":"doubles","champions":[{"id_bcr":"a","name":"A"},{"id_bcr":null,"name":null}]},
                {"draw":"nulle","kind":"doubles","champions":[{"id_bcr":"a","name":"A"},null]},
                {"draw":"exhibition","kind":"other","champions":[{"id_bcr":"a","name":"A"}]},
                {"draw":"doublon","kind":"doubles","champions":[{"id_bcr":"a","name":"A"},{"id_bcr":"a","name":"A"}]},
                {"draw":"sans finale","kind":"singles","champions":null}]}""",
        )
        assertEquals(listOf("DM", "SM"), detail.winners.map { it.draw })
    }

    @Test fun onlySafeIdentifiersOpen() {
        val id = "02195752-c500-45a8-9bff-5f8c20633615"
        assertEquals(id, eventId(" ${id.uppercase()} "))
        assertNull(eventId("$id&x=1"))
        assertNull(eventId("e1"))
        assertEquals(MatchRef(id, "2026-12-06", "m"), MatchRef.of(id, "2026-12-06", "m"))
        assertNull(MatchRef.of(id, null, "m"))
        assertNull(MatchRef.of("e1", "2026-12-06", "m"))
    }

    @Test fun momentsUseTheClockOfTheDevice() {
        val zone = ZoneId.of("America/Toronto")
        assertTrue(Format.moment("2026-12-20T16:31:04.357701+00:00", Locale.CANADA_FRENCH, zone)!!.contains("11"))
        // Une heure plus tôt le même soir d’été.
        assertTrue(Format.moment("2026-07-01T03:30:00Z", Locale.CANADA_FRENCH, zone)!!.contains("30 juin"))
        assertNull(Format.moment("bientôt", Locale.CANADA_FRENCH, zone))
        assertEquals("6 déc.", Format.shortDay("2026-12-06", Locale.CANADA_FRENCH))
        assertEquals("Dec 6", Format.shortDay("2026-12-06", Locale.ENGLISH))
    }
}
