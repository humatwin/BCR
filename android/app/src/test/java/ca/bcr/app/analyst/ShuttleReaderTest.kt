package ca.bcr.app.analyst

import java.nio.file.Files
import java.util.UUID
import kotlin.math.roundToInt
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Préparation des images, lecture du réseau, choix des joueurs et terrain repéré. */
class ShuttleReaderTest {
    private val tight = listOf(FloorPoint(0.3, 0.35), FloorPoint(0.7, 0.35), FloorPoint(0.85, 0.93), FloorPoint(0.15, 0.93))

    @Test fun theReadingRegionFollowsTheCourt() {
        // Vue déjà serrée : l’image entière reste lue.
        assertEquals(Region.Whole, ShuttleReader.region(tight, 1920, 1080))
        // Terrain petit dans une vue large : le cadre se resserre, garde le terrain et le format 16:9.
        val middle = FloorPoint(0.5, 0.5)
        val wide = tight.map { middle + (it - middle) * 0.5 }
        val near = ShuttleReader.region(wide, 1920, 1080)
        assertTrue(near.width < 0.65)
        assertEquals(16 / 9.0, near.width * 1920 / (near.height * 1080), 0.001)
        assertTrue(wide.all { it in near })
        // Vidéo verticale : jamais d’image écrasée.
        val tall = ShuttleReader.region(tight, 1080, 1920)
        assertEquals(16 / 9.0, tall.width * 1080 / (tall.height * 1920), 0.001)
        assertTrue(tight.all { it in tall })
    }

    @Test fun aCornerOutsideTheImageStillGivesTheCourt() {
        val corners = listOf(FloorPoint(0.32, 0.4), FloorPoint(0.68, 0.4), FloorPoint(1.08, 1.05), FloorPoint(-0.08, 1.05))
        val floor = CourtMap.of(corners)!!.floor(corners[2])!!
        assertEquals(6.1, floor.x, 0.01)
        assertEquals(13.4, floor.y, 0.01)
        assertNull(CourtMap.of(listOf(corners[0], corners[1], FloorPoint(1.8, 1.05), corners[3])))
    }

    @Test fun anExtraPersonBesideTheCourtDoesNotReplaceThePlayer() {
        val picker = PlayerPicker(1)
        assertEquals(listOf(FloorPoint(2.0, 9.0)), picker.pick(listOf(FloorPoint(2.0, 9.0)), true, 0.0))
        // Juge assis au bord : la position suivie l’emporte sur l’ordre de détection.
        assertEquals(listOf(FloorPoint(2.3, 9.2)), picker.pick(listOf(FloorPoint(6.3, 8.0), FloorPoint(2.3, 9.2)), true, 0.2))
        // Aucune mémoire de l’autre côté : le joueur le plus central est retenu.
        assertEquals(listOf(FloorPoint(3.4, 3.0)), picker.pick(listOf(FloorPoint(-0.4, 2.0), FloorPoint(3.4, 3.0)), false, 0.2))
        assertEquals(
            listOf(FloorPoint(2.0, 9.0), FloorPoint(5.0, 11.0)),
            PlayerPicker.complete(listOf(FloorPoint(2.0, 9.0)), listOf(FloorPoint(2.3, 9.2), FloorPoint(5.0, 11.0))),
        )
    }

    @Test fun thePeakGivesTheShuttleCenterOrNothing() {
        val size = ShuttleReader.Width * ShuttleReader.Height
        val heat = FloatArray(size * 2)
        for (y in 99..101) for (x in 199..202) heat[size + y * ShuttleReader.Width + x] = 0.8f
        heat[size + 100 * ShuttleReader.Width + 200] = 0.9f
        val (point, confidence) = ShuttleReader.peak(heat, 1)!!
        assertEquals(201.0 / 512, point.x, 1e-9)
        assertEquals(100.5 / 288, point.y, 1e-9)
        assertEquals(0.9, confidence, 1e-6)
        assertNull(ShuttleReader.peak(heat, 0))
        heat[5] = 0.39f
        assertNull(ShuttleReader.peak(heat, 0))
        heat[5] = Float.NaN
        assertNull(ShuttleReader.peak(heat, 0))
    }

