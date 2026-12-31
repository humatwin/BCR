package ca.bcr.app.analyst

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Mêmes cas que `AnalystCameraTests.swift` : caméra déplacée, joueur de passage, coupure. */
class CameraMotionTest {
    private class Block(val x: Int, val y: Int, val w: Int, val h: Int, val tone: Float) {
        fun has(px: Double, py: Double) = px >= x && py >= y && px < x + w && py < y + h
    }

    private val still = Mat3.Identity

    /** Décor fixe reproductible : des rectangles gris de tailles et de tons variés, en 960 × 540. */
    private fun scene(seed: Long = 7): FloatArray {
        var state = seed
        fun next(n: Int): Int {
            state = state * 6364136223846793005 + 1442695040888963407
            return ((state ushr 33) % n).toInt()
        }
        val image = FloatArray(960 * 540) { 102f }
        repeat(220) {
            val tone = next(100) * 2.55f
            val block = Block(next(940), next(520), 12 + next(70), 12 + next(50), tone)
            paint(image, block)
        }
        return image
    }

    private fun paint(image: FloatArray, b: Block) {
        for (y in b.y until minOf(540, b.y + b.h)) for (x in b.x until minOf(960, b.x + b.w)) image[y * 960 + x] = b.tone
    }

    /** Image vue après un déplacement de la caméra, réduite à la taille comparée. */
    private fun view(image: FloatArray, move: Mat3 = still): Gray {
        val back = move.inverse
        val h = CameraMotion.height(960, 540)
        return Gray(CameraMotion.Width, h, FloatArray(CameraMotion.Width * h) { i ->
            var sum = 0f
            for (v in 0..4) for (u in 0..4) {
                val p = back.move(FloorPoint((i % CameraMotion.Width + (u + 0.5) / 5) * 2.5, (i / CameraMotion.Width + (v + 0.5) / 5) * 2.5))
                sum += image[p.y.toInt().coerceIn(0, 539) * 960 + p.x.toInt().coerceIn(0, 959)]
            }
            sum / 25
        })
    }

    private fun move(x: Double, y: Double, degrees: Double = 0.0): Mat3 {
        val c = cos(degrees * PI / 180)
        val s = sin(degrees * PI / 180)
        return Mat3(Vec3(c, s, 0.0), Vec3(-s, c, 0.0), Vec3(x, y, 1.0))
    }

    @Test fun aMovedCameraIsBroughtBackToTheReferenceFrame() {
        val motion = CameraMotion()
        val image = scene()
        motion.start(view(image))
        assertTrue(motion.update { view(image) })
        assertFalse(motion.moved)
        val size = FloorPoint(960.0, 540.0)
        // Petit choc, puis trépied tourné de deux degrés, puis grand déplacement soudain.
        for (t in listOf(move(24.0, 15.0), move(40.0, -10.0, 2.0), move(-150.0, 60.0, -3.0))) {
            assertTrue(motion.update { view(image, t) })
            assertTrue(motion.moved)
            for (p in listOf(FloorPoint(200.0, 420.0), FloorPoint(760.0, 390.0), FloorPoint(480.0, 140.0))) {
                assertEquals(0.0, (motion.correction.move(t.move(p) / size) * size).distance(p), 1.5)
            }
        }
    }

    @Test fun aPlayerCrossingAStillViewDoesNotMoveTheCourt() {
        val motion = CameraMotion()
        val image = scene()
        motion.start(view(image))
        for (x in 0..800 step 40) {
            val seen = image.copyOf()
            paint(seen, Block(x, 180, 110, 320, 255f))
            assertTrue(motion.update { view(seen) })
            assertFalse(motion.moved)
        }
    }

    @Test fun anotherSceneIsRefusedThenTheCourtIsFoundAgain() {
        val motion = CameraMotion()
        val image = view(scene())
        val other = view(scene(99))
        motion.start(image)
        assertFalse(motion.update { other })
        assertTrue(motion.lost)
        assertTrue(motion.update { image })
        assertFalse(motion.lost)
        assertFalse(motion.moved)
        // Sans recalage possible, le plan est lu tel quel.
        motion.stop()
        assertTrue(motion.update { other })
        assertFalse(motion.lost)
    }

    @Test fun aStillCameraIsCheckedOnceInEightFrames() {
        val motion = CameraMotion()
        val image = view(scene())
        motion.start(image)
        var reads = 0
        repeat(32 + 80) { motion.update { reads++; image } }
        assertEquals(32 + 10, reads)
    }
}
