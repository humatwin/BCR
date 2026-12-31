package ca.bcr.app.analyst

import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.UUID

/**
 * Trajectoire du volant gardée sur l’appareil avec chaque rapport, pour revoir le match avec le suivi
 * après avoir rouvert la vidéo d’origine. Seules les positions dans l’image sont gardées : aucune image
 * ni vidéo. Même format que sur iPhone, un fichier par rapport.
 */
internal class ShuttleTrack(private val folder: File) {
    private fun file(report: UUID) = File(folder, "$report.track")

    fun save(dots: List<ShuttleDot>, report: UUID) {
        if (dots.isEmpty()) return
        folder.mkdirs()
        val draft = File(folder, "$report.part")
        draft.writeBytes(encode(dots))
        if (!draft.renameTo(file(report))) draft.delete()
    }

    fun load(report: UUID): List<ShuttleDot> = runCatching { decode(file(report).readBytes()) }.getOrDefault(emptyList())

    fun remove(report: UUID) {
        file(report).delete()
    }

    fun erase() {
        folder.deleteRecursively()
    }

    companion object {
        /** Trois nombres de 32 bits par point : temps, x et y, en petit-boutiste. */
        private const val Stride = 12

        fun encode(dots: List<ShuttleDot>): ByteArray {
            val data = ByteBuffer.allocate(dots.size * Stride).order(ByteOrder.LITTLE_ENDIAN)
            for (dot in dots) data.putFloat(dot.time.toFloat()).putFloat(dot.image.x.toFloat()).putFloat(dot.image.y.toFloat())
            return data.array()
        }

        /** Ignore un fichier tronqué ou des valeurs invalides plutôt que d’afficher un tracé faux. */
        fun decode(data: ByteArray): List<ShuttleDot> {
            if (data.size % Stride != 0) return emptyList()
            val values = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)
            val dots = ArrayList<ShuttleDot>(data.size / Stride)
            var last = Double.NEGATIVE_INFINITY
            while (values.hasRemaining()) {
                val t = values.getFloat().toDouble()
                val x = values.getFloat().toDouble()
                val y = values.getFloat().toDouble()
                if (!t.isFinite() || t < last || x !in 0.0..1.0 || y !in 0.0..1.0) continue
                dots += ShuttleDot(t, FloorPoint(x, y), 1.0)
                last = t
            }
            return dots
        }
    }
}
