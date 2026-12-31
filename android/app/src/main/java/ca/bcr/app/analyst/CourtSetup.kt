package ca.bcr.app.analyst

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import ca.bcr.app.R
import ca.bcr.app.design.BcrButton
import ca.bcr.app.design.BcrButtonKind
import ca.bcr.app.design.BcrCaption
import ca.bcr.app.design.BcrColors
import ca.bcr.app.design.BcrOverlay
import ca.bcr.app.design.BcrSegmented
import ca.bcr.app.design.BcrSpace
import ca.bcr.app.design.BcrSubsection
import kotlin.math.roundToInt

/** Terrain, discipline et côté, avant le calcul. */
@Composable
internal fun CourtSetup(step: Step.Court, unlimited: Boolean, model: AnalystViewModel) {
    var time by remember { mutableDoubleStateOf(step.still.time) }
    var large by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Md)) {
        AnalystHeading(stringResource(R.string.analyst_corners))
        BcrCaption(stringResource(R.string.analyst_corners_info))
        CourtImage(step, model, Modifier.fillMaxWidth())
        TextButton({ large = true }, Modifier.heightIn(min = BcrSpace.Target)) {
            Text(stringResource(R.string.coach_enlarge), color = BcrColors.Accent, style = MaterialTheme.typography.labelLarge)
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(BcrSpace.Sm)) {
            BcrCaption(clock(time))
            AnalystSlider(
                time, step.duration - 0.1, stringResource(R.string.analyst_seek), Modifier.weight(1f),
                onDone = { model.look(time) },
            ) { time = it }
            BcrCaption(clock(step.duration))
        }
        BcrSegmented(
            listOf(false to stringResource(R.string.analyst_singles), true to stringResource(R.string.analyst_doubles)),
            step.setup.doubles, onSelect = model::doubles,
        )
        BcrSubsection(stringResource(R.string.analyst_side))
        BcrSegmented(
            listOf(true to stringResource(R.string.analyst_near), false to stringResource(R.string.analyst_far)),
            step.setup.near, onSelect = model::near,
        )
        AnalystFold(stringResource(R.string.analyst_changes)) {
            BcrCaption(stringResource(R.string.analyst_changes_info))
            BcrButton(
                stringResource(R.string.analyst_add_change, clock(time)), { model.addChange(time) },
                kind = BcrButtonKind.Secondary, enabled = model.canChange(time),
            )
            for (change in step.setup.changes) {
                val remove = stringResource(R.string.analyst_remove_change, clock(change))
                BcrButton(remove, { model.removeChange(change) }, kind = BcrButtonKind.Secondary, icon = R.drawable.bcr_close)
            }
        }
        if (!step.valid) {
            Text(stringResource(R.string.analyst_invalid), color = BcrColors.Accent, style = MaterialTheme.typography.bodyLarge)
        } else {
            if (step.low) Column(verticalArrangement = Arrangement.spacedBy(BcrSpace.Xs)) {
                AnalystHeading(stringResource(R.string.analyst_low_title), R.drawable.bcr_alert, BcrColors.Accent)
                BcrCaption(stringResource(R.string.analyst_low_detail))
            }
            Row(
                Modifier.fillMaxWidth().toggleable(step.confirmed, role = Role.Switch, onValueChange = model::confirm).heightIn(min = BcrSpace.Target),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(BcrSpace.Md),
            ) {
                Text(stringResource(R.string.analyst_confirm), Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
                Switch(step.confirmed, null, colors = SwitchDefaults.colors(checkedTrackColor = BcrColors.Action, checkedThumbColor = Color.White))
            }
        }
        if (!unlimited) BcrCaption(stringResource(R.string.analyst_charge))
        BcrButton(
            stringResource(R.string.analyst_start), model::analyze, kind = BcrButtonKind.Important,
            enabled = step.valid && step.confirmed,
        )
        BcrButton(stringResource(R.string.analyst_cancel), model::cancel, kind = BcrButtonKind.Secondary)
    }
    if (large) LargeCourt(step, model) { large = false }
}

