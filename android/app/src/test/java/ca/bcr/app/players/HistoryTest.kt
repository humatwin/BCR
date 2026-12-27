package ca.bcr.app.players

import ca.bcr.app.data.BcrJson
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HistoryTest {
    private fun match(day: String, tournament: String?, won: Boolean? = true, kind: String = "singles") =
        """{"type":"match","day":"$day","won":$won,"kind":"$kind","side":"B","games":[[15,21],[21,23]],"tournament":${tournament?.let { "\"$it\"" }}}"""

    private fun week(day: String, rating: Double, pool: String = "singles") =
        """{"type":"rating","week":"$day","pool":"$pool","rating":$rating,"provisional":false}"""

    private fun page(next: Int?, vararg items: String, snapshot: String = "s") =
        BcrJson.decodeFromString(TimelinePage.serializer(), """{"snapshot":"$snapshot","next_offset":$next,"items":[${items.joinToString(",")}]}""")

    @Test fun matchesGroupByTournamentAndTheCutOneWaits() {
        val first = History() + page(3, match("2026-12-13", "a"), match("2026-12-12", "a", false), match("2026-11-29", "b"))
        assertEquals(listOf("a"), first.tournaments.map { it.id })
        val all = first + page(null, match("2026-11-28", "b", null), """{"type":"match"}""", """{"type":"autre","day":"2026-01-01"}""")
        val (a, b) = all.tournaments
        assertEquals(listOf(1, 1), listOf(a.wins, a.losses))
        // Un résultat inconnu n’est jamais une défaite.
        assertEquals(listOf(2, 1, 0), listOf(b.matches.size, b.wins, b.losses))
        assertEquals("2026-11-28" to "2026-11-29", b.first to b.last)
        assertEquals(listOf(listOf(21, 15), listOf(23, 21)), a.matches.first().own)
        assertTrue(all.complete)
    }

    @Test fun theWeekEffectNeedsBothRatings() {
        val history = History() + page(
            null, match("2026-12-13", "a"), match("2026-12-13", "a", kind = "doubles"), week("2026-12-07", 1768.4), week("2026-12-07", 1600.0, "doubles"),
            match("2026-11-22", "b"), week("2026-11-16", 1742.0),
        )
        val (a, b) = history.tournaments
        val effect = a.effects(history).single()
        assertEquals(Triple(Pool.Singles, 1742.0, 1768.4), Triple(effect.pool, effect.before, effect.after))
        assertEquals(26, effect.change)
        assertEquals("Aucune cote d’avant : rien n’est deviné.", emptyList<WeekEffect>(), b.effects(history))
        assertEquals("2026-12-07", monday("2026-12-13"))
        assertEquals("2026-12-07", monday("2026-12-07"))
        assertEquals(null, monday("bientôt"))
    }

    @Test fun twoSnapshotsNeverMix() {
        val history = History() + page(50, match("2026-12-13", "a"))
        val restarted = history + page(100, match("2026-12-01", "b"), snapshot = "autre")
        assertEquals(History(), restarted)
        assertEquals(0, restarted.next)
    }

    @Test fun theSeasonOnlyCountsKnownResultsOfTheYear() {
        val history = History() + page(9, match("2026-12-13", "a"), match("2026-02-01", "b", false), match("2026-01-01", "c", null), match("2025-12-31", "d"))
        assertTrue(history.covers("2026-01-01"))
        assertFalse(history.covers("2025-12-31"))
        val season = Season.of(history.matches, 2026)
        assertEquals(listOf(2, 1, 50), listOf(season.matches, season.wins, season.rate))
        assertEquals(null, Season(2026, 0, 0).rate)
    }
}
