package ca.bcr.app.reels

import android.content.Context
import android.net.ConnectivityManager
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.CacheWriter
import androidx.media3.datasource.cache.ContentMetadata
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import ca.bcr.app.data.Failure
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.io.InterruptedIOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext

/**
 * Lecture des moments forts. Chaque vidéo est gardée sur l’appareil pendant qu’elle joue : la boucle
 * et les ouvertures suivantes ne la retéléchargent pas. Un moment fort ne change jamais, une nouvelle
 * vidéo reçoit un nouvel identifiant.
 */
@OptIn(UnstableApi::class)
internal class ClipStore(
    private val context: Context,
    val link: ClipLink,
    folder: File,
    private val http: DataSource.Factory = DefaultHttpDataSource.Factory().setConnectTimeoutMs(15_000).setReadTimeoutMs(15_000),
    private val now: () -> Long = System::currentTimeMillis,
    /** Vrai en mode économie de données : aucune vidéo n’est préparée d’avance. */
    private val saving: () -> Boolean = { savesData(context) },
) {
    private val cache by lazy {
        SimpleCache(folder, LeastRecentlyUsedCacheEvictor(Most), StandaloneDatabaseProvider(context)).also { cache ->
            for (id in cache.keys.toList()) {
                if (cache.getCachedSpans(id).all { now() - it.lastTouchTimestamp > Unread }) cache.removeResource(id)
            }
        }
    }

    private val source by lazy {
        CacheDataSource.Factory().setCache(cache).setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
            .setUpstreamDataSourceFactory(ResolvingDataSource.Factory(http, Signature()))
    }

    /** Signe au moment de lire, donc jamais pour une vidéo déjà gardée ni avec un lien expiré. */
    private inner class Signature : ResolvingDataSource.Resolver {
        override fun resolveDataSpec(spec: DataSpec): DataSpec {
            val id = spec.uri.lastPathSegment.orEmpty()
            val url = try {
                runBlocking { link.sign(id, ClipPart.Video) }
            } catch (_: InterruptedException) {
                throw InterruptedIOException()
            } catch (failure: Failure) {
                // Un moment fort retiré ne se retente pas. Une coupure, si.
                if (failure is Failure.Http && failure.status in 400..404) throw FileNotFoundException()
                throw IOException(failure)
            }
            return spec.withUri(Uri.parse(url))
        }

        /** Le lien signé n’est jamais écrit sur le disque. */
        override fun resolveReportedUri(uri: Uri): Uri = uri.buildUpon().clearQuery().build()
    }

    /** Vrai après un échec du décodeur vidéo de l’appareil : celui du système, plus lent mais plus sûr, prend le relais. */
    @Volatile private var software = false

    private val renderers = DefaultRenderersFactory(context).setEnableDecoderFallback(true)
        .setMediaCodecSelector { mime, secure, tunneling ->
            (if (software) MediaCodecSelector.PREFER_SOFTWARE else MediaCodecSelector.DEFAULT).getDecoderInfos(mime, secure, tunneling)
        }

    /** Vrai si la vidéo mérite un second essai avec l’autre décodeur. */
    fun recovers(error: PlaybackException): Boolean {
        val decoder = error.errorCode in PlaybackException.ERROR_CODE_DECODER_INIT_FAILED..PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED
        if (!decoder || software) return false
        software = true
        return true
    }

    /** Un seul lecteur par écran, donc un seul son. Il cède la place à un appel ou à une autre app. */
    fun player(): ExoPlayer = ExoPlayer.Builder(context, renderers)
        .setMediaSourceFactory(DefaultMediaSourceFactory(source))
        .setAudioAttributes(
            AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), true,
        )
        .setHandleAudioBecomingNoisy(true)
        .build().apply { repeatMode = Player.REPEAT_MODE_ONE }

    fun item(id: String): MediaItem = MediaItem.Builder().setMediaId(id).setUri(uri(id)).setCustomCacheKey(id).build()

    private fun uri(id: String): Uri = Uri.Builder().scheme("bcr").authority("clip").appendPath(id).build()

    /** Garde d’avance les vidéos suivantes, l’une après l’autre. Rien en mode économie de données. */
    suspend fun prepare(ids: List<String>) = withContext(Dispatchers.IO) {
        for (id in ids) {
            if (saving() || kept(id)) continue
            val writer = CacheWriter(
                source.createDataSourceForDownloading(), DataSpec.Builder().setUri(uri(id)).setKey(id).build(), null, null,
            )
            coroutineScope {
                val work = async {
                    try {
                        writer.cache()
                    } catch (_: IOException) {
                        // Une vidéo préparée d’avance peut manquer : elle se lira en direct.
                    }
                }
                try {
                    work.await()
                } catch (stop: CancellationException) {
                    writer.cancel()
                    throw stop
                }
            }
        }
    }

    fun kept(id: String): Boolean {
        val length = ContentMetadata.getContentLength(cache.getContentMetadata(id))
        return length > 0 && cache.isCached(id, 0, length)
    }

    /** À la suppression du compte, ses propres moments forts ne restent pas sur l’appareil. */
    fun clear() = cache.keys.toList().forEach(cache::removeResource)

    private companion object {
        const val Most = 200L * 1024 * 1024
        /** Une vidéo non lue depuis 30 jours quitte l’appareil, y compris si elle a été retirée. */
        const val Unread = 30L * 24 * 3600 * 1000
    }
}

private fun savesData(context: Context): Boolean {
    val network = context.getSystemService(ConnectivityManager::class.java) ?: return true
    return network.isActiveNetworkMetered &&
        network.restrictBackgroundStatus == ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED
}
