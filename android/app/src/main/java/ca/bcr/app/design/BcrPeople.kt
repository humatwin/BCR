package ca.bcr.app.design

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageShader
import androidx.compose.ui.graphics.Shader
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import ca.bcr.app.R
import ca.bcr.app.data.Division
import ca.bcr.app.people.Faces
import ca.bcr.app.rankings.Move
import coil3.compose.AsyncImage

/** Photos de profil et statuts Élite déjà lus, pour tous les noms à l’écran. */
internal val LocalFaces = compositionLocalOf { Faces() }

/** Photo de profil déposée par le titulaire, sinon silhouette. Décorative : le nom suit toujours. */
@Composable
internal fun BcrAvatar(size: Dp, player: String? = null, ring: Color = BcrColors.Hairline) {
    val photo = player?.let { LocalFaces.current.avatars[it] }
    Box(Modifier.background(BcrColors.Hero, CircleShape).padding(maxOf(2.dp, size / 26))) {
        Box(
            Modifier.size(size).clip(CircleShape).background(BcrColors.Pill)
                .border(maxOf(1.dp, size / 28), ring, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                painterResource(R.drawable.bcr_silhouette), null,
                Modifier.size(size * 0.54f).offset(y = size * 0.03f), Color.White.copy(alpha = 0.85f),
            )
            if (photo != null) AsyncImage(photo, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        }
    }
}

/** Prénom fin, nom de famille gras, en majuscules. Les lecteurs d’écran lisent le nom d’origine. */
@Composable
internal fun BcrPlayerName(name: String, player: String?, modifier: Modifier = Modifier) {
    val (given, family) = Format.name(name)
    val spoken = spoken(name, player)
    Column(modifier.clearAndSetSemantics { contentDescription = spoken }) {
        if (given.isNotEmpty()) {
            Text(
                given.uppercase(), maxLines = 2,
                style = MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.Light).elite(player),
            )
        }
        val style = MaterialTheme.typography.headlineSmall
        if (largeText() || ' ' !in family) {
            // Un nom ne se coupe pas au milieu d’un mot : il rétrécit d’abord. Un nom en plusieurs mots
            // peut passer sur deux lignes à la taille normale.
            BasicText(
                family.uppercase(), maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis,
                style = style.copy(color = Color.White).elite(player),
                autoSize = TextAutoSize.StepBased(9.sp, style.fontSize, 1.sp),
            )
        } else {
            Text(family.uppercase(), maxLines = 2, overflow = TextOverflow.Ellipsis, style = style.elite(player))
        }
    }
}

@Composable
internal fun spoken(name: String, player: String?): String =
    if (player != null && player in LocalFaces.current.elite) "$name, ${stringResource(R.string.player_elite)}" else name

@Composable
internal fun TextStyle.elite(player: String?): TextStyle =
    if (player != null && player in LocalFaces.current.elite) copy(brush = crystal) else this

/** Texture de cristal du nom des joueurs Élite, dessinée une seule fois avec une graine fixe. */
private val crystal by lazy {
    val scale = 3f
    val bitmap = Bitmap.createBitmap((60 * scale).toInt(), (24 * scale).toInt(), Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap).apply { scale(scale, scale); drawColor(android.graphics.Color.rgb(186, 204, 240)) }
    val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    var seed = 42u
    fun sample(): Float {
        seed = seed * 1664525u + 1013904223u
        return (seed shr 16).toFloat() / 65535f
    }
    fun facet(a: Offset, b: Offset, c: Offset) {
        val light = sample()
        paint.color = Color(0.54f + 0.44f * light, 0.63f + 0.36f * light, 0.84f + 0.16f * light).let {
            android.graphics.Color.rgb((it.red * 255).toInt(), (it.green * 255).toInt(), (it.blue * 255).toInt())
        }
        canvas.drawPath(Path().apply { moveTo(a.x, a.y); lineTo(b.x, b.y); lineTo(c.x, c.y); close() }, paint)
    }
    fun row(y: Float) = List(21) { i ->
        val x = i * 3f
        Offset(
            if (x == 0f || x == 60f) x else x + sample() * 2 - 1,
            if (y == 0f || y == 24f) y else y + sample() * 2 - 1,
        )
    }
    var top = row(0f)
    for (step in 1..8) {
        val bottom = row(step * 3f)
        for (i in 0 until 20) {
            facet(top[i], top[i + 1], bottom[i])
            facet(bottom[i], top[i + 1], bottom[i + 1])
        }
        top = bottom
    }
    ShaderBrush(ImageShader(bitmap.asImageBitmap(), TileMode.Repeated, TileMode.Repeated))
}

