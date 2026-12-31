package ca.bcr.app.analyst

/**
 * Garde le bon nombre de joueurs par côté. Un juge ou un voisin au bord du terrain ne doit pas
 * interrompre le suivi : le point le plus proche de la dernière position l’emporte.
 */
internal class PlayerPicker(private val required: Int) {
    private class Seen(val points: List<FloorPoint>, val time: Double)

    private val last = arrayOfNulls<Seen>(2)

    fun pick(points: List<FloorPoint>, near: Boolean, time: Double, count: Int = required): List<FloorPoint> {
        val side = if (near) 1 else 0
        var chosen = points
        if (points.size > count) {
            val anchors = last[side]?.takeIf { time - it.time <= 1.5 }?.points ?: listOf(FloorPoint(3.05, if (near) 9.8 else 3.6))
            chosen = points.sortedBy { p -> anchors.minOf(p::distance) }.take(count)
        }
        if (chosen.size == required) last[side] = Seen(chosen, time)
        return chosen
    }

    companion object {
        /** Une même personne vue par deux méthodes compte une fois. */
        fun complete(points: List<FloorPoint>, extra: List<FloorPoint>): List<FloorPoint> =
            extra.fold(points) { all, p -> if (all.all { it.distance(p) > 0.9 }) all + p else all }
    }
}
