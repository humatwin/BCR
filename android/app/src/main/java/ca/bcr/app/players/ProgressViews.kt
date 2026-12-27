package ca.bcr.app.players

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import ca.bcr.app.R
import ca.bcr.app.data.Division
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrFigures
import ca.bcr.app.design.BcrLine
import ca.bcr.app.design.BcrLoading
import ca.bcr.app.design.BcrMore
import ca.bcr.app.design.BcrSkeleton
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.BcrSubsection
import ca.bcr.app.design.Format
import ca.bcr.app.design.currentLocale
import ca.bcr.app.design.divisionColor
import ca.bcr.app.design.english
import ca.bcr.app.rankings.Board
import ca.bcr.app.welcome.text
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.log10
import kotlin.math.pow

internal fun LazyListScope.progress(state: PlayerState, own: Boolean, model: PlayerViewModel) {
    val pool = state.pool
    item("curve") { Curve(pool, state, model::readAll) }
    item("milestones") {
        BcrSubsection(stringResource(R.string.milestones_title), Modifier.padding(top = BcrSpace.Section, bottom = BcrSpace.Sm))
    }
    val milestones = state.milestones?.filter { it.pool == pool.code }
    when {
        milestones == null && !state.milestonesFailed -> item("milestones-loading") { BcrSkeleton(2) }
        milestones.isNullOrEmpty() -> item("milestones-none") {
            Text(
                stringResource(if (milestones == null) R.string.milestones_error else R.string.milestones_empty),
                color = BcrColors.Soft, style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Normal),
            )
        }
        else -> items(milestones) {
            MilestoneRow(it)
            BcrLine()
        }
    }
    state.profile?.let { profile -> item("about") { AboutSection(profile.declared, own) } }
}

@Composable
private fun Curve(pool: Pool, state: PlayerState, onRetry: () -> Unit) {
    val history = state.history
    val points = remember(history, pool) { history.curve(pool) }
    val failure = state.historyFailure
    // Les semaines provisoires partent de 1 500 : dès que deux semaines établies existent, elles
    // seules sont tracées, pour ne pas montrer une montée trompeuse.
    val established = remember(points) { points.filter { !it.provisional } }
    val solid = established.size >= 2
    val shown = if (solid) established else points
    Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
        BcrSubsection(stringResource(R.string.progress_curve, stringResource(pool.title)))
        when {
            // La courbe attend la fin de la lecture : elle ne se redessine pas page après page.
            !history.complete && state.reading -> BcrLoading()
            shown.size >= 2 -> {
                Chart(shown, state.profile?.rating(pool)?.division)
                BcrCaption(
                    stringResource(
                        when {
                            history.complete && solid -> R.string.progress_weekly_established
                            history.complete -> R.string.progress_weekly
                            solid -> R.string.progress_partial_established
                            else -> R.string.progress_partial
                        },
                    ),
                )
            }
            failure == null -> Text(
                stringResource(R.string.progress_empty), color = BcrColors.Soft,
                style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Normal),
            )
        }
        if (failure != null && !state.reading) {
            BcrCaption(failure.text())
            BcrMore(false, true, onRetry)
        }
    }
}

/** Repères ronds entre deux valeurs, quatre environ. */
internal fun ticks(low: Double, high: Double, wanted: Int = 4): List<Double> {
    val raw = (high - low) / wanted
    if (raw <= 0) return emptyList()
    val size = 10.0.pow(floor(log10(raw)))
    val step = size * listOf(1.0, 2.0, 2.5, 5.0, 10.0).minBy { abs(it * size - raw) }
    return generateSequence(ceil(low / step) * step) { it + step }.takeWhile { it <= high }.toList()
}

/**
 * Cote semaine par semaine. Seuil du palier actuel en trait plein, celui du suivant en pointillé,
 * record marqué d’un point. Les libellés sont dessous, jamais posés sur la courbe.
 */
