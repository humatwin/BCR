package ca.bcr.app.analyst

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Mêmes cas que `AnalystTests.swift`. */
class CourtTest {
    @Test fun projectionAndMirroredEnds() {
        val map = CourtMap.of(CourtMap.Initial)!!
        val expected = listOf(FloorPoint(0.0, 0.0), FloorPoint(6.1, 0.0), FloorPoint(6.1, 13.4), FloorPoint(0.0, 13.4))
        CourtMap.Initial.zip(expected).forEach { (image, floor) ->
            val point = map.floor(image)!!
            assertEquals(floor.x, point.x, 0.0001)
            assertEquals(floor.y, point.y, 0.0001)
        }
        assertNull(map.floor(FloorPoint(0.0, 0.0)))
        assertNull(CourtMap.of(List(4) { FloorPoint.Zero }))
        assertNull(CourtMap.of(CourtMap.Initial.reversed()))
        assertNull(CourtMap.half(FloorPoint(0.0, 2.0), true))
        assertEquals(FloorPoint(0.0, 6.7), CourtMap.half(FloorPoint(6.1, 0.0), false))
        val setup = AnalystSetup(changes = listOf(70.0, 120.0))
        assertTrue(setup.isNear(0.0))
        assertFalse(setup.isNear(70.0))
        assertTrue(setup.isNear(120.0))
    }

    @Test fun gapsJumpsAndAmbiguousDetectionsAreNotBilledAsMovement() {
        val track = MovementTracker(false, 10.0)
        val a = FloorPoint(1.0, 2.0)
        val b = FloorPoint(5.0, 5.0)
        track.observe(listOf(a), 0.0)
        track.observe(listOf(b), 0.1)
        track.observe(listOf(a, b), 0.2)
        track.observe(listOf(a), 0.3)
        track.observe(listOf(b), 3.0)
        track.observe(listOf(b), 3.2)
        val result = track.finish()
        assertEquals(0.0, result.distance, 0.0)
        assertEquals(0.2, result.seconds, 0.001)
        assertFalse(result.reliable(10.0))
    }

    @Test fun doublesPartnersCanSwitchDetectionOrderWithoutAddingDistance() {
        val track = MovementTracker(true, 4.0)
        val a = FloorPoint(1.0, 3.0)
        val b = FloorPoint(5.0, 3.0)
        for (i in 0..20) track.observe(if (i % 2 == 0) listOf(a, b) else listOf(b, a), i / 5.0)
        val stats = track.finish()
        assertEquals(0.0, stats.distance, 0.0)
        assertEquals(4.0, stats.parallel, 0.0001)
        assertEquals(4.0, stats.spacing / stats.seconds, 0.0001)
        assertEquals(stats.seconds, stats.zones.sum(), 0.0001)
        assertEquals(2.0, stats.zones[3], 0.0001)
        assertNull(stats.fastShare)
        assertFalse(stats.reliable(4.0))
    }

    @Test fun returnPaceAndZones() {
        val track = MovementTracker(false, 4.0)
        for (i in 0..20) track.observe(listOf(FloorPoint(3.05, if (i in 6..12) 1.0 else 3.35)), i / 5.0)
        val stats = track.finish()
        assertTrue(stats.reliable(4.0))
        assertEquals(1, stats.recoveries.size)
        assertEquals(1, stats.netVisits)
        assertTrue(stats.peak > 1)
        assertEquals(0.0, stats.lateral, 0.0)
        assertEquals(4.0, stats.zones.sum(), 0.001)
        assertNull(PaceGroups.threshold(List(18) { 1.0 }))
        assertEquals(2.0, PaceGroups.threshold(listOf(0.0, 0.0, 0.0, 0.0, 4.0, 4.0, 4.0, 4.0))!!, 0.0)
    }

    @Test fun cameraSectionUsesCourtDepthAndRejectsAffineViews() {
        val map = CourtMap.of(CourtMap.Initial)!!
        val camera = CourtCamera.of(map, 16.0 / 9)!!
        val foot = map.screen(FloorPoint(2.1, 6.7))
        val base = camera.section(foot, 6.7)!!
        assertEquals(2.1, base.x, 0.001)
        assertEquals(0.0, base.height, 0.001)
        assertTrue(camera.section(foot - FloorPoint(0.0, 0.08), 6.7)!!.height > 0)
        val flat = CourtMap.of(listOf(FloorPoint(0.2, 0.2), FloorPoint(0.8, 0.2), FloorPoint(0.8, 0.8), FloorPoint(0.2, 0.8)))!!
        assertNull(CourtCamera.of(flat, 1.5))
        assertNull(CourtCamera.of(map, Double.NaN))
    }

    @Test fun skewedCornersStillGiveFlightDirections() {
        val corners = listOf(FloorPoint(0.2736, 0.3547), FloorPoint(0.7278, 0.3744), FloorPoint(0.8000, 0.8350), FloorPoint(0.1917, 0.8399))
        val map = CourtMap.of(corners)!!
        assertNull(CourtCamera.of(map, 16.0 / 9))
        assertNotNull(CourtCamera.of(map, 16.0 / 9, 0.5))
        assertFalse(LowCamera.applies(corners, 16.0 / 9))
    }
}
