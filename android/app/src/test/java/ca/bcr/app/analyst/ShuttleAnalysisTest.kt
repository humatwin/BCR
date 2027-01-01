package ca.bcr.app.analyst

import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Mêmes trajectoires et mêmes réponses attendues que `AnalystShuttleTests.swift`. */
class ShuttleAnalysisTest {
    private val setup = AnalystSetup()
    private val map = CourtMap.of(setup.corners)!!
    private val wide = 16.0 / 9

    private fun screen(x: Double, y: Double) = map.screen(FloorPoint(x, y))
    private fun frame(t: Double, vararg feet: FloorPoint) = PlayerFrame(t, feet.toList())
    private fun List<ShuttleDot>.weak(confidence: Double) = map { it.copy(confidence = confidence) }
    private fun List<ShuttleDot>.still() = map { it.copy(image = FloorPoint(0.5, 0.4), confidence = 0.9) }

    private fun analysis(doubles: Boolean = false, players: List<PlayerFrame> = emptyList(), aspect: Double? = null) =
        ShuttleAnalysis(map, setup.copy(doubles = doubles), players, Fixtures.classifier, aspect)

    private fun ShuttleAnalysis.sequences(dots: List<ShuttleDot>) = review(dots, dots.size).sequences

    private fun descent(x: Double, y: Double): List<ShuttleDot> {
        val end = screen(x, y)
        return List(20) { ShuttleDot(it / 30.0, end - FloorPoint(0.015, 0.022) * max(0, 10 - it).toDouble(), 0.8) }
    }

    private fun rally(start: Double = 0.0, nearServe: Boolean = false, landing: FloorPoint? = null): List<ShuttleDot> {
        val initial = if (nearServe) FloorPoint(0.56, 0.47) else FloorPoint(0.5, 0.34)
        val second = if (nearServe) FloorPoint(0.5, 0.34) else FloorPoint(0.56, 0.43)
        val last = landing ?: if (nearServe) FloorPoint(0.55, 0.65) else FloorPoint(0.41, 0.455)
        fun fly(a: FloorPoint, b: FloorPoint, u: Double, arc: Double) = a + (b - a) * u - FloorPoint(0.0, arc * u * (1 - u))
        return List(65) { i ->
            val image = when {
                i < 9 -> initial
                i < 28 -> fly(initial, second, (i - 9) / 19.0, if (nearServe) 0.45 else 0.25)
                i < 52 -> fly(second, last, (i - 28) / 24.0, if (nearServe) 0.56 else 0.32)
                else -> last - FloorPoint((i - 52) * 0.0019, 0.0)
            }
            ShuttleDot(start + i / 30.0, image, 0.8)
        }
    }

    private fun match(dots: List<ShuttleDot>, setup: AnalystSetup = this.setup): ShuttleReview {
        val players = List(ceil(dots.last().time * 5).toInt() + 1) { frame(it * 0.2, FloorPoint(3.0, 3.15), FloorPoint(3.75, 9.0)) }
        return ShuttleAnalysis(map, setup, players, Fixtures.classifier).review(dots, dots.size)
    }

    private fun prepared(starts: List<Double>, hidden: Boolean = false, moving: Boolean = true, approximate: Boolean = false) =
        analysis(players = List(max(180, (starts.last() * 5).toInt() + 20) + 1) { i ->
            val t = i / 5.0
            val elapsed = t - (starts.lastOrNull { it <= t } ?: -10.0)
            val back = moving && elapsed in 0.65..2.2
            val receiver = FloorPoint(3.85, if (back) 8.45 else 9.5)
            val server = FloorPoint(3.0, if (moving && elapsed in 1.15..2.2) 3.75 else 3.15)
            when {
                approximate -> PlayerFrame(t, listOf(receiver), listOf(server))
                hidden && back -> frame(t, receiver)
                else -> frame(t, receiver, server)
            }
        })

    /** Échanges dont le volant n’est suivi qu’à partir de la mise en jeu. */
    private fun launched(starts: List<Double>) = starts.flatMap { rally(it).subList(9, 50) }

    @Test fun lineCallsRequireAMarginAndUseTheCorrectDiscipline() {
        val singles = analysis()
        val alley = descent(0.23, 4.0)
        assertEquals(Finish.Out, singles.outcome(alley, 0, 10, true))
        assertEquals(Finish.Winner, analysis(true).outcome(alley, 0, 10, true))
        assertEquals(Finish.Unknown, singles.outcome(descent(0.46, 4.0), 0, 10, true))
        assertEquals(Finish.Winner, singles.outcome(descent(3.0, 9.0), 0, 10, false))
        assertEquals(Finish.Unknown, singles.outcome(descent(3.0, 9.0), 0, 10, true))
        assertEquals(Finish.Out, singles.outcome(descent(3.0, 13.8), 0, 10, false))
    }