@Composable
private fun Chart(points: List<WeekRating>, division: Division?) {
    val locale = currentLocale()
    val best = points.maxBy { it.rating }
    val spoken = stringResource(
        R.string.progress_a11y, Format.whole(points.first().rating, locale), Format.whole(points.last().rating, locale),
    )
    val measurer = rememberTextMeasurer()
    val label = MaterialTheme.typography.labelSmall.copy(color = BcrColors.Soft, fontFeatureSettings = "tnum")
    Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
        Canvas(Modifier.fillMaxWidth().height(200.dp).semantics { contentDescription = spoken }) {
            val days = points.map { LocalDate.parse(it.week.take(10)).toEpochDay().toDouble() }
            val levels = points.map { it.rating } + listOfNotNull(division?.floor?.toDouble(), division?.next?.floor?.toDouble())
            val low = levels.min() - 25
            val high = levels.max() + 25
            val marks = ticks(low, high).map { it to measurer.measure(Format.whole(it, locale), label) }
            val right = size.width - (marks.maxOfOrNull { it.second.size.width } ?: 0) - 8.dp.toPx()
            val month = DateTimeFormatter.ofPattern("MMM yy", locale)
            val span = (days.last() - days.first()).coerceAtLeast(1.0)
            val months = listOf(0.15, 0.5, 0.85).map { part ->
                val day = days.first() + span * part
                day to measurer.measure(LocalDate.ofEpochDay(day.toLong()).format(month), label)
            }
            val bottom = size.height - months.maxOf { it.second.size.height } - 6.dp.toPx()
            val start = 4.dp.toPx()
            val end = right - 12.dp.toPx()
            fun x(day: Double) = (start + (day - days.first()) / span * (end - start)).toFloat()
            fun y(rating: Double) = (bottom - (rating - low) / (high - low) * bottom).toFloat()
            val hair = 1.dp.toPx()
            marks.forEach { (value, text) ->
                drawLine(BcrColors.Hairline, Offset(0f, y(value)), Offset(right, y(value)), hair)
                drawText(text, topLeft = Offset(size.width - text.size.width, y(value) - text.size.height / 2f))
            }
            months.forEach { (day, text) ->
                drawLine(BcrColors.Hairline, Offset(x(day), 0f), Offset(x(day), bottom), hair)
                val left = (x(day) - text.size.width / 2f).coerceIn(0f, size.width - text.size.width)
                drawText(text, topLeft = Offset(left, bottom + 6.dp.toPx()))
            }
            division?.floor?.let { value ->
                drawLine(divisionColor(division.tier).copy(alpha = 0.6f), Offset(0f, y(value.toDouble())), Offset(right, y(value.toDouble())), hair)
            }
            division?.next?.let { next ->
                drawLine(
                    divisionColor(next.tier).copy(alpha = 0.8f), Offset(0f, y(next.floor.toDouble())),
                    Offset(right, y(next.floor.toDouble())), hair,
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 4.dp.toPx())),
                )
            }
            val line = smooth(points.mapIndexed { index, point -> Offset(x(days[index]), y(point.rating)) })
            drawPath(line, Color.White, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round))
            val top = points.indexOf(best)
            drawCircle(Color.White, 3.5.dp.toPx(), Offset(x(days[top]), y(best.rating)))
        }
        Legend(division, best.rating)
    }
}

/** Courbe monotone : elle passe par chaque semaine sans dépasser une valeur réelle. */
private fun smooth(points: List<Offset>): Path = Path().apply {
    moveTo(points.first().x, points.first().y)
    val slopes = points.zipWithNext { a, b -> if (b.x == a.x) 0f else (b.y - a.y) / (b.x - a.x) }
    val tangents = points.indices.map { index ->
        val before = slopes.getOrNull(index - 1)
        val after = slopes.getOrNull(index)
        when {
            before == null -> after ?: 0f
            after == null -> before
            before * after <= 0 -> 0f
            else -> 2 * before * after / (before + after)
        }
    }
    points.zipWithNext().forEachIndexed { index, (a, b) ->
        val third = (b.x - a.x) / 3
        cubicTo(a.x + third, a.y + tangents[index] * third, b.x - third, b.y - tangents[index + 1] * third, b.x, b.y)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Legend(division: Division?, best: Double) {
    val locale = currentLocale()
    FlowRow(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
        division?.floor?.let {
            Mark(divisionColor(division.tier), false, "${division.name.text(locale.english)} ${Format.whole(it.toDouble(), locale)}")
        }
        division?.next?.let {
            Mark(divisionColor(it.tier), true, "${it.name.text(locale.english)} ${Format.whole(it.floor.toDouble(), locale)}")
        }
        Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Xs), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(6.dp).background(Color.White, CircleShape))
            BcrCaption(stringResource(R.string.progress_best, Format.whole(best, locale)))
        }
    }
}

