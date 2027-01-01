package ca.bcr.app.analyst

import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/** Passage des couleurs de la vidéo au rouge, vert, bleu. */
internal class Tones(bt709: Boolean, full: Boolean) {
    private val s = if (full) 1f else 255f / 224
    val ky = if (full) 1f else 255f / 219
    val y0 = if (full) 0f else 16f
    val rv = s * if (bt709) 1.5748f else 1.402f
    val gu = s * if (bt709) 0.1873f else 0.3441f
    val gv = s * if (bt709) 0.4681f else 0.7141f
    val bu = s * if (bt709) 1.8556f else 1.772f
}

private fun whole(v: Float) = if (v <= 0f) 0 else if (v >= 255f) 255 else (v + 0.5f).toInt()

/** Carré de l’image à l’endroit, en pixels. [turn] en radians, sens horaire à l’écran. */
internal class Square(val x: Double, val y: Double, val size: Double, val turn: Double = 0.0) {
    /** Point du carré, de 0 à 1, replacé dans l’image. */
    fun place(u: Double, v: Double): FloorPoint {
        val dx = (u - 0.5) * size
        val dy = (v - 0.5) * size
        return FloorPoint(x + dx * cos(turn) - dy * sin(turn), y + dx * sin(turn) + dy * cos(turn))
    }
}

/**
 * Image décodée, en luminance et couleurs séparées, telle qu’elle est rangée dans la vidéo.
 * [quarter] : quarts de tour à droite pour la voir à l’endroit. Sans rien d’Android : testée sur ordinateur.
 */
internal class Frame(val rawWidth: Int, val rawHeight: Int, val quarter: Int) {
    val chromaWidth = (rawWidth + 1) / 2
    val chromaHeight = (rawHeight + 1) / 2
    val luma = ByteArray(rawWidth * rawHeight)
    val blue = ByteArray(chromaWidth * chromaHeight)
    val red = ByteArray(chromaWidth * chromaHeight)
    var tones = Tones(bt709 = true, full = false)
    var time = 0.0

    /** Dimensions à l’endroit. */
    val width = if (quarter % 2 == 0) rawWidth else rawHeight
    val height = if (quarter % 2 == 0) rawHeight else rawWidth

    fun fits(width: Int, height: Int, quarter: Int) = rawWidth == width && rawHeight == height && this.quarter == quarter

    /** Colonne, dans la vidéo, d’un point de l’image à l’endroit. */
    private fun rawX(x: Double, y: Double) = when (quarter) {
        0 -> x
        1 -> y
        2 -> rawWidth - x
        else -> rawWidth - y
    }

    private fun rawY(x: Double, y: Double) = when (quarter) {
        0 -> y
        1 -> rawHeight - x
        2 -> rawHeight - y
        else -> x
    }

