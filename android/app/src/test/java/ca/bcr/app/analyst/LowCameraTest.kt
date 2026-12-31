package ca.bcr.app.analyst

import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.roundToInt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Scène simulée en trois dimensions. Mêmes cas que `LowCameraTests.swift`. */
class LowCameraTest {
    private val aspect = 16.0 / 9

    /** Caméra horizontale centrée derrière le terrain, en mètres, y depuis le fond éloigné. */
    private inner class View(val height: Double, val depth: Double, val focal: Double) {
        fun image(x: Double, y: Double, h: Double): FloorPoint {
            val z = depth - y
            return FloorPoint(0.5 + focal * (x - 3.05) / z / aspect, 0.5 + focal * (height - h) / z)
        }

        val corners get() = listOf(image(0.0, 0.0, 0.0), image(6.1, 0.0, 0.0), image(6.1, 13.4, 0.0), image(0.0, 13.4, 0.0))

        /** Même échelle que [ShuttleAnalysis]. */
        val scale: FloorPoint
            get() {
                val c = corners
                val across = 1080 / (c[1].x - c[0].x + c[2].x - c[3].x)
                return FloorPoint(across, min(760 / (c[2].y + c[3].y - c[0].y - c[1].y), LowCamera.Stretch * across / aspect))
            }
        val camera get() = CourtCamera.of(CourtMap.of(corners)!!, aspect)!!
    }

    private val low = View(1.6, 21.0, 1.5)
    private val high = View(6.0, 24.0, 1.4)

    private class Hit(val time: Double, val near: Boolean, val x: Double)
    private class Scene(val dots: List<ShuttleDot>, val players: List<PlayerFrame>)

    /** Volant tenu avant le service, puis un vol par frappe. Le joueur éloigné n’est jamais visible. */
    private fun scene(rallies: List<List<Hit>>, view: View): Scene {
        val dots = ArrayList<ShuttleDot>()
        val players = ArrayList<PlayerFrame>()
        fun depth(near: Boolean) = if (near) 9.0 else 3.2
        for (shots in rallies) {
            val first = shots.first()
            var t = first.time - 1
            while (t < first.time) {
                dots += ShuttleDot(t, view.image(first.x, depth(first.near), 1.3), 0.9)
                t += 1 / 30.0
            }
            shots.zipWithNext().forEach { (a, b) ->
                val total = b.time - a.time
                val frames = (total * 30).roundToInt()
                for (k in 0 until frames) {
                    val u = k.toDouble() / frames
                    val way = (1 - exp(-1.2 * u)) / (1 - exp(-1.2))
                    dots += ShuttleDot(
                        a.time + u * total,
                        view.image(a.x + (b.x - a.x) * way, depth(a.near) + (depth(b.near) - depth(a.near)) * way, 1.4 + 4 * total * total * u * (1 - u)), 0.9,
                    )
                }
            }
            t = first.time - 1.5
            while (t < shots.last().time + 1) {
                // Au service, placement réglementaire. Ensuite, le joueur suit ses frappes.
                val ready = t <= first.time + 0.1
                val x = if (ready) (if (first.near) 3.3 else 4.3) else shots.firstOrNull { it.near && it.time >= t }?.x ?: 3.05
                players += PlayerFrame(t, listOf(FloorPoint(x, if (ready) 8.4 else 9.0)))
                t += 0.3
            }
        }
        return Scene(dots, players)
    }

    private fun rally(start: Double, serverNear: Boolean): List<Hit> {
        val x = if (serverNear) listOf(3.4, 1.2, 4.8, 1.6, 4.6, 1.4) else listOf(2.8, 4.7, 1.3, 4.5, 1.5, 4.8)
        return x.mapIndexed { i, v -> Hit(start + i * 0.9, (i % 2 == 0) == serverNear, v) }
    }

    private fun review(scene: Scene): ShuttleReview {
        val setup = AnalystSetup(low.corners)
        return ShuttleAnalysis(CourtMap.of(setup.corners)!!, setup, scene.players, Fixtures.classifier, aspect).review(scene.dots, scene.dots.size)
    }

    /** Caméra haute, joueurs visibles des deux côtés. [hidden] : coup dont le volant n’est pas suivi. */
    private fun highRally(serverNear: Boolean, hidden: Int? = null): Pair<List<Hit>, List<Pair<Double, Boolean>>> {
        val shots = rally(3.0, serverNear)
        val scene = scene(listOf(shots), high)
        assertFalse(high.camera.isLow)
        val players = scene.players.map { frame ->
            frame.copy(feet = frame.feet + FloorPoint(shots.firstOrNull { !it.near && it.time >= frame.time }?.x ?: 3.05, 3.2))
        }
        val dots = scene.dots.filter { hidden == null || abs(it.time - shots[hidden].time) > 0.24 }
        val hits = LowCamera(high.camera, aspect, high.scale, players).rally(dots, dots.lastIndex, true, null, Fixtures.classifier)
        return shots to hits.map { dots[it.index].time to it.near }
    }

    @Test fun learnedContactsFollowTheRally() {
        for (serverNear in listOf(true, false)) {
            val (shots, hits) = highRally(serverNear)
            for ((time, near) in hits) {
                val shot = shots.minBy { abs(it.time - time) }
                assertEquals(shot.time, time, 0.2)
                assertEquals("${shot.time}", shot.near, near)
            }
            assertTrue("${hits.size}", hits.size in shots.size - 2..shots.size)
        }
    }