@Composable
private fun LargeCourt(step: Step.Court, model: AnalystViewModel, onClose: () -> Unit) = BcrOverlay(onClose) {
    var zoom by remember { mutableStateOf(true) }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(BcrSpace.Sm), horizontalArrangement = Arrangement.SpaceBetween) {
            TextButton({ zoom = !zoom }, Modifier.heightIn(min = BcrSpace.Target)) {
                Text(if (zoom) "1×" else "2×", color = BcrColors.Accent, style = MaterialTheme.typography.titleMedium)
            }
            TextButton(onClose, Modifier.heightIn(min = BcrSpace.Target)) {
                Text(stringResource(R.string.coach_done), color = BcrColors.Accent, style = MaterialTheme.typography.titleMedium)
            }
        }
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
            val fit: Dp = minOf(maxWidth - 48.dp, (maxHeight - 48.dp) * step.aspect.toFloat())
            Box(Modifier.horizontalScroll(rememberScrollState()).verticalScroll(rememberScrollState())) {
                CourtImage(step, model, Modifier.padding(24.dp).width(fit * if (zoom) 2f else 1f))
            }
        }
        BcrCaption(stringResource(R.string.coach_zoom_help), Modifier.padding(BcrSpace.Lg))
    }
}

/** Image de la vidéo avec une marge, et les quatre coins à déplacer au doigt ou au lecteur d’écran. */
@Composable
private fun CourtImage(step: Step.Court, model: AnalystViewModel, modifier: Modifier) {
    val picture = remember(step.still) { step.still.image?.asImageBitmap() }
    val margin = AnalystViewModel.Margin.toFloat()
    BoxWithConstraints(modifier.aspectRatio(step.aspect.toFloat()).background(BcrColors.Raised).clipToBounds()) {
        val density = LocalDensity.current
        val full = with(density) { maxWidth.toPx() }
        val tall = with(density) { maxHeight.toPx() }
        val w = full / (1 + 2 * margin)
        val h = tall / (1 + 2 * margin)
        fun place(p: FloorPoint) = Offset(((p.x + margin) * w).toFloat(), ((p.y + margin) * h).toFloat())
        val dots = step.setup.corners.map(::place)
        Canvas(Modifier.fillMaxSize()) {
            if (picture != null) drawImage(picture, dstOffset = IntOffset((margin * w).roundToInt(), (margin * h).roundToInt()), dstSize = IntSize(w.roundToInt(), h.roundToInt()))
            val path = Path().apply {
                dots.forEachIndexed { i, p -> if (i == 0) moveTo(p.x, p.y) else lineTo(p.x, p.y) }
                close()
            }
            drawPath(path, Color.White, style = Stroke(2.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 3.dp.toPx()))))
        }
        val half = with(density) { BcrSpace.Target.toPx() / 2 }
        dots.forEachIndexed { i, dot -> Corner(i, dot, half, model) { x, y -> FloorPoint((x / w - margin).toDouble(), (y / h - margin).toDouble()) } }
    }
}

@Composable
private fun Corner(index: Int, dot: Offset, half: Float, model: AnalystViewModel, floor: (Float, Float) -> FloorPoint) {
    val at by rememberUpdatedState(dot)
    val convert by rememberUpdatedState(floor)
    val name = stringResource(R.string.analyst_corner, index + 1)
    val moves = listOf(
        Triple(stringResource(R.string.analyst_left), -Nudge, 0.0), Triple(stringResource(R.string.analyst_right), Nudge, 0.0),
        Triple(stringResource(R.string.analyst_up), 0.0, -Nudge), Triple(stringResource(R.string.analyst_down), 0.0, Nudge),
    )
    Box(
        Modifier.offset { IntOffset((at.x - half).roundToInt(), (at.y - half).roundToInt()) }.size(BcrSpace.Target)
            .pointerInput(index) {
                awaitEachGesture {
                    // Le doigt prend le repère tout de suite : la page ne défile pas sous lui.
                    val down = awaitFirstDown().also { it.consume() }
                    var x = at.x
                    var y = at.y
                    drag(down.id) { change ->
                        x += change.position.x - change.previousPosition.x
                        y += change.position.y - change.previousPosition.y
                        // Le repère suit le doigt : la position locale se décale d’autant.
                        change.consume()
                        model.place(index, convert(x, y))
                    }
                }
            }
            .clearAndSetSemantics {
                contentDescription = name
                customActions = moves.map { (label, dx, dy) -> CustomAccessibilityAction(label) { model.nudge(index, dx, dy); true } }
            },
        contentAlignment = Alignment.Center,
    ) {
        Box(Modifier.size(24.dp).background(BcrColors.Action, CircleShape).border(2.dp, Color.White, CircleShape), contentAlignment = Alignment.Center) {
            Text("${index + 1}", style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Bold))
        }
    }
}

private const val Nudge = 0.005
