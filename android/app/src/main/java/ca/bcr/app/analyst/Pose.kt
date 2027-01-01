package ca.bcr.app.analyst

import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/** Cheville lue dans l’image à l’endroit, en pixels. */
internal data class Ankle(val x: Double, val y: Double, val visibility: Double)

/**
 * Chevilles des personnes d’une zone. Même méthode que le Pose Landmarker de MediaPipe, avec ses deux
 * réseaux « lite » : trouver les personnes, puis lire le corps de chacune. La bibliothèque elle-même
 * n’est pas utilisée : elle envoie des mesures d’usage à Google.
 *
 * Un objet par fil. Comparé à MediaPipe 1.5.0, voir `docs/ETUDE-ANALYSTE.md`.
 */
internal class PoseReader(private val people: Network, private val body: Network) : AutoCloseable {
    private class Person(val score: Double, val x0: Double, val y0: Double, val x1: Double, val y1: Double, val points: DoubleArray)

    private val wide = FloatArray(Wide * Wide * 3)
    private val close = FloatArray(Close * Close * 3)

    /** Les deux chevilles de chaque personne trouvée dans [zone]. */
    fun read(frame: Frame, zone: Square): List<List<Ankle>> {
        frame.sample(zone, Wide, wide, -1f, 1f)
        val out = people.run(wide)
        val persons = find(out.of(Anchors * 12), out.of(Anchors))
        return persons.mapNotNull { person ->
            val center = zone.place(person.points[0], person.points[1])
            val top = zone.place(person.points[2], person.points[3])
            // Le corps tient dans un cercle centré sur les hanches ; il est lu redressé.
            val size = 2.5 * hypot(top.x - center.x, top.y - center.y)
            if (size < 8) return@mapNotNull null
            val square = Square(center.x, center.y, size, PI / 2 - atan2(center.y - top.y, top.x - center.x))
            frame.sample(square, Close, close, 0f, 1f)
            val found = body.run(close)
            if (found.of(1)[0] < Confidence) return@mapNotNull null
            val marks = found.of(39 * 5)
            val heat = found.of(Grid * Grid * 39)
            listOf(27, 28).map { ankle(it, marks, heat, square) }
        }
    }

    private fun List<FloatArray>.of(size: Int) = firstOrNull { it.size == size } ?: throw AnalystFailure(Trouble.Unavailable)

    private fun find(boxes: FloatArray, scores: FloatArray): List<Person> {
        var left = scores.indices.mapNotNull { i ->
            val score = sigmoid(scores[i].toDouble())
            if (score < Confidence) return@mapNotNull null
            val o = i * 12
            val ax = Grids[2 * i]
            val ay = Grids[2 * i + 1]
            val x = boxes[o] / Wide.toDouble() + ax
            val y = boxes[o + 1] / Wide.toDouble() + ay
            val w = boxes[o + 2] / Wide.toDouble() / 2
            val h = boxes[o + 3] / Wide.toDouble() / 2
            val points = DoubleArray(4) { boxes[o + 4 + it] / Wide.toDouble() + if (it % 2 == 0) ax else ay }
            Person(score, x - w, y - h, x + w, y + h, points)
        }.sortedByDescending { it.score }
        val kept = ArrayList<Person>()
        while (left.isNotEmpty() && kept.size < Most) {
            // Les cadres qui se recouvrent sont la même personne : leurs points font une moyenne pondérée.
            val best = left.first()
            val (same, others) = left.partition { it === best || overlap(it, best) > 0.5 }
            val total = same.sumOf { it.score }
            val points = DoubleArray(4) { k -> same.sumOf { it.score * it.points[k] } / total }
            kept += Person(best.score, best.x0, best.y0, best.x1, best.y1, points)
            left = others
        }
        return kept
    }

    private fun overlap(a: Person, b: Person): Double {
        val w = min(a.x1, b.x1) - max(a.x0, b.x0)
        val h = min(a.y1, b.y1) - max(a.y0, b.y0)
        if (w <= 0 || h <= 0) return 0.0
        return w * h / ((a.x1 - a.x0) * (a.y1 - a.y0) + (b.x1 - b.x0) * (b.y1 - b.y0) - w * h)
    }

    private fun ankle(index: Int, marks: FloatArray, heat: FloatArray, square: Square): Ankle {
        var x = marks[index * 5] / Close.toDouble()
        var y = marks[index * 5 + 1] / Close.toDouble()
        // La carte de chaleur précise la position quand elle est assez nette.
        val cx = (x * Grid).toInt()
        val cy = (y * Grid).toInt()
        if (x >= 0 && y >= 0 && cx < Grid && cy < Grid) {
            var best = 0.0
            var sum = 0.0
            var sx = 0.0
            var sy = 0.0
            for (j in max(0, cy - 3)..min(Grid - 1, cy + 3)) for (i in max(0, cx - 3)..min(Grid - 1, cx + 3)) {
                val p = sigmoid(heat[(j * Grid + i) * 39 + index].toDouble())
                best = max(best, p)
                sum += p
                sx += p * i
                sy += p * j
            }
            if (best >= 0.5) {
                x = sx / sum / Grid
                y = sy / sum / Grid
            }
        }
        val p = square.place(x, y)
        return Ankle(p.x, p.y, sigmoid(marks[index * 5 + 3].toDouble()))
    }

    override fun close() {
        people.close()
        body.close()
    }

    companion object {
        const val Wide = 224
        const val Close = 256
        private const val Grid = 64
        private const val Most = 4
        private const val Confidence = 0.3
        private const val Anchors = 2254

        /** Centres des cadres du réseau : grilles de 28, 14 et 7 cases de côté. */
        private val Grids = DoubleArray(Anchors * 2).also { all ->
            var o = 0
            for ((n, each) in listOf(28 to 2, 14 to 2, 7 to 6)) for (y in 0 until n) for (x in 0 until n) repeat(each) {
                all[o++] = (x + 0.5) / n
                all[o++] = (y + 0.5) / n
            }
        }

        private fun sigmoid(v: Double) = 1 / (1 + exp(-v.coerceIn(-100.0, 100.0)))
    }
}
