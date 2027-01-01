package ca.bcr.app.analyst

import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/** Réseau embarqué : nombres en entrée, un tableau par sortie. */
internal interface Network : AutoCloseable {
    fun run(input: FloatArray): List<FloatArray>
    override fun close() {}
}

/**
 * Prépare les images du réseau du volant et garde les positions lues. Portage de
 * `ios/BCR/Analyst/ShuttleDetector.swift`.
 *
 * [observe] sur le fil de la vidéo, [read] sur celui du réseau : seul [Lot] passe de l’un à l’autre.
 */
internal class ShuttleDetector(corners: List<FloorPoint>, width: Int, height: Int) {
    /** Huit images au plus, avec le recalage de chacune. */
    class Lot {
        val images = Array(ShuttleReader.Batch) { ByteArray(Pixels * 3) }
        val times = ArrayList<Double>()
        val fixes = ArrayList<Mat3>()
        val full get() = times.size == ShuttleReader.Batch

        fun clear() {
            times.clear()
            fixes.clear()
        }
    }

    /** Partie de l’image lue par le réseau. Peut dépasser l’image. */
    val region = ShuttleReader.region(corners, width, height)
    private val motion = CameraMotion()
    private val plain = Reduced(ShuttleReader.Width, ShuttleReader.Height)
    private var wide: Reduced? = null
    private var backdrop: ByteArray? = null
    private val input = FloatArray(Pixels * 27)

    /** Images présentées, lues ou non. */
    var sampled = 0
        private set

    /** Vrai tant que l’image courante n’a plus de repère commun avec l’image de réglage. */
    val lost: Boolean get() = motion.lost
    val correction: Mat3 get() = motion.correction

    /** Positions stabilisées, dans le repère de l’image de réglage : elles servent aux mesures. */
    val dots = ArrayList<ShuttleDot>()

    /** Les mêmes positions dans chaque image d’origine : elles servent au tracé sur la vidéo. */
    val screen = ArrayList<ShuttleDot>()

    /** Fond médian de [still] images réparties dans la vidéo. [reference] : image où les coins ont été placés. */
    fun background(reference: Frame, count: Int, still: (Int) -> Frame?) {
        motion.start(reference.gray())
        val kept = ArrayList<ByteArray>()
        val spare = ArrayList<ByteArray>()
        for (i in 0 until count) {
            val frame = still(i) ?: continue
            // Une vue différente (gros plan, ralenti) fausserait le fond.
            if (motion.update(frame::gray)) kept += ByteArray(Pixels * 3).also { render(frame, it) }
            spare += ByteArray(Pixels * 3).also { render(frame, it, fixed = true) }
        }
        if (spare.isEmpty()) throw AnalystFailure(Trouble.Unreadable)
        val samples = if (kept.size < min(3, spare.size)) {
            // Image de réglage inutilisable (main devant l’objectif, titre) : plan supposé fixe.
            motion.stop()
            spare
        } else kept
        motion.rewind()
        backdrop = ShuttleReader.median(samples).also { pack(it, 0) }
    }

    /** Ajoute l’image à [lot]. Sans repère commun, aucune position ne serait fiable : l’image compte comme non lue. */
    fun observe(frame: Frame, lot: Lot) {
        sampled++
        if (!motion.update(frame::gray)) return
        render(frame, lot.images[lot.times.size])
        lot.fixes += motion.correction
        lot.times += frame.time
    }

    private fun render(frame: Frame, into: ByteArray, fixed: Boolean = false) {
        val back = backdrop
        if (back != null) back.copyInto(into) else into.fill(0)
        if (fixed || !motion.moved) {
            plain.read(frame, region)
            for (i in 0 until Pixels) plain.color(i, frame.tones, into, i * 3)
            return
        }
        // Réduire d’abord avec soin : le recalage seul sauterait un volant de quelques pixels.
        val back2 = motion.correction.inverse
        val ends = listOf(0.0 to 0.0, 1.0 to 0.0, 1.0 to 1.0, 0.0 to 1.0).map { (u, v) -> back2.move(at(u, v)) }
        val left = max(0.0, ends.minOf { it.x })
        val top = max(0.0, ends.minOf { it.y })
        val right = min(1.0, ends.maxOf { it.x })
        val bottom = min(1.0, ends.maxOf { it.y })
        if (right - left < 0.02 || bottom - top < 0.02) return
        val shrink = min(1.0, 2 * max(ShuttleReader.Width / (region.width * frame.width), ShuttleReader.Height / (region.height * frame.height)))
        val w = ceil((right - left) * frame.width * shrink).toInt()
        val h = ceil((bottom - top) * frame.height * shrink).toInt()
        val near = wide?.takeIf { it.width == w && it.height == h } ?: Reduced(w, h).also { wide = it }
        near.read(frame, Region(left, top, right - left, bottom - top))
        for (v in 0 until ShuttleReader.Height) for (u in 0 until ShuttleReader.Width) {
            val p = back2.move(at((u + 0.5) / ShuttleReader.Width, (v + 0.5) / ShuttleReader.Height))
            near.color((p.x - left) / (right - left) * w, (p.y - top) / (bottom - top) * h, frame.tones, into, (v * ShuttleReader.Width + u) * 3)
        }
    }

    private fun at(u: Double, v: Double) = FloorPoint(region.x + u * region.width, region.y + v * region.height)

    private fun pack(image: ByteArray, slot: Int) {
        var o = slot * 3
        var i = 0
        while (i < image.size) {
            input[o] = Levels[image[i].toInt() and 255]
            input[o + 1] = Levels[image[i + 1].toInt() and 255]
            input[o + 2] = Levels[image[i + 2].toInt() and 255]
            i += 3
            o += 27
        }
    }

    /** Cherche le volant dans les images de [lot]. */
    fun read(lot: Lot, network: Network) {
        val count = lot.times.size
        if (count == 0) return
        // Le dernier groupe se complète avec sa dernière image, jamais comptée.
        for (k in 0 until ShuttleReader.Batch) pack(lot.images[min(k, count - 1)], k + 1)
        val heat = network.run(input).first()
        if (heat.size != Pixels * ShuttleReader.Batch) throw AnalystFailure(Trouble.Unavailable)
        for (i in 0 until count) {
            val (p, sure) = ShuttleReader.peak(heat, i) ?: continue
            val place = at(p.x, p.y)
            dots += ShuttleDot(lot.times[i], place, sure)
            screen += ShuttleDot(lot.times[i], lot.fixes[i].inverse.move(place), sure)
        }
    }

    companion object {
        const val Pixels = ShuttleReader.Width * ShuttleReader.Height
        private val Levels = FloatArray(256) { it / 255f }
    }
}