    @Test fun theBackgroundForgetsWhatMoves() {
        val frames = listOf(200, 10, 200, 255, 200).map { byteArrayOf(it.toByte(), 7) }
        assertArrayEquals(byteArrayOf(200.toByte(), 7), ShuttleReader.median(frames))
    }

    @Test fun theTrajectorySurvivesSavingAndIsErased() {
        val folder = Files.createTempDirectory("volant").toFile()
        val track = ShuttleTrack(folder)
        val report = UUID.randomUUID().toString()
        val dots = List(5) { ShuttleDot(it / 4.0, FloorPoint(0.25, 0.5 + it / 16.0), 1.0) }
        track.save(dots, report)
        assertEquals(dots, track.load(report))
        assertEquals(60, ShuttleTrack.encode(dots).size)
        assertTrue(track.load(UUID.randomUUID().toString()).isEmpty())
        // Fichier tronqué, point hors de l’image et retour en arrière : rien de faux n’est tracé.
        assertTrue(ShuttleTrack.decode(ShuttleTrack.encode(dots).copyOf(59)).isEmpty())
        val wrong = dots.take(2) + ShuttleDot(1.0, FloorPoint(1.5, 0.5), 1.0) + dots[0] + dots[4]
        assertEquals(listOf(dots[0], dots[1], dots[4]), ShuttleTrack.decode(ShuttleTrack.encode(wrong)))
        track.remove(report)
        assertTrue(track.load(report).isEmpty())
        track.save(dots, report)
        track.erase()
        assertTrue(!folder.exists())
    }

    /** Terrain blanc sur fond vert, avec toutes ses lignes. */
    private fun court(corners: List<FloorPoint>): IntArray {
        val pixels = IntArray(CourtLines.Width * CourtLines.Height) { 0x2E6B4F }
        val map = CourtMap.of(corners)!!
        fun line(a: FloorPoint, b: FloorPoint) = repeat(3000) {
            val p = map.screen(a + (b - a) * (it / 2999.0))
            val x = (p.x * CourtLines.Width).roundToInt()
            val y = (p.y * CourtLines.Height).roundToInt()
            for (dy in 0..1) for (dx in 0..1) if (x + dx in 0 until CourtLines.Width && y + dy in 0 until CourtLines.Height) {
                pixels[(y + dy) * CourtLines.Width + x + dx] = 0xF0F0F0
            }
        }
        for (x in listOf(0.0, 0.46, 5.64, 6.1)) line(FloorPoint(x, 0.0), FloorPoint(x, 13.4))
        for (y in listOf(0.0, 0.76, 4.72, 8.68, 12.64, 13.4)) line(FloorPoint(0.0, y), FloorPoint(6.1, y))
        line(FloorPoint(3.05, 0.0), FloorPoint(3.05, 4.72))
        line(FloorPoint(3.05, 8.68), FloorPoint(3.05, 13.4))
        return pixels
    }

    @Test fun theWholeCourtIsFoundFromItsLines() {
        val corners = listOf(FloorPoint(0.33, 0.36), FloorPoint(0.68, 0.36), FloorPoint(0.82, 0.90), FloorPoint(0.19, 0.90))
        val found = CourtLines.detect(court(corners))
        assertNotNull(found)
        corners.zip(found!!).forEach { (a, b) -> assertEquals(0.0, a.distance(b), 0.012) }
        assertNull(CourtLines.detect(IntArray(CourtLines.Width * CourtLines.Height) { 0x2E6B4F }))
        assertNull(CourtLines.detect(IntArray(CourtLines.Width * CourtLines.Height) { 0xF0F0F0 }))
    }
}