/** La même texture pour un dessin hors de Compose. */
internal fun crystalShader(): Shader = crystal.createShader(Size(60f, 24f))

private val divisions = listOf(
    Color(0xFFB07A55), Color(0xFFA9B0B8), Color(0xFFC8A659), Color(0xFF8FB3B0), Color(0xFF8EA6E0), Color(0xFFF2F2F2),
)

/** Couleur d’un palier, toujours accompagnée de son nom. */
internal fun divisionColor(tier: Int): Color = divisions.getOrElse(tier - 1) { BcrColors.Soft }

/** Écusson du palier. Le nom de la division est lu : la couleur n’est jamais le seul indice. */
@Composable
internal fun BcrDivisionMark(division: Division, size: Dp) {
    val name = stringResource(R.string.division_a11y, division.name.text(currentLocale().english))
    Box(Modifier.clearAndSetSemantics { contentDescription = name }) {
        // L’Élite garde un filet rouge BCR.
        if (division.tier >= 6) Icon(painterResource(R.drawable.bcr_shield), null, Modifier.size(size + 3.dp).align(Alignment.Center), BcrColors.Action)
        Icon(
            painterResource(R.drawable.bcr_shield), null, Modifier.size(size).align(Alignment.Center),
            divisionColor(division.tier),
        )
    }
}

/** Flèche et nombre de places, ou « Nouveau ». Rien si le rang n’a pas bougé. */
@Composable
internal fun BcrMove(move: Move) {
    when (move) {
        is Move.Up, is Move.Down -> {
            val up = move is Move.Up
            val places = if (move is Move.Up) move.places else (move as Move.Down).places
            val label = pluralStringResource(if (up) R.plurals.rankings_up else R.plurals.rankings_down, places, places)
            val color = if (up) BcrColors.Gain else BcrColors.Accent
            Row(
                Modifier.clearAndSetSemantics { contentDescription = label },
                horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(painterResource(if (up) R.drawable.bcr_up else R.drawable.bcr_down), null, Modifier.size(9.dp), color)
                Text("$places", color = color, style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Bold))
            }
        }
        Move.New -> Text(
            stringResource(R.string.rankings_move_new).uppercase(),
            Modifier.background(BcrColors.Maple, CircleShape).padding(horizontal = 4.dp, vertical = 1.dp),
            style = MaterialTheme.typography.bodySmall.copy(
                fontSize = MaterialTheme.typography.bodySmall.fontSize * 0.84f, fontWeight = FontWeight.ExtraBold,
            ),
            maxLines = 1, softWrap = false,
        )
        Move.None -> Unit
    }
}

/** Ouvre une fiche depuis n’importe quelle liste, dans l’onglet où l’on se trouve. */
internal val LocalOpenPlayer = staticCompositionLocalOf<(String) -> Unit> { {} }

/** Rend un nom ou une ligne touchable. Sans identifiant sûr, aucun lien n’est proposé. */
@Composable
internal fun Modifier.opens(player: String?): Modifier {
    val open = LocalOpenPlayer.current
    return if (player == null) this else clickable(role = Role.Button) { open(player) }
}
