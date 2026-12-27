package ca.bcr.app.players

import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.media.ExifInterface
import android.net.Uri
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.R
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.people.PeopleStore
import ca.bcr.app.welcome.Message
import ca.bcr.app.welcome.message
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive

/**
 * Cadrage carré. Le décalage est une fraction du côté du cadre : l’aperçu et l’image envoyée
 * utilisent donc le même rectangle.
 */
internal data class Crop(val zoom: Float = 1f, val x: Float = 0f, val y: Float = 0f) {
    /** Position de l’image dans un cadre de [side]. Le cadre reste toujours couvert. */
    fun area(width: Int, height: Int, side: Float): Area {
        val scale = side * zoom / minOf(width, height)
        val w = width * scale
        val h = height * scale
        val left = ((side - w) / 2 + x * side).coerceIn(side - w, 0f)
        val top = ((side - h) / 2 + y * side).coerceIn(side - h, 0f)
        return Area(left, top, w, h)
    }

    class Area(val left: Float, val top: Float, val width: Float, val height: Float)

    fun adjusted(width: Int, height: Int, zoom: Float, dx: Float = 0f, dy: Float = 0f): Crop {
        val next = zoom.coerceIn(1f, MaxZoom)
        val area = Crop(next, x * next / this.zoom + dx, y * next / this.zoom + dy).area(width, height, 1f)
        return Crop(next, area.left + (area.width - 1) / 2, area.top + (area.height - 1) / 2)
    }

    companion object {
        const val MaxZoom = 5f
    }
}

/** Décodage et compression. L’image envoyée est redessinée : ni lieu ni appareil n’y restent. */
internal object AvatarImage {
    const val Side = 512
    private const val MaxBytes = 1_000_000

    /** Réduite dès la lecture, puis redressée selon son orientation. `null` si elle est illisible. */
    fun read(open: () -> InputStream?): Bitmap? = try {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        open()?.use { BitmapFactory.decodeStream(it, null, size) }
        val short = minOf(size.outWidth, size.outHeight)
        if (short <= 0) null else {
            var sample = 1
            // Assez de détail pour un agrandissement de cinq fois, sans charger une photo entière.
            while (short / (sample * 2) >= Side * 2) sample *= 2
            val image = open()?.use {
                BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
            }
            val turn = open()?.use { ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1) } ?: 1
            image?.let { upright(it, turn) }
        }
    } catch (_: IOException) {
        null
    } catch (_: SecurityException) {
        null
    } catch (_: OutOfMemoryError) {
        null
    }

    private fun upright(image: Bitmap, orientation: Int): Bitmap {
        val turn = Matrix().apply {
            when (orientation) {
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> setScale(-1f, 1f)
                ExifInterface.ORIENTATION_ROTATE_180 -> setRotate(180f)
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> setScale(1f, -1f)
                ExifInterface.ORIENTATION_TRANSPOSE -> { setRotate(90f); postScale(-1f, 1f) }
                ExifInterface.ORIENTATION_ROTATE_90 -> setRotate(90f)
                ExifInterface.ORIENTATION_TRANSVERSE -> { setRotate(-90f); postScale(-1f, 1f) }
                ExifInterface.ORIENTATION_ROTATE_270 -> setRotate(-90f)
                else -> return image
            }
        }
        return Bitmap.createBitmap(image, 0, 0, image.width, image.height, turn, true)
    }

    /** Carré de 512 px en JPEG, sous la limite du serveur. */
    fun jpeg(image: Bitmap, crop: Crop): ByteArray? {
        val square = Bitmap.createBitmap(Side, Side, Bitmap.Config.ARGB_8888)
        Canvas(square).apply {
            drawColor(android.graphics.Color.BLACK)
            val area = crop.area(image.width, image.height, Side.toFloat())
            drawBitmap(
                image, null, RectF(area.left, area.top, area.left + area.width, area.top + area.height),
                Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG),
            )
        }
        for (quality in listOf(85, 75, 60, 45)) {
            val bytes = ByteArrayOutputStream().also { square.compress(Bitmap.CompressFormat.JPEG, quality, it) }.toByteArray()
            if (bytes.size <= MaxBytes) return bytes
        }
        return null
    }
}

internal data class AvatarState(val photo: Bitmap? = null, val working: Boolean = false, val error: Message? = null)

/** Photo de profil du titulaire : choisie, cadrée, déposée, puis publiée sur la fiche. */
internal class AvatarViewModel(
    private val client: BcrClient,
    private val people: PeopleStore,
    private val player: String,
    private val work: CoroutineDispatcher = Dispatchers.Default,
) : ViewModel() {
    @Serializable
    private class Published(@SerialName("avatar_url") val url: String? = null)

    private val current = MutableStateFlow(AvatarState())
    val state = current.asStateFlow()
    private val file = "bcr-avatars/$player/avatar.jpg"
    private val id = mapOf("p_player" to JsonPrimitive(player))

    fun choose(resolver: ContentResolver, photo: Uri) = run {
        val image = withContext(Dispatchers.IO) { AvatarImage.read { resolver.openInputStream(photo) } }
        current.update { it.copy(photo = image, error = if (image == null) Message.Local(R.string.avatar_unreadable) else null) }
    }

    fun cancel() = current.update { it.copy(photo = null) }
    fun dismissError() = current.update { it.copy(error = null) }

    fun publish(crop: Crop) {
        val image = current.value.photo ?: return
        cancel()
        run {
            val jpeg = withContext(work) { AvatarImage.jpeg(image, crop) }
            if (jpeg == null) {
                current.update { it.copy(error = Message.Local(R.string.avatar_toolarge)) }
            } else {
                send(jpeg)
            }
        }
    }

    suspend fun send(jpeg: ByteArray) {
        client.file(file, jpeg)
        val published = client.call("bcr_set_avatar_v1", Published.serializer(), id, account = true)
        people.setAvatar(player, published.url)
    }

    fun remove() = run {
        client.call(
            "bcr_set_avatar_v1", Published.serializer(), id + ("p_remove" to JsonPrimitive(true)), account = true,
        )
        people.setAvatar(player, null)
        // La fiche ne montre déjà plus la photo : un fichier resté en place n’est affiché nulle part.
        try { client.file(file, null) } catch (_: Failure) {}
    }

    private fun run(block: suspend () -> Unit) {
        if (current.value.working) return
        current.update { it.copy(working = true, error = null) }
        viewModelScope.launch {
            try {
                block()
            } catch (failure: Failure) {
                current.update { it.copy(error = failure.message()) }
            } finally {
                current.update { it.copy(working = false) }
            }
        }
    }
}