    @Test fun noPointFromACutTrackingLossOrUnclearNetLanding() {
        val model = analysis()
        val fall = descent(3.0, 2.0)
        assertEquals(Finish.Unknown, model.outcome(fall.take(11), 0, 10, true))
        val weak = fall.mapIndexed { i, dot -> if (i == 9) dot.copy(confidence = 0.45) else dot }
        assertEquals(Finish.Unknown, model.outcome(weak, 0, 10, true))
        assertEquals(Finish.Unknown, model.outcome(descent(3.0, 6.7), 0, 10, true))
        assertFalse(model.review(emptyList(), 100).usable)
        assertFalse(model.review(weak, 20).usable)
    }

    @Test fun abruptImpactAndDropAtTheNet() {
        val model = analysis()
        val base = screen(3.0, 6.7)
        val fall = descent(3.0, 6.7).toMutableList()
        for (i in 0..10) {
            val p = if (i == 0) base - FloorPoint(0.11, 0.15) else base - FloorPoint(0.0, 0.016 * (10 - i))
            fall[i] = ShuttleDot(i / 30.0, p, 0.84)
        }
        assertEquals(Finish.Net, model.outcome(fall, 0, 10, true))
        // Impact plus lent, suivi d’une chute presque verticale au pied du filet.
        fall[0] = ShuttleDot(0.0, base - FloorPoint(0.010, 0.15), 0.84)
        for (i in 2..4) fall[i] = ShuttleDot(i / 30.0, base - FloorPoint(0.0, 0.144 - (i - 1) * 0.004), 0.84)
        assertEquals(Finish.Unknown, model.outcome(fall, 0, 10, true))
        assertEquals(Finish.Net, model.outcome(fall, 0, 10, true, true))
        assertEquals(Finish.Unknown, model.outcome(descent(3.0, 6.7), 0, 10, true, true))
    }

    @Test fun theBundledNetworksNameAClearAndRefuseTheImpossible() {
        val model = Fixtures.classifier
        assertEquals(Shot.Clear, model.predict(1.7, FloorPoint(3.0, 12.8), FloorPoint(2.0, 0.5), 1.5, FloorPoint(4.0, 1.0)))
        assertEquals(Shot.Unknown, model.predict(0.05, FloorPoint.Zero, FloorPoint.Zero, null, null))
    }

    @Test fun contactsSlidingLandingAndCutFromTheSameTrajectory() {
        val full = match(rally())
        assertTrue(full.usable)
        val winner = full.sequences.single()
        assertEquals(listOf(Shot.Serve, Shot.Net), winner.strokes.map { it.shot })
        assertEquals(listOf(false, true), winner.strokes.map { it.mine })
        assertEquals(Finish.Winner to true, winner.finish to winner.won)
        val cut = match(rally().take(50)).sequences.first()
        assertEquals(Finish.Unknown to null, cut.finish to cut.won)
    }

    @Test fun theNextServeDecidesOnlyThePreviousPointWithoutInventingAFault() {
        val review = match(rally().take(50) + rally(8.0, true).take(50) + rally(14.0).take(50))
        assertEquals(listOf(true, false, null), review.sequences.map { it.won })
        assertTrue(review.sequences.all { it.finish == Finish.Unknown })
        val mine = RallyHighlights(review, false)
        val other = RallyHighlights(review, true)
        assertEquals(listOf(2, 1, 1), listOf(mine.decided, mine.won, other.won))
        assertEquals(0, mine.faults + other.faults + mine.winners + other.winners)
        assertEquals(review.sequences[1].start, review.sequences[0].nextServe!!.time, 0.0)
    }

    @Test fun theServeConfirmsOrContradictsTheLanding() {
        val agreed = match(rally() + rally(7.0, true)).sequences.first()
        assertEquals(true to Finish.Winner, agreed.nextServe?.mine to agreed.finish)
        val corrected = match(rally() + rally(7.0))
        assertEquals(listOf(false, true), corrected.sequences.map { it.won })
        assertEquals(listOf(Finish.Unknown, Finish.Winner), corrected.sequences.map { it.finish })
        val mine = RallyHighlights(corrected, false)
        assertEquals(listOf(1, 0, 1), listOf(mine.winners, mine.faults, mine.won))
    }

