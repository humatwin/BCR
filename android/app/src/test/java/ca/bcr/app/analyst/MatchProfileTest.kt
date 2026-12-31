package ca.bcr.app.analyst

import ca.bcr.app.data.BcrJson
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Mêmes cas que `AnalystTests.swift` et `AnalystShuttleTests.swift`, sur le même exemple. */
class MatchProfileTest {
    private fun review(rallies: List<AutoRally>, low: Boolean? = null) = ShuttleReview(100, 90, rallies, low)

    @Test fun theBundledMatchGivesTheSameNumbersAsTheIphone() {
        val sample = Fixtures.sample
        val review = sample.shuttle!!
        assertEquals(2290.36, sample.duration, 0.01)
        assertFalse(sample.doubles)
        assertTrue(sample.mine.reliable(sample.duration) && sample.opponent!!.reliable(sample.duration))
        assertTrue(review.usable && review.visible <= review.sampled)
        assertEquals(68, review.sequences.size)
        assertTrue(review.sequences.all { it.strokes.first().shot == Shot.Serve })
        assertEquals(66, review.sequences.count { it.nextServe != null })
        review.sequences.zipWithNext().forEach { (rally, next) ->
            assertTrue(rally.end <= next.start)
            rally.nextServe?.let { assertEquals(next.start to next.strokes.first().mine, it.time to it.mine) }
        }
        val mine = RallyHighlights(review, false)
        val other = RallyHighlights(review, true)
        assertEquals(listOf(67, 41, 26, 56), listOf(mine.decided, mine.won, other.won, mine.winners + other.winners + mine.faults + other.faults))

        val a = MatchProfile(review, false, false, sample.mine)
        val b = MatchProfile(review, true, false, sample.opponent)
        assertEquals(68, a.rallies)
        assertEquals(6.5, a.average, 0.0)
        assertEquals(22, a.longest!!.strokes.size)
        assertEquals(listOf(87, 93), listOf(a.classified, b.classified))
        assertNull(a.counts[Shot.Unknown])
        assertNull(a.counts[Shot.Serve])
        assertEquals(ShotGroup.Net to ShotGroup.Net, a.style to b.style)
        assertEquals(36.0 / 87, a.share(ShotGroup.Net), 0.0001)
        assertEquals(listOf(Advice.Split, Advice.Start), a.advice)
        assertEquals(listOf(Advice.Rear, Advice.Split, Advice.Start), b.advice)
    }

    @Test fun adviceFollowsShotMixAndFormation() {
        fun rally(shots: List<Shot>, t: Double) =
            AutoRally(shots.mapIndexed { i, shot -> AutoStroke(t + i, i % 2 == 0, shot) }, t + shots.size, Finish.Unknown)
        val shots = listOf(Shot.Serve, Shot.Smash, Shot.Lift, Shot.Smash, Shot.Lift, Shot.Drop, Shot.Clear, Shot.Smash)
        val defensive = review(List(12) { rally(shots, it * 20.0) })
        val mine = MatchProfile(defensive, false, false, null)
        assertEquals(ShotGroup.Defence, mine.style)
        assertEquals(listOf(Advice.LowerLifts, Advice.Attack, Advice.Net), mine.advice)
        val other = MatchProfile(defensive, true, false, null)
        assertEquals(ShotGroup.Attack, other.style)
        assertNull(other.counts[Shot.Lift])

        // Trop peu de frappes reconnues : aucun style ni conseil tiré de la répartition.
        val short = MatchProfile(review(listOf(rally(listOf(Shot.Serve, Shot.Lift, Shot.Lift), 0.0))), false, false, null)
        assertNull(short.style)
        assertEquals(listOf(Advice.Split, Advice.Start), short.advice)

        fun formation(parallel: Double) = MatchProfile(review(emptyList()), false, true, Movement(seconds = 100.0, parallel = parallel)).advice.first()
        assertEquals(Advice.Rotation, formation(80.0))
        assertEquals(Advice.Defence, formation(20.0))
    }

    @Test fun aLowCameraHidesStyleAndAdvice() {
        val rallies = List(40) { AutoRally(listOf(AutoStroke(it.toDouble(), it % 2 == 0, Shot.Lift)), it + 0.5, Finish.Winner) }
        val moves = Movement(seconds = 100.0, zones = List(9) { if (it == 7) 90.0 else 0.0 })
        val full = MatchProfile(review(rallies), false, false, moves)
        assertNotNull(full.style)
        assertFalse(full.advice.isEmpty())
        val reduced = MatchProfile(review(rallies, true), false, false, moves)
        assertNull(reduced.style)
        assertTrue(reduced.advice.isEmpty())
        assertNull(reduced.rear)
        assertEquals(20, reduced.shots)
    }

    @Test fun pointsFollowTheNextServeAndTheLastStroke() {
        val stroke = AutoStroke(0.3, false, Shot.Smash)
        fun won(finish: Finish) = AutoRally(listOf(stroke), 1.0, finish).won
        assertEquals(listOf(true, true, false, null), listOf(Finish.Out, Finish.Net, Finish.Winner, Finish.Unknown).map(::won))

        val serve = AutoStroke(10.0, true, Shot.Serve)
        val fault = AutoRally(listOf(AutoStroke(3.0, true, Shot.Drop)), 4.0, Finish.Net, serve)
        val winner = AutoRally(listOf(AutoStroke(4.0, false, Shot.Net)), 5.0, Finish.Winner, serve)
        fun numbers(opponent: Boolean) = RallyHighlights(review(listOf(fault, winner)), opponent).let { listOf(it.shots, it.winners, it.faults, it.won) }
        assertEquals(listOf(1, 1, 0, 2), numbers(false))
        assertEquals(listOf(1, 0, 1, 0), numbers(true))
    }

    @Test fun anIncompleteReportSaysSoBeforeAnyDebit() {
        val service = AutoStroke(10.0, true, Shot.Serve)
        val known = AutoRally(listOf(service), 12.0, Finish.Winner)
        val pointOnly = AutoRally(listOf(service), 12.0, Finish.Unknown, service)
        val lost = AutoRally(listOf(service), 12.0, Finish.Unknown)
        fun summary(vararg rallies: AutoRally) = RallyHighlights(review(rallies.toList()), false)
        val partial = summary(known, pointOnly, lost)
        assertEquals(listOf(3, 2, 1), listOf(partial.rallies, partial.decided, partial.endings))
        assertTrue(partial.needsPreview(60.0))
        assertFalse(summary(known, known, pointOnly).needsPreview(60.0))
        assertTrue(summary(known).needsPreview(300.0))
        assertTrue(summary().needsPreview(0.0))
    }

    @Test fun reportsSurviveSaving() {
        val sample = Fixtures.sample
        assertEquals(sample, BcrJson.decodeFromString<AnalystReport>(BcrJson.encodeToString(sample)))
        assertNull(BcrJson.decodeFromString<ShuttleReview>("""{"sampled":20,"visible":20,"sequences":[]}""").lowCamera)
    }
}
