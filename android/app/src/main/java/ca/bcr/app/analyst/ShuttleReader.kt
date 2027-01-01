package ca.bcr.app.analyst

import kotlin.math.max
import kotlin.math.min

/** Partie de l’image, normalisée depuis le haut gauche. Peut la dépasser. */
internal data class Region(val x: Double, val y: Double, val width: Double, val height: Double) {
    operator fun contains(p: FloorPoint) = p.x in x..x + width && p.y in y..y + height
    val whole get() = this == Whole

    companion object {
        val Whole = Region(0.0, 0.0, 1.0, 1.0)
    }
}

/** Entrée et sortie du réseau du volant. Portage du calcul de `ios/BCR/Analyst/ShuttleDetector.swift`. */
internal object ShuttleReader {
    const val Width = 512
    const val Height = 288

    /** Images lues à chaque passage, après le fond. */
    const val Batch = 8

    /**
     * Cadre 16:9 où le terrain occupe la même place que dans les vidéos d’entraînement du réseau. Une
     * vidéo large ou verticale garde ainsi un volant de plusieurs pixels.
     */
    fun region(corners: List<FloorPoint>, width: Int, height: Int): Region {
        if (width <= 0 || height <= 0 || corners.isEmpty()) return Region.Whole
        val iw = width.toDouble()
        val ih = height.toDouble()
        val left = corners.minOf { it.x } * iw
        val right = corners.maxOf { it.x } * iw
        val top = corners.minOf { it.y } * ih
        val bottom = corners.maxOf { it.y } * ih
        val full = max(iw, ih * 16 / 9)
        // Largeur du terrain, puis hauteur du terrain avec l’espace pour les volants hauts.
        var w = max((right - left) / 0.60, (bottom - top) / 0.60 * 16 / 9)
        // Une vue déjà serrée reste entière.
        if (w > full * 0.65 && iw / ih in 1.6..1.95) return Region.Whole
        w = min(w, full)
        val h = w * 9 / 16
        val x = if (w <= iw) min(max(0.0, (left + right - w) / 2), iw - w) else (iw - w) / 2
        val y = if (h <= ih) min(max(0.0, bottom - 0.93 * h), ih - h) else (ih - h) / 2
        return Region(x / iw, y / ih, w / iw, h / ih)
    }

    /** Position du volant dans la carte de chaleur [index] d’un passage, ou rien si le pic est trop faible. */
    fun peak(heat: FloatArray, index: Int): Pair<FloorPoint, Double>? {
        val size = Width * Height
        val from = index * size
        var at = from
        for (i in from + 1 until from + size) if (heat[i] > heat[at]) at = i
        val peak = heat[at]
        if (!peak.isFinite() || peak < 0.40f) return null
        val u = (at - from) % Width
        val v = (at - from) / Width
        val floor = max(0.35f, peak * 0.55f)
        var x = 0.0
        var y = 0.0
        var count = 0
        for (j in max(0, v - 5)..min(Height - 1, v + 5)) for (i in max(0, u - 5)..min(Width - 1, u + 5)) {
            if (heat[from + j * Width + i] <= floor) continue
            x += i + 0.5
            y += j + 0.5
            count++
        }
        return FloorPoint(x / count / Width, y / count / Height) to peak.toDouble()
    }

    /** Médiane exacte de chaque valeur. Plan fixe : les joueurs et le volant disparaissent. */
    fun median(samples: List<ByteArray>): ByteArray {
        val values = IntArray(samples.size)
        return ByteArray(samples.first().size) { i ->
            for (k in samples.indices) values[k] = samples[k][i].toInt() and 255
            values.sort()
            values[values.size / 2].toByte()
        }
    }
}