    @Test fun closeLinesAndBriefStopsRequireConsistentServiceEvidence() {
        val outside = rally(landing = screen(0.32, 4.0))
        val inside = rally(landing = screen(0.60, 4.0))
        val brief = rally().take(57)
        for (track in listOf(outside, inside, brief)) {
            val alone = match(track).sequences.first()
            assertEquals(Finish.Unknown to null, alone.finish to alone.won)
        }
        fun finish(dots: List<ShuttleDot>) = match(dots).sequences.first().finish
        assertEquals(Finish.Out, finish(outside + rally(8.0)))
        assertEquals(Finish.Winner, finish(inside + rally(8.0, true)))
        assertEquals(Finish.Winner, finish(brief + rally(8.0, true)))
        assertEquals(Finish.Unknown, finish(outside + rally(8.0, true)))
        assertEquals(Finish.Unknown, finish(rally(landing = screen(0.46, 4.0)) + rally(8.0)))
    }

    @Test fun anUnreliableServiceALongPauseAndSideChangesBreakTheLink() {
        val cut = rally().take(50)
        for (next in listOf(rally(7.0).weak(0.41), rally(45.0), rally(4.0).drop(11) + rally(10.0))) {
            val first = match(cut + next).sequences.first()
            assertNull(first.won)
            assertNull(first.nextServe)
        }
        val teams = match(cut + rally(7.0) + rally(12.0), setup.copy(changes = listOf(4.0), doubles = true))
        assertEquals(listOf(null, true, false), teams.sequences.map { it.won })
        assertNull(teams.sequences.first().nextServe)
    }

    @Test fun anUntrackedFlightBlocksTheNextServeButStationaryDotsDoNot() {
        val cut = rally().take(50)
        val flight = List(16) { ShuttleDot(4 + it / 30.0, FloorPoint(0.2 + it * 0.012, 0.3), 0.75) }
        val still = flight.map { it.copy(image = FloorPoint(0.5, 0.55)) }
        assertEquals(listOf(null, true), match(cut + flight + rally(10.0)).sequences.map { it.won })
        assertEquals(listOf(false, true), match(cut + still + rally(10.0)).sequences.map { it.won })
    }

    @Test fun theServicePreferenceFollowsTheServerAcrossEnds() {
        val score = ShuttleAnalysis.servicePreference(FloorPoint(2.85, 9.2), FloorPoint(4.0, 3.0))
        val mirrored = ShuttleAnalysis.servicePreference(FloorPoint(2.1, 10.4), FloorPoint(3.25, 4.2))
        assertTrue(score > 2.5)
        assertEquals(score, -mirrored, 0.0001)
    }

    @Test fun aLongBreakRequiresRegularServesAndDoesNotScoreTheLastPoint() {
        val starts = listOf(3.0, 50.0, 62.0)
        val dots = launched(starts)
        assertEquals(listOf(false, false, null), prepared(starts).sequences(dots).map { it.won })
        assertNull(prepared(listOf(3.0, 50.0)).sequences(dots.filter { it.time < 60 }).first().nextServe)
        // Un bas de silhouette ne suffit pas à reconnaître un serveur, donc aucun point attribué.
        assertTrue(prepared(starts, approximate = true).sequences(dots).all { it.nextServe == null && it.won == null })
    }

    @Test fun repeatedForegroundPositionsRequireFlightAndDistinguishTheReceiver() {
        val times = List(8) { 4.0 + it * 13 }
        val frames = List(521) { i ->
            val t = i / 5.0
            val n = max(0, times.indexOfLast { it <= t + 4 })
            frame(t, FloorPoint(if (n % 2 == 0) 3.1 else 4.2, if (t - times[n] in 0.6..2.0) 8.1 else 9.3))
        }
        val dots = times.flatMapIndexed { n, t -> rally(t, n % 2 == 0).subList(9, 50) }
        val engine = analysis(players = frames)
        val results = engine.sequences(dots)
        assertEquals(times.size, results.size)
        results.forEachIndexed { i, result ->
            assertEquals(Shot.Serve, result.strokes.first().shot)
            assertEquals(i % 2 == 0, result.strokes.first().mine)
        }
        assertNull(results.last().nextServe)
        assertTrue(results.dropLast(1).all { it.nextServe?.shot == Shot.Serve })
        assertTrue(engine.sequences(dots.still()).isEmpty())
        assertFalse(analysis(true, frames).sequences(dots).any { it.nextServe != null })
    }

