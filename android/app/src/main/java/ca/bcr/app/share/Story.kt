package ca.bcr.app.share

import android.content.res.Resources
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import androidx.compose.ui.graphics.toArgb
import androidx.core.content.res.ResourcesCompat
import androidx.core.graphics.createBitmap
import androidx.core.graphics.withTranslation
import ca.bcr.app.R
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.Format
import ca.bcr.app.design.crystalShader
import ca.bcr.app.design.english
import ca.bcr.app.players.Pool
import ca.bcr.app.players.winRate
import kotlin.math.max

/**
 * Image d’une fiche au format story, 1080 × 1920. Dessinée hors de l’écran, à taille fixe : ni la
 * densité du téléphone ni la taille du texte ne la changent.
 */
internal class Story(private val card: ProfileCard, private val photo: Bitmap?, private val resources: Resources) {
    private val locale = resources.configuration.locales[0]
    private val black = Typeface.create("sans-serif-black", Typeface.NORMAL)
    private val slanted = Typeface.create("sans-serif-black", Typeface.ITALIC)
    private val bold = Typeface.create("sans-serif", Typeface.BOLD)
    private val medium = Typeface.create("sans-serif-medium", Typeface.NORMAL)
    private val light = Typeface.create("sans-serif-light", Typeface.NORMAL)

    /** Un bloc de l’image : sa hauteur, puis son dessin depuis le haut du bloc. */
    private class Block(val height: Float, val draw: Canvas.() -> Unit)

    fun draw(): Bitmap {
        val image = createBitmap(Width, Height)
        val canvas = Canvas(image)
        val colors = intArrayOf(BcrColors.Action.toArgb(), BcrColors.Maple.toArgb(), Color.rgb(0x38, 0x0A, 0x14))
        canvas.drawPaint(
            Paint().apply {
                isDither = true
                shader = LinearGradient(0f, 0f, Width.toFloat(), Height.toFloat(), colors, floatArrayOf(0f, 0.45f, 1f), Shader.TileMode.CLAMP)
            },
        )
        val top = listOf(brand(), identity())
        val middle = headline()
        val low = listOfNotNull(ratings(), season())
        val call = invitation()
        val used = top.height(56f) + (middle?.height ?: 0f) + low.height(32f) + call.height
        val space = max(24f, (Height - 2 * Edge - used) / if (middle == null) 2 else 3)
        var y = Edge
        fun put(block: Block, gap: Float) {
            canvas.withTranslation(Side, y) { block.draw(this) }
            y += block.height + gap
        }
        put(top[0], 56f)
        put(top[1], space)
        middle?.let { put(it, space) }
        low.forEachIndexed { index, block -> put(block, if (index == low.lastIndex) space else 32f) }
        put(call, 0f)
        return image
    }

    private fun List<Block>.height(gap: Float) = sumOf { it.height.toDouble() }.toFloat() + gap * (size - 1)

    private fun brand(): Block {
        val name = text("BCR", slanted, 60f, 220f)
        val line = text(resources.getString(R.string.share_tagline), medium, 30f, 600f, soft = true, align = Layout.Alignment.ALIGN_OPPOSITE)
        return Block(76f) {
            val logo = BitmapFactory.decodeResource(resources, R.drawable.bcr_mark, BitmapFactory.Options().apply { inScaled = false })
            val width = 76f * logo.width / logo.height
            drawBitmap(logo, null, RectF(0f, 0f, width, 76f), Paint(Paint.FILTER_BITMAP_FLAG))
            put(name, width + 20f, 76f)
            put(line, Inner - 600f, 76f)
        }
    }

    private fun identity(): Block {
        val (given, family) = Format.name(card.name)
        val width = Inner - Photo - 36f
        val lines = listOfNotNull(
            given.takeIf { it.isNotEmpty() }?.let { text(it.uppercase(locale), light, 54f, width, elite = card.elite) },
            text(family.uppercase(locale), black, 80f, width, lines = 2, elite = card.elite),
            card.place?.let { text(it, medium, 30f, width, lines = 2, least = 0.7f, soft = true) },
        )
        val words = lines.sumOf { it.height }.toFloat()
        val height = max(Photo, words)
        return Block(height) {
            withTranslation(0f, (height - Photo) / 2) { face() }
            withTranslation(Photo + 36f, (height - words) / 2) {
                for (line in lines) {
                    line.draw(this)
                    translate(0f, line.height.toFloat())
                }
            }
        }
    }

    private fun Canvas.face() {
        val half = Photo / 2
        val fill = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        if (photo != null) {
            val scale = max(Photo / photo.width, Photo / photo.height)
            fill.shader = BitmapShader(photo, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply {
                setLocalMatrix(
                    Matrix().apply {
                        setScale(scale, scale)
                        postTranslate((Photo - photo.width * scale) / 2, (Photo - photo.height * scale) / 2)
                    },
                )
            }
            drawCircle(half, half, half, fill)
        } else {
            fill.color = Color.argb(77, 0, 0, 0)
            drawCircle(half, half, half, fill)
            ResourcesCompat.getDrawable(resources, R.drawable.bcr_person, null)?.mutate()?.apply {
                setTint(Color.argb(217, 255, 255, 255))
                setBounds(48, 48, Photo.toInt() - 48, Photo.toInt() - 48)
                draw(this@face)
            }
        }
        val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 8f; color = Color.WHITE }
        drawCircle(half, half, half - 4f, ring)
    }

