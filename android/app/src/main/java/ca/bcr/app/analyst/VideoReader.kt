package ca.bcr.app.analyst

import android.content.Context
import android.graphics.ImageFormat
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo.CodecCapabilities
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Build
import java.io.IOException

/**
 * Lit les images d’une vidéo, sans le son. Un seul fil à la fois.
 *
 * Le décodeur logiciel d’Android est préféré jusqu’en 1080p : il rend les images deux fois plus vite
 * que le décodeur matériel sur le téléphone mesuré, voir `docs/ETUDE-ANALYSTE.md`.
 */
internal class VideoReader(context: Context, uri: Uri) : AutoCloseable {
    private val extractor = MediaExtractor()
    private val format: MediaFormat
    private var codec: MediaCodec? = null
    private var tones = Tones(bt709 = true, full = false)

    /** En secondes. */
    val duration: Double

    /**
     * Instant de la première image, en microsecondes. Avant Android 10, la lecture ignore le décalage que
     * beaucoup de fichiers MP4 notent à part : chaque image paraîtrait en retard sur le lecteur du rapport.
     */
    private val origin: Long

    /** Quarts de tour à droite pour voir la vidéo à l’endroit. */
    private val quarter: Int

    init {
        try {
            extractor.setDataSource(context, uri, null)
            val track = (0 until extractor.trackCount).firstOrNull { mime(extractor.getTrackFormat(it)).startsWith("video/") }
                ?: throw AnalystFailure(Trouble.Unreadable)
            extractor.selectTrack(track)
            format = extractor.getTrackFormat(track)
            duration = (if (format.containsKey(MediaFormat.KEY_DURATION)) format.getLong(MediaFormat.KEY_DURATION) else 0) / 1e6
            origin = if (Build.VERSION.SDK_INT < 29) first() else 0
            quarter = Math.floorMod(number(format, MediaFormat.KEY_ROTATION) / 90, 4)
            format.setInteger(MediaFormat.KEY_COLOR_FORMAT, CodecCapabilities.COLOR_FormatYUV420Flexible)
            // Calcul hors temps réel : sinon le téléphone peut se régler comme pour une simple lecture.
            format.setInteger(MediaFormat.KEY_PRIORITY, 1)
        } catch (failure: Exception) {
            extractor.release()
            throw if (failure is AnalystFailure) failure else unreadable(failure)
        }
    }

    /** Les images d’un fichier ne sont pas rangées dans l’ordre d’affichage : la première est parmi les suivantes. */
    private fun first(): Long {
        var least = Long.MAX_VALUE
        repeat(32) {
            if (extractor.sampleTime >= 0) least = minOf(least, extractor.sampleTime)
            extractor.advance()
        }
        // Au-delà, ce n’est plus un simple décalage d’images.
        return least.takeIf { it < 500_000 } ?: 0
    }

    /** Première image à partir de [time], ou la dernière de la vidéo. */
    fun at(time: Double): Frame? {
        var found: Frame? = null
        // Une demi-image de marge : l’instant demandé peut être celui, arrondi, d’une image déjà lue.
        for (back in listOf(0.0, 0.5, 2.0)) {
            val from = maxOf(0.0, time - back)
            run((from * 1e6).toLong(), { it >= from - 0.01 }) { image, t ->
                found = frame(image, t, null)
                false
            }
            if (found != null) break
        }
        return found
    }

    /** Toutes les images dont l’instant convient à [wanted], dans l’ordre. [use] rend l’image quand il a fini. */
    inline fun each(wanted: (Double) -> Boolean, pool: () -> Frame?, use: (Frame) -> Unit) =
        run(0, wanted) { image, t ->
            use(frame(image, t, pool()))
            true
        }

