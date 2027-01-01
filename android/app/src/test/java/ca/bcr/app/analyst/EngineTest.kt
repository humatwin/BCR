package ca.bcr.app.analyst

import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.ln
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Moteur sans téléphone : images fabriquées et réseaux remplacés. */
class EngineTest {
    /** Image vue à l’endroit, rangée tournée comme dans une vidéo de téléphone. */
    private fun frame(w: Int, h: Int, quarter: Int = 0, time: Double = 0.0, color: (Int, Int) -> Int): Frame {
        val f = if (quarter % 2 == 0) Frame(w, h, quarter) else Frame(h, w, quarter)
        f.tones = Tones(bt709 = true, full = true)
        f.time = time
        f.blue.fill(128.toByte())
        f.red.fill(128.toByte())
        for (y in 0 until h) for (x in 0 until w) {
            val at = when (quarter) {
                0 -> y * w + x
                1 -> (w - 1 - x) * h + y
                2 -> (h - 1 - y) * w + w - 1 - x
                else -> x * h + h - 1 - y
            }
            f.luma[at] = color(x, y).toByte()
        }
        return f
    }

    private fun textured(x: Int, y: Int) = (x * 7 + y * 13) % 200 + (if (x / 16 % 2 == y / 16 % 2) 40 else 0)

    // Images

    @Test fun reductionIsTheMeanOfTheCoveredPixels() {
        val f = frame(8, 4) { x, _ -> x * 10 }
        val out = FloatArray(4)
        f.reduce(f.luma, 8, 4, 1, Region.Whole, 4, 1, out)
        assertArrayEquals(floatArrayOf(5f, 25f, 45f, 65f), out, 0.001f)
        // De 2 à 5 pixels, en deux : le pixel 3 se partage.
        val half = FloatArray(2)
        f.reduce(f.luma, 8, 4, 1, Region(0.25, 0.0, 0.375, 1.0), 2, 1, half)
        assertArrayEquals(floatArrayOf((20 + 15) / 1.5f, (15 + 40) / 1.5f), half, 0.001f)
    }

    @Test fun aPartOutsideTheImageIsMarked() {
        val f = frame(8, 4) { _, _ -> 90 }
        val out = FloatArray(16)
        f.reduce(f.luma, 8, 4, 1, Region(-0.5, 0.0, 1.0, 2.0), 4, 4, out)
        assertEquals(listOf(Frame.Outside, Frame.Outside, 90f, 90f), out.take(4))
        assertTrue(out.drop(8).all { it == Frame.Outside })
    }

    @Test fun aTurnedVideoGivesTheSameUprightImage() {
        val upright = frame(64, 48, color = ::textured)
        val region = Region(0.1, 0.2, 0.7, 0.6)
        val want = FloatArray(20 * 12).also { upright.reduce(upright.luma, 64, 48, 1, region, 20, 12, it) }
        val square = Square(30.0, 25.0, 40.0, 0.3)
        val seen = FloatArray(16 * 16 * 3).also { upright.sample(square, 16, it, 0f, 1f) }
        for (quarter in 1..3) {
            val f = frame(64, 48, quarter, color = ::textured)
            assertEquals(64 to 48, f.width to f.height)
            assertArrayEquals(want, FloatArray(20 * 12).also { f.reduce(f.luma, f.rawWidth, f.rawHeight, 1, region, 20, 12, it) }, 0.01f)
            assertArrayEquals(seen, FloatArray(16 * 16 * 3).also { f.sample(square, 16, it, 0f, 1f) }, 0.001f)
            assertArrayEquals(upright.pixels(32, 24), f.pixels(32, 24))
        }
    }

    @Test fun colorsFollowTheVideoStandard() {
        val f = Frame(2, 2, 0)
        f.luma.fill(63.toByte())
        f.blue.fill(102.toByte())
        f.red.fill(240.toByte())
        // Rouge pur en BT.709, plage limitée.
        f.tones = Tones(bt709 = true, full = false)
        val c = f.pixels(1, 1).single()
        assertTrue((c shr 16 and 255) >= 253 && (c shr 8 and 255) <= 2 && (c and 255) <= 2)
    }

    @Test fun samplingIsBlackOutside() {
        val out = FloatArray(4 * 4 * 3)
        frame(16, 16) { _, _ -> 255 }.sample(Square(0.0, 8.0, 16.0), 4, out, -1f, 1f)
        assertEquals(-1f, out[0], 0f)
        assertEquals(1f, out[3 * 3], 0.001f)
    }

    // Volant