    /** Le rang tel que le serveur le rédige, jamais sans sa portée. Sans rang, la meilleure cote. */
    private fun headline(): Block? {
        val center = Layout.Alignment.ALIGN_CENTER
        val label = card.headline?.label?.text(locale.english)?.trim().orEmpty()
        val lines = if (label.isNotEmpty()) {
            val detail = card.headline?.detail?.text(locale.english)?.trim().orEmpty()
            listOfNotNull(
                text(label, slanted, 190f, Inner, lines = 2, least = 0.35f, align = center, shadow = true),
                detail.ifEmpty { null }?.let { text(it.uppercase(locale), black, 44f, Inner, lines = 2, least = 0.6f, align = center) },
            )
        } else {
            val (pool, rating) = card.best ?: return null
            listOf(
                text(resources.getString(R.string.share_best).uppercase(locale), black, 40f, Inner, align = center),
                text(Format.whole(rating.rating, locale), slanted, 300f, Inner, least = 0.4f, align = center, shadow = true),
                text(resources.getString(pool.title).uppercase(locale), black, 48f, Inner, align = center),
            )
        }
        return Block(lines.sumOf { it.height }.toFloat() + 12f * (lines.size - 1)) {
            for (line in lines) {
                line.draw(this)
                translate(0f, line.height + 12f)
            }
        }
    }

    private fun ratings(): Block {
        val width = (Inner - 40f) / 3
        val columns = Pool.entries.map { pool ->
            val rating = card.rating(pool)
            listOfNotNull(
                text(rating?.let { Format.whole(it.rating, locale) } ?: "—", bold, 64f, width - 48f, figures = true),
                text(resources.getString(pool.title).uppercase(locale), medium, 28f, width - 48f, least = 0.6f),
                rating?.takeIf { it.unsettled }?.let { text(resources.getString(R.string.rating_provisional), medium, 22f, width - 48f, soft = true) },
            )
        }
        val height = columns.maxOf { column -> column.sumOf { it.height } } + 60f
        val shade = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(71, 0, 0, 0) }
        return Block(height) {
            columns.forEachIndexed { index, lines ->
                withTranslation(index * (width + 20f), 0f) {
                    drawRoundRect(0f, 0f, width, height, 30f, 30f, shade)
                    translate(24f, 24f)
                    for (line in lines) {
                        line.draw(this)
                        translate(0f, line.height + 6f)
                    }
                }
            }
        }
    }

    private fun season(): Block? {
        val rate = card.season?.let { winRate(it.wins ?: return null, it.matches ?: return null) } ?: return null
        val number = resources.getString(R.string.share_rate, rate)
        val won = text(number, bold, 52f, 250f, figures = true)
        val words = text(resources.getString(R.string.share_won).uppercase(locale), black, 40f, 420f)
        val first = won.getLineWidth(0) + 16f
        val second = first + words.getLineWidth(0) + 16f
        val period = text(resources.getString(R.string.share_season).uppercase(locale), medium, 30f, Inner - second, least = 0.6f, soft = true)
        return Block(won.height.toFloat()) {
            val line = won.getLineBaseline(0)
            won.draw(this)
            withTranslation(first, (line - words.getLineBaseline(0)).toFloat()) { words.draw(this) }
            withTranslation(second, (line - period.getLineBaseline(0)).toFloat()) { period.draw(this) }
        }
    }

    /** Aucun nom de boutique : l’app n’est pas publiée. */
    private fun invitation(): Block {
        val width = Inner - 88f
        val title = text(resources.getString(R.string.share_join), black, 44f, width, color = Color.BLACK)
        val detail = text(resources.getString(R.string.share_join_detail), medium, 32f, width, lines = 2, least = 0.7f, color = Color.BLACK)
        val height = title.height + 4f + detail.height + 72f
        return Block(height) {
            drawRoundRect(0f, 0f, Inner, height, 40f, 40f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE })
            translate(44f, 36f)
            title.draw(this)
            translate(0f, title.height + 4f)
            detail.draw(this)
        }
    }

    /** Centré en hauteur dans une rangée. */
    private fun Canvas.put(text: StaticLayout, x: Float, height: Float) = withTranslation(x, (height - text.height) / 2) { text.draw(this) }

    /** Réduit la taille jusqu’à [least] pour tenir en [lines] lignes sans couper un mot. */
    private fun text(
        words: String, font: Typeface, size: Float, width: Float, lines: Int = 1, least: Float = 0.5f, soft: Boolean = false,
        color: Int = if (soft) Color.argb(191, 255, 255, 255) else Color.WHITE,
        align: Layout.Alignment = Layout.Alignment.ALIGN_NORMAL, elite: Boolean = false, shadow: Boolean = false, figures: Boolean = false,
    ): StaticLayout {
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = font
            this.color = color
            if (figures) fontFeatureSettings = "tnum"
            if (elite) shader = crystalShader()
            if (shadow) setShadowLayer(24f, 0f, 12f, Color.argb(89, 0, 0, 0))
        }
        var scale = 1f
        while (true) {
            paint.textSize = size * scale
            val last = scale <= least
            val layout = StaticLayout.Builder.obtain(words, 0, words.length, paint, width.toInt())
                .setAlignment(align).setIncludePad(false)
                .apply { if (last) setMaxLines(lines).setEllipsize(android.text.TextUtils.TruncateAt.END) }
                .build()
            val whole = words.split(' ').all { paint.measureText(it) <= width }
            if (last || (whole && layout.lineCount <= lines)) return layout
            scale = max(least, scale - 0.04f)
        }
    }

    companion object {
        const val Width = 1080
        const val Height = 1920
        private const val Side = 84f
        private const val Edge = 110f
        private const val Inner = Width - 2 * Side
        private const val Photo = 220f
    }
}