    /** [use] rend faux pour arrêter. */
    private inline fun run(from: Long, wanted: (Double) -> Boolean, use: (Image, Double) -> Boolean) {
        try {
            extractor.seekTo(from + origin, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            val codec = codec?.also { it.flush() } ?: open().also { codec = it }
            val info = MediaCodec.BufferInfo()
            var sent = false
            var quiet = 0
            while (true) {
                while (!sent) {
                    val slot = codec.dequeueInputBuffer(0)
                    if (slot < 0) break
                    val size = extractor.readSampleData(codec.getInputBuffer(slot)!!, 0)
                    if (size < 0) {
                        codec.queueInputBuffer(slot, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        sent = true
                    } else {
                        codec.queueInputBuffer(slot, 0, size, extractor.sampleTime - origin, 0)
                        extractor.advance()
                    }
                }
                val slot = codec.dequeueOutputBuffer(info, 5_000)
                if (slot == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) tones = tones(codec.outputFormat)
                if (slot < 0) {
                    // Un décodeur bloqué ne doit pas laisser l’analyse tourner sans fin.
                    if (++quiet > 2_000) throw IOException("décodeur muet")
                    continue
                }
                quiet = 0
                val time = info.presentationTimeUs / 1e6
                var going = true
                try {
                    if (info.size > 0 && wanted(time)) {
                        val image = codec.getOutputImage(slot) ?: throw IOException("image illisible")
                        going = image.use { use(it, time) }
                    }
                } finally {
                    codec.releaseOutputBuffer(slot, false)
                }
                if (!going || info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
            }
        } catch (failure: IOException) {
            throw unreadable(failure)
        } catch (failure: MediaCodec.CodecException) {
            throw unreadable(failure)
        }
    }

    private fun open(): MediaCodec {
        val mime = mime(format)
        val soft = if (number(format, MediaFormat.KEY_WIDTH).toLong() * number(format, MediaFormat.KEY_HEIGHT) <= Large) software(mime) else null
        // Un décodeur peut refuser cette vidéo précise : essayer le suivant.
        for (name in listOfNotNull(soft, "")) {
            var codec: MediaCodec? = null
            try {
                codec = if (name.isEmpty()) MediaCodec.createDecoderByType(mime) else MediaCodec.createByCodecName(name)
                codec.configure(format, null, null, 0)
                codec.start()
                return codec
            } catch (failure: Exception) {
                codec?.release()
                if (name.isEmpty()) throw unreadable(failure)
            }
        }
        throw AnalystFailure(Trouble.Unreadable)
    }

    private fun software(mime: String): String? = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.firstOrNull { info ->
        !info.isEncoder && info.supportedTypes.any { it.equals(mime, ignoreCase = true) } &&
            if (Build.VERSION.SDK_INT >= 29) info.isSoftwareOnly else info.name.startsWith("OMX.google.") || info.name.startsWith("c2.android.")
    }?.name

    private fun frame(image: Image, time: Double, spare: Frame?): Frame {
        val crop = image.cropRect
        val w = crop.width()
        val h = crop.height()
        val frame = spare?.takeIf { it.fits(w, h, quarter) } ?: Frame(w, h, quarter)
        val deep = if (image.format == ImageFormat.YCBCR_P010) 1 else 0
        copy(image.planes[0], crop.left, crop.top, w, h, deep, frame.luma)
        copy(image.planes[1], crop.left / 2, crop.top / 2, frame.chromaWidth, frame.chromaHeight, deep, frame.blue)
        copy(image.planes[2], crop.left / 2, crop.top / 2, frame.chromaWidth, frame.chromaHeight, deep, frame.red)
        frame.tones = tones
        frame.time = time
        return frame
    }

    /** [deep] : en 10 bits, l’octet de poids fort suit l’autre. */
    private fun copy(plane: Image.Plane, left: Int, top: Int, w: Int, h: Int, deep: Int, into: ByteArray) {
        val buffer = plane.buffer.duplicate()
        val step = plane.pixelStride
        val length = (w - 1) * step + 1
        val row = if (step == 1) null else ByteArray(length)
        for (y in 0 until h) {
            val at = (top + y) * plane.rowStride + left * step + deep
            buffer.position(minOf(at, buffer.limit() - 1))
            // La dernière ligne peut s’arrêter juste après son dernier point.
            val size = minOf(length, buffer.remaining())
            if (row == null) buffer.get(into, y * w, size)
            else {
                buffer.get(row, 0, size)
                var o = y * w
                for (x in 0 until w) into[o++] = row[x * step]
            }
        }
    }

    override fun close() {
        codec?.let {
            runCatching { it.stop() }
            it.release()
        }
        codec = null
        extractor.release()
    }

    private companion object {
        const val Large = 1920L * 1088

        fun mime(format: MediaFormat) = format.getString(MediaFormat.KEY_MIME).orEmpty()
        fun number(format: MediaFormat, key: String) = if (format.containsKey(key)) format.getInteger(key) else 0
        fun unreadable(cause: Exception) = AnalystFailure(Trouble.Unreadable).also { it.initCause(cause) }

        fun tones(format: MediaFormat): Tones {
            val standard = number(format, MediaFormat.KEY_COLOR_STANDARD)
            val tall = minOf(number(format, MediaFormat.KEY_HEIGHT), number(format, MediaFormat.KEY_WIDTH)) >= 720
            return Tones(
                // Sans indication, une vidéo HD suit la norme de la HD.
                bt709 = standard == MediaFormat.COLOR_STANDARD_BT709 || standard == MediaFormat.COLOR_STANDARD_BT2020 || standard == 0 && tall,
                full = number(format, MediaFormat.KEY_COLOR_RANGE) == MediaFormat.COLOR_RANGE_FULL,
            )
        }
    }
}