    /** Rend un pic là où l’image diffère du fond. */
    private val spotter = object : Network {
        override fun run(input: FloatArray): List<FloatArray> {
            val n = ShuttleDetector.Pixels
            val heat = FloatArray(n * 8)
            for (i in 0 until n) for (k in 0 until 8) heat[k * n + i] = if (abs(input[i * 27 + (k + 1) * 3] - input[i * 27]) > 0.35f) 0.9f else 0f
            return listOf(heat)
        }
    }

    private val court = listOf(FloorPoint(0.3, 0.35), FloorPoint(0.7, 0.35), FloorPoint(0.9, 0.95), FloorPoint(0.1, 0.95))
    private val w = 640
    private val h = 360

    private fun hall(x: Double, y: Double): Int = 60 + ((x / 23).toInt() * 31 + (y / 19).toInt() * 17) % 70

    private fun scene(time: Double, shuttle: FloorPoint?, shift: Int = 0) = frame(w, h, time = time) { x, y ->
        val sx = x - shift
        if (shuttle != null && hypot(sx + 0.5 - shuttle.x * w, y + 0.5 - shuttle.y * h) < 4) 255 else hall(sx + 100.0, y.toDouble())
    }

    private fun follow(count: Int, shift: (Int) -> Int = { 0 }): Pair<ShuttleDetector, List<FloorPoint>> {
        val detector = ShuttleDetector(court, w, h)
        detector.background(scene(0.0, null), 3) { scene(it.toDouble(), null) }
        val truth = (0 until count).map { FloorPoint(0.3 + 0.03 * it, 0.3 + 0.01 * it) }
        val lot = ShuttleDetector.Lot()
        truth.forEachIndexed { i, p ->
            detector.observe(scene(i / 30.0, p, shift(i)), lot)
            if (lot.full) {
                detector.read(lot, spotter)
                lot.clear()
            }
        }
        detector.read(lot, spotter)
        return detector to truth
    }

    @Test fun theShuttleIsPlacedInTheOriginalImage() {
        val (detector, truth) = follow(11)
        assertEquals(11, detector.sampled)
        assertEquals("Les images de remplissage ne comptent pas.", 11, detector.dots.size)
        for ((dot, p) in detector.dots.zip(truth)) assertTrue(hypot((dot.image.x - p.x) * w, (dot.image.y - p.y) * h) < 1.5)
        assertEquals(detector.dots.map { it.image }, detector.screen.map { it.image })
    }

    @Test fun aMovedCameraKeepsMeasuresOnTheCourt() {
        val (detector, truth) = follow(8) { 6 }
        assertEquals(8, detector.dots.size)
        for (i in truth.indices) {
            val p = truth[i]
            assertTrue("mesure", abs(detector.dots[i].image.x - p.x) * w < 2)
            assertTrue("tracé", abs(detector.screen[i].image.x * w - (p.x * w + 6)) < 2)
        }
    }

    // Corps

    private fun logit(p: Double) = ln(p / (1 - p)).toFloat()

    @Test fun anklesReturnToTheImage() {
        val wide = object : Network {
            override fun run(input: FloatArray): List<FloatArray> {
                val boxes = FloatArray(2254 * 12)
                val scores = FloatArray(2254) { -20f }
                // Deux cadres voisins pour la même personne, au centre de la zone.
                val cell = (14 * 28 + 14) * 2
                for (i in listOf(cell, cell + 1)) {
                    scores[i] = logit(0.8)
                    boxes[i * 12 + 2] = 60f
                    boxes[i * 12 + 3] = 60f
                    // Hanches au centre du cadre, haut du corps 40 points au-dessus.
                    boxes[i * 12 + 7] = -40f
                }
                return listOf(boxes, scores)
            }
        }
        val close = object : Network {
            override fun run(input: FloatArray): List<FloatArray> {
                val marks = FloatArray(195)
                for ((j, x) in listOf(27 to 100f, 28 to 156f)) {
                    marks[j * 5] = x
                    marks[j * 5 + 1] = 200f
                    marks[j * 5 + 3] = logit(0.9)
                }
                return listOf(marks, floatArrayOf(0.95f), FloatArray(64 * 64 * 39) { -20f })
            }
        }
        val people = PoseReader(wide, close).read(frame(400, 400) { _, _ -> 100 }, Square(200.0, 200.0, 224.0))
        val (left, right) = people.single()
        val hip = 200.0 + (14.5 / 28 - 0.5) * 224
        assertEquals(hip + (100 / 256.0 - 0.5) * 100, left.x, 0.01)
        assertEquals(hip + (156 / 256.0 - 0.5) * 100, right.x, 0.01)
        assertEquals(hip + (200 / 256.0 - 0.5) * 100, left.y, 0.01)
        assertEquals(0.9, left.visibility, 0.001)
    }

    // Suivi des joueurs

    private val map = CourtMap.of(court)!!