    @Test fun aMissedShotDoesNotSwapTheFollowingPlayers() {
        for (serverNear in listOf(true, false)) {
            val (shots, hits) = highRally(serverNear, 2)
            for (shot in shots.subList(3, 5)) assertEquals("${shot.time}", shot.near, hits.first { abs(it.first - shot.time) < 0.2 }.second)
        }
    }

    /** Après le même lob adverse, la forme du vol distingue un dégagé, un smash et un amorti. */
    @Test fun theFlightShapeNamesTheShot() {
        val flights = LowCamera(high.camera, aspect, high.scale, emptyList())
        fun shot(total: Double, to: FloorPoint, from: Double, down: Double, near: Boolean): Shot {
            val hitter = FloorPoint(3.0, if (near) 11.8 else 1.6)
            val opponent = FloorPoint(3.6, if (near) 4.6 else 8.8)
            val run = ArrayList<ShuttleDot>()
            fun fly(start: Double, t: Double, a: FloorPoint, b: FloorPoint, ha: Double, hb: Double) {
                val frames = (t * 30).toInt()
                for (k in 0 until frames) {
                    val u = k.toDouble() / frames
                    val p = a + (b - a) * ((1 - exp(-1.2 * u)) / (1 - exp(-1.2)))
                    run += ShuttleDot(start + u * t, high.image(p.x, p.y, ha + (hb - ha) * u + 4 * t * t * u * (1 - u)), 0.9)
                }
            }
            fly(0.0, 1.4, opponent, hitter, 0.5, from)
            val hit = run.size
            fly(1.4, total, hitter, to, from, down)
            run += ShuttleDot(1.4 + total, high.image(to.x, to.y, down), 0.9)
            val shape = flights.shape(run, hit, run.lastIndex, hitter, to)
            assertEquals(from, shape[0], 0.05)
            return Fixtures.classifier.predict(total, hitter, to, 1.4, opponent, true, false, shape, flights.shape(run, 0, hit, opponent, hitter))
        }
        for (near in listOf(true, false)) {
            fun depth(y: Double) = if (near) y else 13.4 - y
            assertEquals(Shot.Clear, shot(1.4, FloorPoint(2.0, depth(1.0)), 2.5, 2.3, near))
            assertEquals(Shot.Smash, shot(0.45, FloorPoint(1.8, depth(3.2)), 2.7, 0.8, near))
            assertEquals(Shot.Drop, shot(0.9, FloorPoint(2.0, depth(4.8)), 2.5, 0.8, near))
        }
    }

    @Test fun theCameraHeightComesFromTheCourtLines() {
        for (height in listOf(1.2, 1.6, 2.5, 5.0, 9.0)) {
            val view = View(height, 24.0, if (height < 3) 2.0 else 1.0)
            assertEquals(height, view.camera.height, 0.02)
            assertEquals(height < LowCamera.Height, LowCamera.applies(view.corners, aspect))
        }
        assertTrue(LowCamera.applies(listOf(FloorPoint(0.4058, 0.5991), FloorPoint(0.6530, 0.5990), FloorPoint(0.8580, 0.8080), FloorPoint(0.1718, 0.8014)), aspect))
        assertFalse(LowCamera.applies(listOf(FloorPoint(0.2861, 0.4606), FloorPoint(0.7222, 0.4606), FloorPoint(0.7903, 0.9458), FloorPoint(0.2153, 0.9458)), aspect))
        assertFalse(LowCamera.applies(listOf(FloorPoint(0.2569, 0.3966), FloorPoint(0.7611, 0.3966), FloorPoint(0.9306, 0.9507), FloorPoint(0.0903, 0.9507)), aspect))
    }

    @Test fun aHiddenOpponentStillGetsTheirShots() {
        for (serverNear in listOf(true, false)) {
            val shots = rally(3.0, serverNear)
            val result = review(scene(listOf(shots), low))
            assertEquals(true, result.lowCamera)
            val hits = result.sequences.flatMap { it.strokes }
            // La dernière frappe n’a pas de vol de sortie : elle n’est pas observable.
            for (shot in shots.dropLast(1)) {
                val hit = hits.minBy { abs(it.time - shot.time) }
                assertEquals(shot.time, hit.time, 0.2)
                assertEquals("${shot.time}", shot.near, hit.mine)
            }
            assertTrue(hits.size <= shots.size)
        }
    }

    @Test fun theNextServeGivesThePointWithoutNamingShotsOrEndings() {
        val servers = listOf(true, false, false, true, true, false, true, false)
        val result = review(scene(servers.mapIndexed { i, near -> rally(3 + i * 20.0, near) }, low))
        assertEquals(servers.drop(1) + null, result.sequences.map { it.won })
        assertTrue(result.sequences.all { it.finish == Finish.Unknown })
        assertTrue(result.sequences.flatMap { it.strokes }.all { it.shot == Shot.Serve || it.shot == Shot.Unknown })
        assertTrue(result.usable)
        assertNull(result.sequences.last().nextServe)
    }

    @Test fun warmUpBeforeTheFirstServeIsIgnored() {
        // Échauffement : le volant est déjà en vol au début du passage visible.
        val match = List(8) { rally(203 + it * 20.0, it % 2 == 0) }
        val scene = scene(listOf(rally(3.0, true)) + match, low)
        val result = review(Scene(scene.dots.filter { it.time >= 3.45 }, scene.players))
        assertTrue(result.sequences.first().start > 200)
        assertEquals(match.size, result.sequences.size)
    }
}