    /**
     * Carré de l’image lu en [n] × [n] points, rouge, vert et bleu à la suite, entre [low] et [high].
     * Même lecture que MediaPipe : bilinéaire, noire hors de l’image.
     */
    fun sample(square: Square, n: Int, into: FloatArray, low: Float, high: Float) {
        val from = square.place(0.0, 0.0)
        val right = square.place(1.0, 0.0)
        val down = square.place(0.0, 1.0)
        var px = rawX(from.x, from.y)
        var py = rawY(from.x, from.y)
        val ux = (rawX(right.x, right.y) - px) / n
        val uy = (rawY(right.x, right.y) - py) / n
        val vx = (rawX(down.x, down.y) - px) / n
        val vy = (rawY(down.x, down.y) - py) / n
        // Les coordonnées comptent le centre du pixel comme un entier, dans le sens de l’image à l’endroit.
        if (quarter == 2 || quarter == 3) px -= 1.0
        if (quarter == 1 || quarter == 2) py -= 1.0
        val t = tones
        val scale = (high - low) / 255f
        var o = 0
        for (j in 0 until n) {
            for (i in 0 until n) {
                val x = px + i * ux + j * vx
                val y = py + i * uy + j * vy
                val x0 = floor(x).toInt()
                val y0 = floor(y).toInt()
                if (x0 < -1 || y0 < -1 || x0 >= rawWidth || y0 >= rawHeight) {
                    into[o++] = low
                    into[o++] = low
                    into[o++] = low
                    continue
                }
                val fx = (x - x0).toFloat()
                val fy = (y - y0).toFloat()
                val a = (1 - fx) * (1 - fy)
                val b = fx * (1 - fy)
                val c = (1 - fx) * fy
                val d = fx * fy
                val l = x0 >= 0
                val r = x0 + 1 < rawWidth
                val u = y0 >= 0
                val w = y0 + 1 < rawHeight
                var weight = 0f
                var luma = 0f
                val at = y0 * rawWidth + x0
                if (l && u) { weight += a; luma += a * (this.luma[at].toInt() and 255) }
                if (r && u) { weight += b; luma += b * (this.luma[at + 1].toInt() and 255) }
                if (l && w) { weight += c; luma += c * (this.luma[at + rawWidth].toInt() and 255) }
                if (r && w) { weight += d; luma += d * (this.luma[at + rawWidth + 1].toInt() and 255) }
                // Centre d’un point de couleur : entre deux points de luminance.
                val cx = ((x - 0.5) / 2).coerceIn(0.0, (chromaWidth - 1).toDouble())
                val cy = ((y - 0.5) / 2).coerceIn(0.0, (chromaHeight - 1).toDouble())
                val cx0 = cx.toInt()
                val cy0 = cy.toInt()
                val gx = (cx - cx0).toFloat()
                val gy = (cy - cy0).toFloat()
                val k = cy0 * chromaWidth + cx0
                val dx = if (cx0 + 1 < chromaWidth) 1 else 0
                val dy = if (cy0 + 1 < chromaHeight) chromaWidth else 0
                val cb = mix(blue, k, dx, dy, gx, gy) - 128
                val cr = mix(red, k, dx, dy, gx, gy) - 128
                val base = t.ky * (luma - t.y0 * weight)
                into[o++] = low + scale * (base + weight * t.rv * cr).coerceIn(0f, 255f)
                into[o++] = low + scale * (base - weight * (t.gu * cb + t.gv * cr)).coerceIn(0f, 255f)
                into[o++] = low + scale * (base + weight * t.bu * cb).coerceIn(0f, 255f)
            }
        }
    }

    private fun mix(p: ByteArray, k: Int, dx: Int, dy: Int, fx: Float, fy: Float): Float {
        val top = (p[k].toInt() and 255) * (1 - fx) + (p[k + dx].toInt() and 255) * fx
        val low = (p[k + dy].toInt() and 255) * (1 - fx) + (p[k + dx + dy].toInt() and 255) * fx
        return top * (1 - fy) + low * fy
    }

    /** Toute l’image réduite, en ARGB. */
    fun pixels(width: Int, height: Int): IntArray {
        val small = Reduced(width, height).also { it.read(this, Region.Whole) }
        val rgb = ByteArray(3)
        return IntArray(width * height) { i ->
            small.color(i, tones, rgb, 0)
            (255 shl 24) or ((rgb[0].toInt() and 255) shl 16) or ((rgb[1].toInt() and 255) shl 8) or (rgb[2].toInt() and 255)
        }
    }

    /** Niveaux de gris de toute l’image, pour suivre la caméra. */
    fun gray(): Gray {
        val w = CameraMotion.Width
        val h = CameraMotion.height(width, height)
        val out = FloatArray(w * h)
        reduce(luma, rawWidth, rawHeight, 1, Region.Whole, w, h, out)
        for (i in out.indices) out[i] = (tones.ky * (out[i] - tones.y0)).coerceIn(0f, 255f)
        return Gray(w, h, out)
    }

    /**
     * Partie [region] d’un plan, à l’endroit, réduite par moyenne de surface. Une valeur hors de l’image
     * vaut [Outside].
     */
    fun reduce(plane: ByteArray, planeWidth: Int, planeHeight: Int, step: Int, region: Region, w: Int, h: Int, out: FloatArray) {
        val x0 = rawX(region.x * width, region.y * height) / step
        val y0 = rawY(region.x * width, region.y * height) / step
        val x1 = rawX((region.x + region.width) * width, (region.y + region.height) * height) / step
        val y1 = rawY((region.x + region.width) * width, (region.y + region.height) * height) / step
        val turned = quarter % 2 == 1
        val columns = Axis(x0, x1, planeWidth, if (turned) h else w)
        val rows = Axis(y0, y1, planeHeight, if (turned) w else h)
        val line = FloatArray(columns.count)
        val sum = FloatArray(columns.count)
        var have = -1
        for (r in 0 until rows.count) {
            sum.fill(if (rows.empty(r)) Outside else 0f)
            for (k in 0 until rows.size(r)) {
                val source = rows.first[r] + k
                if (source != have) {
                    have = source
                    val from = source * planeWidth
                    for (c in 0 until columns.count) {
                        var s = 0f
                        var i = from + columns.first[c]
                        for (q in columns.start[c] until columns.start[c + 1]) s += columns.weights[q] * (plane[i++].toInt() and 255)
                        line[c] = s
                    }
                }
                val z = rows.weights[rows.start[r] + k]
                for (c in sum.indices) sum[c] += z * line[c]
            }
            val stride = if (turned) w else 1
            var o = if (turned) r else r * w
            for (c in sum.indices) {
                out[o] = if (columns.empty(c)) Outside else sum[c]
                o += stride
            }
        }
    }

