package ca.bcr.app.design

import android.graphics.Typeface
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextGeometricTransform
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// Couleurs de Brand.swift et Theme.swift, y compris la variante claire sur fond sombre.
object BcrColors {
    val Action = Color(0xFFD9232E)
    val Maple = Color(0xFF951B30)
    val Accent = Color(0xFFFF8F96)
    val Raised = Color(0xFF171719)
    val Chrome = Color(0xFF1C1C1E)
    val Pill = Color(0xFF2C2C2E)
    val Soft = Color.White.copy(alpha = 0.64f)
    val Hairline = Color.White.copy(alpha = 0.12f)
    val Gain = Color(0xFF73D194)

    val Hero = Brush.linearGradient(0f to Action, 0.45f to Maple, 1f to Color(0xFF380A14))
    val Red = Brush.linearGradient(listOf(Action, Maple))
    val Card = Brush.linearGradient(listOf(Color(0xFF212121), Color(0xFF0F0F0F)))
    val Ember = Brush.verticalGradient(
        0f to Color.Black, 0.35f to Color.Black,
        0.8f to Maple.copy(alpha = 0.55f), 1f to Maple.copy(alpha = 0.85f),
    )
}

object BcrSpace {
    val Xs = 4.dp
    val Sm = 8.dp
    val Md = 12.dp
    val Lg = 16.dp
    val Xl = 20.dp
    val Section = 24.dp
    val Target = 48.dp
    val MaxWidth = 720.dp
}

private val colors = darkColorScheme(
    primary = BcrColors.Action,
    onPrimary = Color.White,
    primaryContainer = BcrColors.Maple,
    onPrimaryContainer = Color.White,
    secondary = BcrColors.Accent,
    onSecondary = Color.Black,
    background = Color.Black,
    onBackground = Color.White,
    surface = BcrColors.Raised,
    surfaceContainer = BcrColors.Chrome,
    onSurface = Color.White,
    surfaceVariant = BcrColors.Pill,
    onSurfaceVariant = BcrColors.Soft,
    outline = BcrColors.Soft,
    outlineVariant = BcrColors.Hairline,
    error = BcrColors.Accent,
    onError = Color.Black,
)

// La police système garde la mise à l’échelle utilisateur. Condenser les titres seulement.
// Le Swift demande l’italique, mais la police condensée d’iOS n’en a pas. À l’écran, l’iPhone
// affiche des titres droits (voir docs/captures) et Android reprend ce rendu.
// Avant l’API 28, le poids seul peut ramener Black au simple gras.
private val titleFamily = Typeface.create("sans-serif-black", Typeface.NORMAL)
    .takeUnless { it == Typeface.defaultFromStyle(Typeface.NORMAL) }
    ?.let { FontFamily(it) } ?: FontFamily.SansSerif

private val display = TextStyle(
    fontFamily = titleFamily,
    fontWeight = FontWeight.Black,
    textGeometricTransform = TextGeometricTransform(scaleX = 0.90f),
    fontSize = 34.sp,
    lineHeight = 41.sp,
)

private val type = Typography(
    displayLarge = display,
    displayMedium = display.copy(fontSize = 22.sp, lineHeight = 28.sp),
    headlineSmall = TextStyle(fontSize = 20.sp, lineHeight = 25.sp, fontWeight = FontWeight.ExtraBold),
    titleMedium = TextStyle(fontSize = 17.sp, lineHeight = 20.sp, fontWeight = FontWeight.SemiBold),
    bodyLarge = TextStyle(fontSize = 17.sp, lineHeight = 22.sp),
    bodySmall = TextStyle(fontSize = 12.sp, lineHeight = 16.sp, fontWeight = FontWeight.Medium),
    labelLarge = TextStyle(fontSize = 15.sp, lineHeight = 20.sp, fontWeight = FontWeight.SemiBold),
    labelSmall = TextStyle(fontSize = 12.sp, lineHeight = 15.sp, fontWeight = FontWeight.Medium),
)

val BcrFigures = type.bodyLarge.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum")

private val shapes = Shapes(
    small = RoundedCornerShape(12.dp),
    medium = RoundedCornerShape(18.dp),
    large = RoundedCornerShape(26.dp),
)

@Composable
fun BcrTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = colors, typography = type, shapes = shapes) {
        CompositionLocalProvider(LocalContentColor provides Color.White, content = content)
    }
}