    @Test fun aMovingLaunchAfterTheReadyPositionIdentifiesTheServer() {
        // Le volant n’est détecté qu’à partir de la mise en jeu.
        val results = prepared(listOf(7.0)).sequences(rally().take(50) + rally(7.0).drop(9))
        assertEquals(2, results.size)
        assertEquals(Shot.Serve, results.last().strokes.first().shot)
        assertEquals(false, results.first().nextServe?.mine)
        assertEquals(false to Finish.Unknown, results.first().won to results.first().finish)
        assertNull(results.last().nextServe)
    }

    @Test fun recurringServesSurviveOcclusionWithoutScoringTheLastPoint() {
        val starts = listOf(3.0, 12.0, 22.0)
        for (hidden in listOf(true, false)) {
            val results = prepared(starts, hidden).sequences(launched(starts))
            assertEquals(listOf(false, false, null), results.map { it.won })
            results.zip(starts).forEach { (result, t) ->
                assertEquals(Shot.Serve, result.strokes.first().shot)
                assertTrue(abs(result.start - t - 0.3) < 0.5)
                assertEquals(Finish.Unknown, result.finish)
            }
        }
    }

    @Test fun aStanceWithoutAFlightOrReceiverMovementCannotAwardPoints() {
        val starts = listOf(3.0, 12.0, 22.0)
        val dots = launched(starts)
        assertFalse(prepared(starts, moving = false).sequences(dots).any { it.nextServe != null || it.strokes.first().shot == Shot.Serve })
        assertTrue(prepared(starts).sequences(dots.still()).isEmpty())
    }

    @Test fun anUnrecognizedStartBetweenRegularServesBlocksThePoint() {
        val starts = listOf(3.0, 19.0, 28.0)
        // La reprise au milieu n’a pas de préparation stable.
        val frames = List(161) { i ->
            val t = i / 5.0
            val elapsed = t - (starts.lastOrNull { it <= t } ?: -10.0)
            if (t in 10.0..13.0) {
                frame(t, FloorPoint(3.15, 3.15), FloorPoint(3.25, if (i % 2 == 0) 8.5 else 9.5))
            } else {
                frame(t, FloorPoint(3.0, if (elapsed in 1.15..2.2) 3.75 else 3.15), FloorPoint(3.85, if (elapsed in 0.65..2.2) 8.45 else 9.5))
            }
        }
        val results = analysis(players = frames).sequences(launched(listOf(3.0, 11.0, 19.0, 28.0)))
        assertEquals(Shot.Serve, results.first().strokes.first().shot)
        assertNull(results.first().nextServe)
        assertNull(results.first().won)
        assertEquals(Shot.Serve, results.last().strokes.first().shot)
    }

    @Test fun aGapDuringFlightKeepsBothFragmentsAndDoesNotInventAService() {
        val dots = rally().take(47) + rally(2.25).drop(10)
        val joined = match(dots).sequences.single()
        assertEquals(1, joined.strokes.count { it.shot == Shot.Serve })
        assertTrue(joined.strokes.any { it.time < 1.5 } && joined.strokes.any { it.time > 2.9 })
        assertNull(joined.nextServe)
        assertEquals(2, match(dots, setup.copy(changes = listOf(2.0))).sequences.size)
    }

    @Test fun theFirstImpactPrecedesASlideAcrossTheSinglesLine() {
        val ground = screen(0.64, 3.8)
        val outside = screen(0.21, 3.8)
        val dots = List(32) { i ->
            val u = min(10, max(0, i - 10)) / 10.0
            ShuttleDot(i / 30.0, ground + (outside - ground) * u - FloorPoint(0.009, 0.018) * max(0, 10 - i).toDouble(), 0.9)
        }
        val evidence = analysis().terminalEvidence(dots, 1.0)!!
        assertTrue(evidence.time < 0.45)
        assertEquals(Finish.Winner to Finish.Unknown, evidence.finish(true) to evidence.finish(false))
    }

    @Test fun aTerminalLineCallRequiresAConsistentWinnerAndMargin() {
        val engine = analysis()
        val out = engine.terminalEvidence(descent(0.21, 3.0), 0.6)!!
        assertEquals(Finish.Out to Finish.Unknown, out.finish(false) to out.finish(true))
        val line = engine.terminalEvidence(descent(0.46, 3.0), 0.6)!!
        assertEquals(Finish.Unknown to Finish.Unknown, line.finish(true) to line.finish(false))
        assertNull(analysis(true).terminalEvidence(descent(0.21, 3.0), 0.6))
    }