@Composable
private fun Mark(color: Color, dashed: Boolean, text: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(BcrSpace.Xs), verticalAlignment = Alignment.CenterVertically) {
        Canvas(Modifier.size(14.dp, 2.dp)) {
            val effect = if (dashed) PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 2.dp.toPx())) else null
            drawLine(color, Offset(0f, center.y), Offset(size.width, center.y), 1.5.dp.toPx(), pathEffect = effect)
        }
        BcrCaption(text)
    }
}

@Composable
private fun MilestoneRow(milestone: Milestone) {
    val locale = currentLocale()
    Row(
        Modifier.fillMaxWidth().padding(vertical = BcrSpace.Md).semantics(mergeDescendants = true) {},
        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(36.dp).background(BcrColors.Pill, CircleShape), contentAlignment = Alignment.Center) {
            val icon = when (milestone.kind) {
                "division_first", "division_up" -> R.drawable.bcr_shield
                "personal_best" -> R.drawable.bcr_trend
                "number_1" -> R.drawable.bcr_cup
                else -> R.drawable.bcr_list
            }
            Icon(painterResource(icon), null, Modifier.size(18.dp), milestone.division?.let { divisionColor(it.tier) } ?: Color.White)
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(milestone.title.text(locale.english), style = MaterialTheme.typography.labelLarge)
            // Un rang dit toujours dans quelle liste.
            val board = Board.entries.firstOrNull { it.name == milestone.board }?.let { stringResource(it.title) }
            val week = stringResource(R.string.milestones_week, Format.day(milestone.week, locale))
            BcrCaption(listOfNotNull(board, week).joinToString(" · "))
        }
        val rating = milestone.rating
        val rank = milestone.rank
        if (rating != null) {
            Text(Format.whole(rating, locale), style = BcrFigures)
        } else if (rank != null) {
            val spoken = stringResource(R.string.milestones_rank, rank)
            Text("$rank", Modifier.clearAndSetSemantics { contentDescription = spoken }, style = BcrFigures)
        }
    }
}

/** Réponses du titulaire. Sans réponse, rien pour les autres ; lui voit où se présenter. */
@Composable
private fun AboutSection(declared: Declared, own: Boolean) {
    val year = montrealToday().year
    val rows = buildList {
        val age = declared.birthYear?.let { year - it }?.takeIf { it > 0 }
        if (age != null) add(Triple(R.drawable.bcr_cake, R.string.about_age, stringResource(R.string.about_age_value, age)))
        declared.city?.let { add(Triple(R.drawable.bcr_pin, R.string.about_city, it)) }
        declared.since?.let { add(Triple(R.drawable.bcr_calendar, R.string.about_since, "$it")) }
        declared.idol?.let { add(Triple(R.drawable.bcr_star, R.string.about_idol, it)) }
        declared.style?.let { add(Triple(R.drawable.bcr_athlete, R.string.about_style, it)) }
    }
    if (rows.isEmpty() && !own) return
    Column(Modifier.padding(top = BcrSpace.Section), verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
        BcrSubsection(stringResource(R.string.about_section))
        if (rows.isEmpty()) {
            Text(
                stringResource(R.string.about_empty_own), color = BcrColors.Soft,
                style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Normal),
            )
        } else {
            Column(Modifier.background(BcrColors.Raised, RoundedCornerShape(22.dp)).padding(horizontal = BcrSpace.Lg)) {
                rows.forEachIndexed { index, (icon, title, value) ->
                    if (index > 0) BcrLine()
                    Row(
                        Modifier.fillMaxWidth().padding(vertical = BcrSpace.Md).semantics(mergeDescendants = true) {},
                        horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md), verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(painterResource(icon), null, Modifier.size(20.dp), BcrColors.Action)
                        Text(
                            stringResource(title), Modifier.weight(1f), color = BcrColors.Soft,
                            style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Normal),
                        )
                        Text(value, Modifier.weight(1f), style = MaterialTheme.typography.labelLarge, textAlign = TextAlign.End)
                    }
                }
            }
        }
    }
}