    /** Pour chaque point réduit, les points d’origine couverts et leur part. Le sens peut être inversé. */
    private class Axis(from: Double, to: Double, size: Int, val count: Int) {
        val first = IntArray(count)
        val start = IntArray(count + 1)
        val weights: FloatArray

        init {
            val step = (to - from) / count
            var all = FloatArray(count * 2 + 8)
            var n = 0
            for (d in 0 until count) {
                val a = max(0.0, min(from + d * step, from + (d + 1) * step))
                val b = min(size.toDouble(), max(from + d * step, from + (d + 1) * step))
                start[d] = n
                if (b - a > 1e-9) {
                    first[d] = floor(a + 1e-9).toInt()
                    val end = min(size - 1, ceil(b - 1e-9).toInt() - 1)
                    if (n + end - first[d] + 1 > all.size) all = all.copyOf(max(all.size * 2, n + end - first[d] + 1))
                    for (i in first[d]..end) all[n++] = ((min(b, i + 1.0) - max(a, i.toDouble())) / (b - a)).toFloat()
                }
            }
            start[count] = n
            weights = all
        }

        fun size(d: Int) = start[d + 1] - start[d]
        fun empty(d: Int) = start[d] == start[d + 1]
    }

    companion object {
        const val Outside = -1000f
    }
}

/** Partie d’une image, réduite et à l’endroit. Réutilisée d’une image à l’autre. */
internal class Reduced(val width: Int, val height: Int) {
    val luma = FloatArray(width * height)
    val blue = FloatArray(width * height)
    val red = FloatArray(width * height)

    fun read(frame: Frame, region: Region) {
        frame.reduce(frame.luma, frame.rawWidth, frame.rawHeight, 1, region, width, height, luma)
        frame.reduce(frame.blue, frame.chromaWidth, frame.chromaHeight, 2, region, width, height, blue)
        frame.reduce(frame.red, frame.chromaWidth, frame.chromaHeight, 2, region, width, height, red)
    }

    /** Faux hors de l’image : [into] n’est pas touché. */
    fun color(i: Int, tones: Tones, into: ByteArray, at: Int): Boolean {
        if (luma[i] < 0 || blue[i] < 0 || red[i] < 0) return false
        write(luma[i], blue[i], red[i], tones, into, at)
        return true
    }

    /** Lecture bilinéaire, [x] et [y] en points depuis le bord. Faux hors de l’image. */
    fun color(x: Double, y: Double, tones: Tones, into: ByteArray, at: Int): Boolean {
        if (x < 0 || y < 0 || x > width || y > height) return false
        val px = (x - 0.5).coerceIn(0.0, width - 1.0)
        val py = (y - 0.5).coerceIn(0.0, height - 1.0)
        val x0 = px.toInt()
        val y0 = py.toInt()
        val fx = (px - x0).toFloat()
        val fy = (py - y0).toFloat()
        val i = y0 * width + x0
        val dx = if (x0 + 1 < width) 1 else 0
        val dy = if (y0 + 1 < height) width else 0
        fun mix(p: FloatArray) = (p[i] * (1 - fx) + p[i + dx] * fx) * (1 - fy) + (p[i + dy] * (1 - fx) + p[i + dx + dy] * fx) * fy
        write(mix(luma), mix(blue), mix(red), tones, into, at)
        return true
    }

    private fun write(y: Float, u: Float, v: Float, t: Tones, into: ByteArray, at: Int) {
        val base = t.ky * (y - t.y0)
        val cb = u - 128
        val cr = v - 128
        into[at] = whole(base + t.rv * cr).toByte()
        into[at + 1] = whole(base - t.gu * cb - t.gv * cr).toByte()
        into[at + 2] = whole(base + t.bu * cb).toByte()
    }
}

/** Dimensions réduites pour l’écran, sans jamais agrandir. */
internal fun fitted(width: Int, height: Int, longest: Int): Pair<Int, Int> {
    val scale = min(1.0, longest.toDouble() / max(width, height))
    return max(1, (width * scale).roundToInt()) to max(1, (height * scale).roundToInt())
}