    @Test fun aNetDropSurvivesOcclusionAndNeedsAnApproach() {
        val base = screen(2.8, 6.7)
        val dots = (0..26).filter { it !in 6..9 }.map { ShuttleDot(it / 25.0, base - FloorPoint(0.002, 0.015) * max(0, 12 - it).toDouble(), 0.9) }
        val evidence = analysis().terminalEvidence(dots, 0.6)!!
        assertTrue(evidence.settledAtNet)
        assertEquals(Finish.Net, evidence.finish(true))
        assertNull(analysis().terminalEvidence(dots.takeLast(12), 0.6))
    }

    @Test fun aCutOrLowConfidenceCannotSupplyAnImpact() {
        val engine = analysis()
        val dots = descent(3.0, 10.0)
        assertNull(engine.terminalEvidence(dots.take(11), 0.4))
        assertNull(engine.terminalEvidence(dots.weak(0.41), 0.6))
        assertNull(engine.terminalEvidence(dots, 12.0))
        assertNotNull(engine.terminalEvidence(dots, 0.6))
    }

    @Test fun aDeflectionRequiresALowReversalAndDefenderMovement() {
        val start = screen(5.2, 2.5)
        val rest = screen(4.0, 6.7)
        val turn = start - FloorPoint(0.020, 0.048)
        val arc = List(31) { i ->
            val image = when {
                i <= 6 -> start - FloorPoint(0.009, 0.012) * (6.0 - i)
                i <= 10 -> start - FloorPoint(0.005, 0.012) * (i - 6.0)
                else -> turn + (rest - turn) * ((i - 10) / 20.0)
            }
            ShuttleDot(i * 0.04, image, 0.95)
        } + ShuttleDot(1.8, rest, 0.95)
        fun deflected(x: Double, near: Boolean) =
            analysis(players = listOf(frame(0.25, FloorPoint(3.8, 2.5)), frame(0.8, FloorPoint(x, 2.5))), aspect = wide).lowDeflection(arc, 1.8, near)
        assertTrue(deflected(5.1, false))
        assertFalse(deflected(3.8, false))
        assertFalse(deflected(5.1, true))
    }

    @Test fun aReboundAfterABriefSlowdownNeedsStableEvidence() {
        val impact = screen(3.0, 2.3)
        val offsets = listOf(0.110, 0.086, 0.060, 0.056, 0.036, 0.016, 0.0, 0.007, 0.009, 0.006) + List(9) { 0.0 }
        val dots = offsets.mapIndexed { i, y -> ShuttleDot(i * 0.04, impact - FloorPoint(0.0, y), if (i == 4) 0.47 else 0.94) }
        fun final(dots: List<ShuttleDot>) = analysis(aspect = wide).finalFlight(dots, 0.3, true, Finish.Unknown)
        assertEquals(Finish.Winner, final(dots))
        assertEquals(Finish.Unknown, final(dots.weak(0.42)))
        assertEquals(Finish.Unknown, final(dots.take(7)))
    }

    @Test fun theFlightCorridorReflectsWithAnObliqueCamera() {
        val left = listOf(FloorPoint(0.53, 0.42), FloorPoint(0.79, 0.43), FloorPoint(0.96, 0.88), FloorPoint(0.03, 0.75))
        val right = listOf(left[1], left[0], left[3], left[2]).map { FloorPoint(1 - it.x, it.y) }
        fun corridor(corners: List<FloorPoint>, launch: Boolean) =
            ShuttleAnalysis(CourtMap.of(corners)!!, setup.copy(corners = corners), emptyList(), Fixtures.classifier).flightCorridor(launch)
        for (launch in listOf(true, false)) {
            val a = corridor(left, launch)
            val b = corridor(right, launch)
            assertEquals(1 - a.endInclusive, b.start, 1e-9)
            assertEquals(1 - a.start, b.endInclusive, 1e-9)
            assertNotEquals(a.start, b.start, 1e-6)
        }
    }

    @Test fun anAnalysisCanBeStopped() {
        class Stopped : RuntimeException()
        val engine = ShuttleAnalysis(map, setup, emptyList(), Fixtures.classifier) { throw Stopped() }
        assertTrue(runCatching { engine.review(rally(), 65) }.exceptionOrNull() is Stopped)
    }
}
