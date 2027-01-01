package ca.bcr.app.analyst

import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Portage de `ios/BCR/Analyst/AnalystCourtLines.swift`.
 *
 * Suggestion pour un terrain entier, vu de derrière. Cherche deux lignes de fond et vérifie les lignes
 * latérales du simple et du double dans la perspective du terrain.
 */
internal object CourtLines {
    const val Width = 720
    const val Height = 406

    private class Baseline(val left: FloorPoint, val right: FloorPoint, val support: Int) {
        val width get() = right.x - left.x
    }

    private val Slopes = intArrayOf(0, -2, 2, -4, 4, -7, 7, -10, 10, -14, 14)

    /** [pixels] : image étirée en 720 × 406, une couleur ARGB par pixel. */
    fun detect(pixels: IntArray): List<FloorPoint>? {
        require(pixels.size == Width * Height)
        val mask = BooleanArray(pixels.size) {
            val c = pixels[it]
            val r = c shr 16 and 255
            val g = c shr 8 and 255
            val b = c and 255
            val low = min(r, min(g, b))
            val high = max(r, max(g, b))
            low > 110 && high > 180 && high - low < 115
        }
        val lines = (28 until Height - 3).mapNotNull { y ->
            var best: Baseline? = null
            for (slope in Slopes) line(mask, y, slope)?.let { if (it.support > (best?.support ?: 0)) best = it }
            best
        }
        var highest = 0.0
        var corners: List<FloorPoint>? = null
        for (a in lines) {
            if (a.left.y >= 0.60 * Height) continue
            for (b in lines) {
                if (b.left.y <= 0.56 * Height || b.left.y - a.left.y <= 0.23 * Height) continue
                if (b.width <= a.width * 1.08 || b.width >= a.width * 3) continue
                if (b.left.x >= a.left.x + 10 || b.right.x <= a.right.x - 10) continue
                var total = 0
                var weakest = 51
                for (x in Sides) {
                    val hits = hits(mask, a.left + (a.right - a.left) * x, b.left + (b.right - b.left) * x)
                    weakest = min(weakest, hits)
                    total += hits
                }
                // Les lignes de service du double peuvent aussi traverser le terrain entier. Favoriser les
                // lignes les plus éloignées, puis examiner la continuité.
                val value = total + 0.40 * (b.left.y - a.left.y) + 0.10 * (a.support + b.support)
                if (weakest >= 21 && total >= 132 && value > highest) {
                    highest = value
                    corners = listOf(a.left, a.right, b.right, b.left).map { it / FloorPoint(Width.toDouble(), Height.toDouble()) }
                }
            }
        }
        return corners?.takeIf { CourtMap.of(it) != null }
    }

    /** Côtés du double et du simple, en part de la largeur. */
    private val Sides = doubleArrayOf(0.0, 0.46 / 6.1, 1 - 0.46 / 6.1, 1.0)

    private fun hits(mask: BooleanArray, start: FloorPoint, end: FloorPoint): Int = (1..50).count { j ->
        val p = start + (end - start) * (j / 51.0)
        val k = p.y.roundToInt() * Width + p.x.roundToInt()
        k > 2 && k < mask.size - 2 && (mask[k] || mask[k - 1] || mask[k + 1] || mask[k - 2] || mask[k + 2])
    }

    private fun line(mask: BooleanArray, y: Int, slope: Int): Baseline? {
        val w = Width
        fun row(x: Int) = y + (x - w / 2) * slope / 360
        val xs = IntArray(w)
        var count = 0
        var start = -1
        var last = -1
        var best: Baseline? = null
        fun record() {
            if (count <= 116 || count <= (best?.support ?: 0) || start >= w / 2 || last <= w / 2 || count <= 0.68 * (last - start)) return
            var a = 0
            var b = count - 1
            while (a < b - 9 && xs[a + 7] - xs[a] > 10) a++
            while (b > a + 9 && xs[b] - xs[b - 7] > 10) b--
            val l = xs[a]
            val r = xs[b]
            if (r - l <= 116) return
            best = Baseline(FloorPoint(l.toDouble(), row(l).toDouble()), FloorPoint(r.toDouble(), row(r).toDouble()), b - a)
        }
        for (x in 1 until w - 1) {
            val j = row(x)
            if (j <= 0 || j >= Height - 1) continue
            val k = j * w + x
            if (mask[k] || mask[k - w] || mask[k + w]) {
                if (x - last > 28 || start == -1) {
                    record()
                    start = x
                    count = 0
                }
                xs[count++] = x
                last = x
            }
        }
        record()
        return best
    }
}