    /** Lit les zones comme le ferait le réseau : chaque joueur dont les pieds sont dans la zone. */
    private inner class Floor(var players: List<FloorPoint>, val move: Mat3 = Mat3.Identity) {
        val asked = ArrayList<Int>()
        suspend fun look(zones: List<Square>): List<List<List<Ankle>>> {
            asked += zones.size
            return zones.map { z ->
                players.map { move.inverse.move(map.screen(it)) }.map { FloorPoint(it.x * w, it.y * h) }
                    .filter { abs(it.x - z.x) < z.size / 2 && abs(it.y - z.y) < z.size / 2 }
                    .map { listOf(Ankle(it.x - 1, it.y, 0.9), Ankle(it.x + 1, it.y, 0.9)) }
            }
        }
    }

    private fun PlayerTracker.at(t: Double, floor: Floor, correction: Mat3 = Mat3.Identity) = runBlocking { read(t, correction, floor::look) }
    private fun near(want: FloorPoint, got: FloorPoint) = assertTrue("$want $got", want.distance(got) < 0.1)

    @Test fun eachPlayerIsFollowedWithOneZone() {
        val floor = Floor(listOf(FloorPoint(2.0, 3.0), FloorPoint(4.0, 10.0)))
        val tracker = PlayerTracker(map, false, w, h)
        repeat(30) { i ->
            floor.players = listOf(FloorPoint(2.0 + 0.05 * i, 3.0), FloorPoint(4.0 - 0.05 * i, 10.0))
            val frame = tracker.at(i * 0.2, floor)
            assertEquals(2, frame.feet.size)
            floor.players.forEach { p -> near(p, frame.feet.minBy { it.distance(p) }) }
        }
        assertEquals("Première recherche complète.", 12, floor.asked[0])
        assertEquals(2, floor.asked[1])
        assertEquals("Rappels à tour de rôle.", listOf(5, 10, 15, 20, 25), floor.asked.indices.drop(1).filter { floor.asked[it] > 2 })
    }

    @Test fun aLostPlayerIsSearchedEverywhere() {
        val floor = Floor(listOf(FloorPoint(1.0, 2.0), FloorPoint(1.0, 12.0)))
        val tracker = PlayerTracker(map, false, w, h)
        tracker.at(0.0, floor)
        floor.players = listOf(FloorPoint(1.0, 2.0), FloorPoint(5.4, 8.2))
        val frame = tracker.at(0.2, floor)
        near(FloorPoint(5.4, 8.2), frame.feet.last())
        assertEquals(listOf(12, 2, 6), floor.asked)
    }

    @Test fun doublesKeepsTwoPlayersPerSide() {
        val four = listOf(FloorPoint(1.5, 2.0), FloorPoint(4.5, 5.0), FloorPoint(1.5, 8.5), FloorPoint(4.5, 12.0))
        val floor = Floor(four)
        val tracker = PlayerTracker(map, true, w, h)
        repeat(4) { i ->
            val frame = tracker.at(i * 0.2, floor)
            assertEquals(4, frame.feet.size)
            four.forEach { p -> near(p, frame.feet.minBy { it.distance(p) }) }
        }
        assertEquals(listOf(12, 4, 4, 4), floor.asked)
    }

    @Test fun oneReadableAnkleIsOnlyApproximate() {
        val tracker = PlayerTracker(map, false, w, h)
        val p = map.screen(FloorPoint(3.0, 10.0))
        val frame = runBlocking {
            tracker.read(0.0, Mat3.Identity) { zones ->
                zones.map { z ->
                    if (abs(p.x * w - z.x) < z.size / 2 && abs(p.y * h - z.y) < z.size / 2) listOf(listOf(Ankle(p.x * w, p.y * h, 0.9), Ankle(5.0, 5.0, 0.1)))
                    else emptyList()
                }
            }
        }
        assertTrue(frame.feet.isEmpty())
        near(FloorPoint(3.0, 10.0), frame.approximate.single())
    }

    @Test fun playersStayOnTheCourtWhenTheCameraMoves() {
        val correction = Mat3(Vec3(1.0, 0.0, 0.0), Vec3(0.0, 1.0, 0.0), Vec3(-0.05, 0.02, 1.0))
        assertNotEquals(Mat3.Identity, correction)
        val players = listOf(FloorPoint(2.0, 3.0), FloorPoint(4.0, 10.0))
        val floor = Floor(players, correction)
        val tracker = PlayerTracker(map, false, w, h)
        repeat(3) { i -> players.zip(tracker.at(i * 0.2, floor, correction).feet).forEach { (a, b) -> near(a, b) } }
        assertEquals(2, floor.asked.last())
        assertFalse(floor.asked.drop(1).any { it > 2 })
    }
}
