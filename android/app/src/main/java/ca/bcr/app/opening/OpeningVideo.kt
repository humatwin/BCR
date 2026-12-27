package ca.bcr.app.opening

import android.graphics.Matrix
import android.graphics.SurfaceTexture
import android.media.MediaPlayer
import android.view.Surface
import android.view.TextureView
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.viewinterop.AndroidView
import ca.bcr.app.R
import java.io.IOException

internal const val VideoFile = "bcr_splash.mp4"

@Composable
internal fun OpeningVideo(
    phase: Opening,
    finish: () -> Unit,
    dismiss: () -> Unit,
    asset: String = VideoFile,
) {
    val owner = LocalLifecycleOwner.current
    BackHandler(onBack = finish)
    val opacity by animateFloatAsState(
        targetValue = if (phase == Opening.Fading) 0f else 1f,
        animationSpec = tween(FadeMillis),
        label = "BCR",
    )
    val skip = stringResource(R.string.skip_opening)
    Box(
        Modifier.fillMaxSize().graphicsLayer { alpha = opacity }.background(Color.Black)
            .testTag("opening").semantics { contentDescription = skip }
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                role = Role.Button,
                onClick = finish,
            ),
    ) {
        AndroidView(
            factory = { context ->
                TextureView(context).also { view ->
                    view.surfaceTextureListener = VideoSource(view, owner, finish, dismiss, asset)
                }
            },
            modifier = Modifier.fillMaxSize(),
            onRelease = { view ->
                (view.surfaceTextureListener as? VideoSource)?.dispose()
                view.surfaceTextureListener = null
            },
            update = {},
        )
    }
}

/** Une seule surface et une seule lecture locale, sans prise de focus audio. */
private class VideoSource(
    private val view: TextureView,
    private val owner: LifecycleOwner,
    private val finish: () -> Unit,
    private val dismiss: () -> Unit,
    private val asset: String,
) : TextureView.SurfaceTextureListener, DefaultLifecycleObserver {
    private var player: MediaPlayer? = null

    private var disposed = false

    init {
        owner.lifecycle.addObserver(this)
    }

    override fun onStop(owner: LifecycleOwner) {
        dispose()
        dismiss()
    }

    override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) {
        if (disposed) return
        try {
            val media = MediaPlayer()
            player = media
            media.setVolume(0f, 0f)
            val surface = Surface(texture)
            try {
                media.setSurface(surface)
            } finally {
                surface.release()
            }
            view.context.assets.openFd(asset).use { media.setDataSource(it) }
            media.setOnErrorListener { _, _, _ -> dismiss(); true }
            media.setOnCompletionListener { finish() }
            media.setOnPreparedListener {
                if (it === player) {
                    crop(view.width, view.height)
                    try {
                        it.start()
                    } catch (_: IllegalStateException) {
                        dismiss()
                    }
                }
            }
            media.prepareAsync()
        } catch (_: IOException) {
            dismiss()
        } catch (_: RuntimeException) {
            // Un décodeur absent ou une surface déjà perdue ne doivent pas bloquer l’entrée.
            dismiss()
        }
    }

    private fun crop(width: Int, height: Int) {
        if (width <= 0 || height <= 0) return
        val ratio = (1080f / 1920f) / (width.toFloat() / height)
        view.setTransform(Matrix().apply {
            setScale(maxOf(1f, ratio), maxOf(1f, 1f / ratio), width / 2f, height / 2f)
        })
    }

    override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, width: Int, height: Int) =
        crop(width, height)

    override fun onSurfaceTextureUpdated(texture: SurfaceTexture) = Unit

    override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
        dispose()
        dismiss()
        return true
    }

    fun dispose() {
        if (disposed) return
        disposed = true
        owner.lifecycle.removeObserver(this)
        val media = player
        player = null
        media?.release()
    }
}
