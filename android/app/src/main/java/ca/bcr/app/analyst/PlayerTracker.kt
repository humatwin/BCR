package ca.bcr.app.analyst

import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max

/**
 * Cherche les joueurs autour de leur dernière position, avec une recherche complète de temps en temps
 * ou dès qu’un joueur manque. Réglages mesurés sur vidéos, voir `docs/ETUDE-ANALYSTE.md`.
 */
internal class PlayerTracker(private val map: CourtMap, doubles: Boolean, private val width: Int, private val height: Int) {
    private class Spot(val floor: FloorPoint, val both: Boolean, val sure: Double)
    private class Seen(val points: List<FloorPoint>, val time: Double)

    /** Zone à lire, et sa place dans l’image de réglage. */
    private class Zone(val side: Int, val square: Square)

    private val required = if (doubles) 2 else 1
    private val picker = PlayerPicker(required)
    private val last = arrayOfNulls<Seen>(2)
    private var turn = 0

    /**
     * [correction] : de l’image courante vers l’image de réglage. [detect] lit plusieurs zones de
     * l’image courante d’un coup, dans l’ordre reçu.
     */
    suspend fun read(time: Double, correction: Mat3, detect: suspend (List<Square>) -> List<List<List<Ankle>>>): PlayerFrame {
        val n = turn++
        val back = correction.inverse
        val moved = correction != Mat3.Identity
        val followed = BooleanArray(2)
        val zones = (0..1).flatMap { side ->
            val seen = last[side]?.takeIf { time - it.time <= 0.5 && (n + side * Recall / 2) % Recall != 0 }
            val around = seen?.points?.mapNotNull { zone(side, it, back, moved) }
            if (around != null && around.size == required) around.also { followed[side] = true } else everywhere(side, back, moved)
        }
        val spots = look(zones, correction, detect)
        val feet = ArrayList<FloorPoint>()
        val approximate = ArrayList<FloorPoint>()
        for (side in 0..1) {
            var found = distinct(spots[side])
            if (followed[side] && !holds(found, last[side]!!, time)) found = distinct(look(everywhere(side, back, moved), correction, detect)[side])
            val near = side == 1
            val known = picker.pick(found.filter { it.both }.map { it.floor }, near, time)
            // Une seule cheville lisible : position moins précise, en secours.
            val rest = if (known.size < required) picker.pick(found.filter { !it.both }.map { it.floor }, near, time, required - known.size) else emptyList()
            feet += known
            approximate += rest
            (known + rest).let { if (it.size == required) last[side] = Seen(it, time) }
        }
        return PlayerFrame(time, feet, approximate)
    }

    /** Le suivi tient si chaque joueur attendu est là, sans bond impossible. */
    private fun holds(found: List<Spot>, seen: Seen, time: Double): Boolean {
        val reach = 2 * max(1.0, (time - seen.time) / 0.2)
        return seen.points.all { p -> found.any { it.floor.distance(p) <= reach } } && found.size >= required
    }

    private suspend fun look(zones: List<Zone>, correction: Mat3, detect: suspend (List<Square>) -> List<List<List<Ankle>>>): List<List<Spot>> {
        val sides = List(2) { ArrayList<Spot>() }
        val results = detect(zones.map { it.square })
        for ((zone, people) in zones.zip(results)) for (ankles in people) {
            val half = zone.square.size / 2
            val feet = ankles.filter {
                it.visibility >= 0.3 && abs(it.x - zone.square.x) < half && abs(it.y - zone.square.y) < half &&
                    it.x > 0 && it.y > 0 && it.x < width && it.y < height
            }
            if (feet.isEmpty()) continue
            val image = FloorPoint(feet.sumOf { it.x } / feet.size / width, feet.sumOf { it.y } / feet.size / height)
            val floor = map.floor(correction.move(image)) ?: continue
            if ((floor.y > 6.7) == (zone.side == 1)) sides[zone.side] += Spot(floor, feet.size == 2, feet.minOf { it.visibility })
        }
        return sides
    }

    /** Une personne vue dans plusieurs zones compte une fois, avec sa meilleure lecture. */
    private fun distinct(spots: List<Spot>): List<Spot> {
        val kept = ArrayList<Spot>()
        for (s in spots.sortedWith(compareByDescending<Spot> { it.both }.thenByDescending { it.sure })) {
            if (kept.none { it.floor.distance(s.floor) <= 0.9 }) kept += s
        }
        return kept
    }

    private fun everywhere(side: Int, back: Mat3, moved: Boolean): List<Zone> = (0..1).flatMap { k ->
        listOf(1.0, 3.05, 5.1).mapNotNull { x -> zone(side, FloorPoint(x, side * 6.7 + 6.7 * (k + 0.6) / 2), back, moved) }
    }

    /** Carré de 3,4 mètres à la profondeur du joueur, surtout au-dessus de ses pieds. */
    private fun zone(side: Int, floor: FloorPoint, back: Mat3, moved: Boolean): Zone? {
        val feet = map.screen(floor)
        val meter = (map.screen(FloorPoint(6.1, floor.y)).x - map.screen(FloorPoint(0.0, floor.y)).x) * width / 6.1
        var size = 3.4 * meter
        var center = FloorPoint(feet.x, feet.y - 0.22 * size / height)
        if (moved) {
            // La même zone, retrouvée dans l’image courante.
            val right = back.move(center + FloorPoint(size / 2 / width, 0.0))
            val left = back.move(center - FloorPoint(size / 2 / width, 0.0))
            size = hypot((right.x - left.x) * width, (right.y - left.y) * height)
            center = back.move(center)
        }
        val x = center.x * width
        val y = center.y * height
        val seenWidth = minOf(width.toDouble(), x + size / 2) - max(0.0, x - size / 2)
        val seenHeight = minOf(height.toDouble(), y + size / 2) - max(0.0, y - size / 2)
        return if (size.isFinite() && seenWidth >= 40 && seenHeight >= 40) Zone(side, Square(x, y, size)) else null
    }

    private companion object {
        /** Une recherche complète tous les dix relevés, à tour de rôle pour les deux côtés. */
        const val Recall = 10
    }
}
