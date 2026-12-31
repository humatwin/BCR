package ca.bcr.app.reels

import android.content.Context
import androidx.annotation.OptIn
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector

/** Décodeurs vidéo d’un lecteur, avec un secours quand celui de l’appareil échoue. */
@OptIn(UnstableApi::class)
internal class Decoders(context: Context) {
    /** Vrai après un échec du décodeur vidéo de l’appareil : celui du système, plus lent mais plus sûr, prend le relais. */
    @Volatile private var software = false

    val renderers: DefaultRenderersFactory = DefaultRenderersFactory(context).setEnableDecoderFallback(true)
        .setMediaCodecSelector { mime, secure, tunneling ->
            (if (software) MediaCodecSelector.PREFER_SOFTWARE else MediaCodecSelector.DEFAULT).getDecoderInfos(mime, secure, tunneling)
        }

    /** Vrai si la vidéo mérite un second essai avec l’autre décodeur : il suffit de relancer `prepare`. */
    fun recovers(error: PlaybackException): Boolean {
        val decoder = error.errorCode in PlaybackException.ERROR_CODE_DECODER_INIT_FAILED..PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED
        if (!decoder || software) return false
        software = true
        return true
    }
}
