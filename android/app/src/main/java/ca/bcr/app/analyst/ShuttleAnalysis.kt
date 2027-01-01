package ca.bcr.app.analyst

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

// Portage de `ios/BCR/Analyst/ShuttleAnalysis.swift`. Mesures et réglages : `ios/ANALYSTE.md`.

/** L’impact et l’arrêt peuvent être séparés par un rebond ou une glissade. */
internal data class TerminalEvidence(
    val near: Boolean,
    val margin: Double,
    val net: Boolean,
    val time: Double,
    val settledAtNet: Boolean = false,
) {
    fun finish(winnerNear: Boolean): Finish = when {
        net -> Finish.Net
        near == winnerNear && margin < -0.04 -> Finish.Out
        near != winnerNear && margin > 0.04 -> Finish.Winner
        else -> Finish.Unknown
    }
}

/**
 * Détection temporelle dans l’image. La projection au sol du volant est réservée aux arrêts confirmés,
 * jamais au sommet d’une trajectoire. [check] est appelé régulièrement pour permettre l’abandon.
 */
internal class ShuttleAnalysis(
    private val map: CourtMap,
    private val setup: AnalystSetup,
    private val players: List<PlayerFrame>,
    private val classifier: StrokeClassifier,
    aspect: Double? = null,
    private val check: () -> Unit = {},
) {
    private val camera = aspect?.let { CourtCamera.of(map, it) }
    private val scale: FloorPoint

    /** Présent en simple quand la caméra est posée près du sol. */
    private val low: LowCamera?

    /** Vols en trois dimensions, en simple, quand la perspective est exploitable. */
    private val flights: LowCamera?

    init {
        val c = setup.corners
        val across = 1080 / (c[1].x - c[0].x + c[2].x - c[3].x)
        val down = 760 / (c[2].y + c[3].y - c[0].y - c[1].y)
        // Un terrain écrasé par une caméra basse ne doit pas étirer la hauteur des frappes.
        val limit = aspect?.takeIf { it > 0 }?.let { LowCamera.Stretch * across / it } ?: down
        scale = FloorPoint(across, min(down, limit))
        flights = if (setup.doubles || aspect == null) null else CourtCamera.of(map, aspect, 0.5)?.let { LowCamera(it, aspect, scale, players) }
        low = if (camera?.isLow == true) flights else null
    }

    private class Contact(
        val index: Int, val foot: FloorPoint, val strength: Double, val service: Boolean, val receiverOnly: Boolean = false,
    ) {
        val near: Boolean get() = !receiverOnly && foot.y > 6.7
    }

    /** On attend le début de la séquence suivante avant de publier le point. */
    private class Detection(
        val rally: AutoRally,
        val serve: AutoStroke?,
        val tentativeFinish: Finish,
        val terminal: TerminalEvidence? = null,
        val tail: List<ShuttleDot> = emptyList(),
    )

    private class ServiceStart(val time: Double, val foot: FloorPoint, val strong: Boolean, val receiverOnly: Boolean = false) {
        val near: Boolean get() = !receiverOnly && foot.y > 6.7
    }

    private class Pair(val near: FloorPoint, val far: FloorPoint) {
        fun distance(o: Pair) = max(near.distance(o.near), far.distance(o.far))
    }

    /** Avance dans la liste des joueurs, partagée entre deux recherches de fin d’échange. */
    private class Cursor(var at: Int = 0)

    private fun courtWidth() = (map.screen(FloorPoint(6.1, 6.7)).x - map.screen(FloorPoint(0.0, 6.7)).x) * scale.x

    private fun near(time: Double) = setup.isNear(time)

    /** Écart entre deux points de l’image, dans l’échelle du terrain. */
    private fun span(a: ShuttleDot, b: ShuttleDot) = ((a.image - b.image) * scale).length

    fun terminalEvidence(dots: List<ShuttleDot>, end: Double): TerminalEvidence? {
        if (setup.doubles || dots.size < 8) return null
        val width = courtWidth()
        if (width <= 0) return null
        // Après un passage au ruban, même si le contact avec les mailles est occulté, chercher un arrêt
        // durable à la base du filet.
        for (i in 2 until dots.size - 5) {
            val dot = dots[i]
            if (abs(dot.time - end) >= 2.8) continue
            val p = map.floor(dot.image) ?: continue
            if (abs(p.y - 6.7) >= 0.80 || p.x !in 0.0..6.1) continue
            val still = dots.from(i).head { it.time - dot.time <= 0.4 }
            val stable = still.filter { it.confidence >= 0.50 && span(it, dot) < 18 }
            if (stable.size < max(5, still.size - 1) || stable.last().time - stable.first().time < 0.16) continue
            // Du plus récent au plus ancien.
            val tape = dots.subList(0, i).asReversed().head { dot.time - it.time <= 1.6 }
            fun gap(sample: ShuttleDot) = (dot.image - sample.image) * scale / width
            val high = tape.filter { sample -> gap(sample).let { sample.confidence >= 0.50 && abs(it.x) < 0.15 && it.y in 0.15..0.36 } }
            if (high.size < 2) continue
            val top = high.last()
            if (high.first().time - top.time < 0.035) continue
            if (tape.none { sample ->
                    gap(sample).let { sample.confidence >= 0.50 && sample.time > top.time && abs(it.x) < 0.10 && it.y in 0.035..0.26 }
                }
            ) continue
            return TerminalEvidence(p.y > 6.7, 0.0, true, dot.time, settledAtNet = true)
        }
        return impactEvidence(dots, end, width)
    }

    private fun impactEvidence(dots: List<ShuttleDot>, end: Double, width: Double): TerminalEvidence? {
        fun delta(i: Int, j: Int) = (dots[i].image - dots[j].image) * scale
        var best: TerminalEvidence? = null
        var bestScore = 0.0
        for (i in 2 until dots.size - 4) {
            val hit = dots[i]
            if (hit.time < end - 3.8 || hit.time > end + 0.9 || hit.confidence < 0.50) continue
            var a = i - 2
            while (a > 0 && hit.time - dots[a].time < 0.12) a--
            val dt = hit.time - dots[a].time
            val fall = delta(i, a).y
            if (dt !in 0.07..0.21 || fall <= 145 * dt) continue
            if (!(a until i).all { j ->
                    val gap = dots[j + 1].time - dots[j].time
                    dots[j].confidence >= 0.50 && gap > 0 && gap <= 0.11 && delta(j + 1, j).length < 2500 * gap
                }
            ) continue
            // Le premier freinage doit être suivi d’une stabilisation proche.
            val post = dots[i + 2].time - hit.time
            if (post <= 0 || post > 0.15 || delta(i + 2, i).y / post >= 0.4 * fall / dt) continue
            val rest = rest(dots, i, width) ?: continue
            // Un point isolé peut venir du court voisin. Une autre trajectoire suivie entre la descente et
            // l’arrêt exclut ce premier impact.
            if (delta(rest, i).length >= 26 &&
                !((i..rest).count { delta(it, i).length > 150 } <= 1 && flight(dots.subList(i, rest + 1)) <= 0.52)
            ) continue
            val p = map.ground(hit.image) ?: continue
            val margin = margin(p)
            if (margin <= -1.5) continue
            val base = map.screen(FloorPoint(p.x, 6.7))
            val toNet = abs(p.y - 6.7)
            // Un smash bloqué dans les mailles peut paraître tomber dans le fond du terrain. Vérifier le
            // freinage et la chute qui suit.
            val height = (base.y - hit.image.y) * scale.y / width
            var net = height in 0.07..0.24 && fall / dt > 750 &&
                (i + 2 until dots.size).asSequence().takeWhile { dots[it].time - hit.time < 0.6 }
                    .any { delta(it, i).y > 32 && abs(delta(it, i).x) < 40 }
            if (toNet < 1.8 && p.x in 0.0..6.1) {
                // Chute au pied du filet ou volant qui s’attarde sur le ruban.
                for (j in i - 1 downTo 0) {
                    val elapsed = hit.time - dots[j].time
                    if (elapsed > 0.95) break
                    val d = (base - dots[j].image) * scale / width
                    if (elapsed <= 0.16 || d.y !in 0.16..0.30 || abs(d.x) >= 0.18) continue
                    val tape = j + 3 < i && dots[j + 3].time - dots[j].time <= 0.18 &&
                        delta(j + 3, j).length < 9 && abs(d.x) < 0.07
                    if (toNet < 0.95 || tape) {
                        net = true
                        break
                    }
                }
            }
            if (!net && toNet <= 0.95) continue
            // Le volant peut rester accroché dans le filet. Un arrêt dans sa hauteur sans progression
            // latérale reste ambigu.
            if (!net && height in 0.08..0.26 && margin > 0.55 && abs(delta(min(i + 10, dots.lastIndex), i).x) < 12) continue
            // Privilégier un freinage marqué, près de la fin estimée.
            val score = (if (net) 2.0 else 0.0) + min(1.0, fall / dt / 500) + hit.confidence -
                abs(hit.time - end) * 0.24 - (dots[rest].time - hit.time) * 0.25
            if (score > bestScore) {
                bestScore = score
                best = TerminalEvidence(p.y > 6.7, margin, net, hit.time)
            }
        }
        return best
    }

    /** Début de l’immobilisation qui suit l’impact [i]. */
    private fun rest(dots: List<ShuttleDot>, i: Int, width: Double): Int? {
        for (j in i until dots.size - 3) {
            if (dots[j].time - dots[i].time > 1.05) return null
            if (span(dots[j], dots[i]) > width * 0.18) continue
            var k = j + 3
            while (k + 1 < dots.size && dots[k].time - dots[j].time < 0.18) k++
            if (dots[k].time - dots[j].time in 0.12..0.32 && (j..k).all { span(dots[it], dots[j]) < 17 && dots[it].confidence >= 0.5 }) return j
        }
        return null
    }

    /** Distance à la ligne la plus proche en simple, négative dehors. */
    private fun margin(p: FloorPoint) = minOf(p.x - 0.46, 5.64 - p.x, min(p.y, 13.4 - p.y))

    /**
     * Une frappe peut dévier le volant avant qu’il ne touche le sol. Tester la rupture de trajectoire à la
     * profondeur des joueurs, sans prendre la projection au sol d’un point en vol pour un rebond.
     */
    private fun reachable(dot: ShuttleDot, near: Boolean): Boolean {
        val camera = camera ?: return false
        return feet(dot.time).any { foot ->
            (foot.y > 6.7) == near &&
                camera.section(dot.image, foot.y)?.let { abs(it.x - foot.x) < 1.6 && it.height in 0.08..3.3 } == true
        }
    }

    /**
     * Après une défense en extension, la dernière position peut être celle d’un volant qui a roulé jusqu’au
     * filet. Chercher une déviation basse, un déplacement du joueur vers le point et une perte de suivi
     * entre le vol en diagonale et la position de repos.
     */
    fun lowDeflection(dots: List<ShuttleDot>, stop: Double, defenderNear: Boolean): Boolean {
        val camera = camera ?: return false
        val arc = dots.filter { stop - it.time in 0.0..2.4 && it.confidence >= 0.5 }
        if (arc.size < 12) return false
        val rest = arc.last()
        val floor = map.floor(rest.image) ?: return false
        if (abs(floor.y - 6.7) >= 0.45) return false
        val gap = arc.indices.drop(1).firstOrNull { arc[it].time - arc[it - 1].time > 0.28 && stop - arc[it].time < 0.28 } ?: return false
        val before = arc[gap - 1]
        val after = arc[gap]
        if (after.time - before.time >= 1 || span(before, rest) >= 90) return false
        for (i in 3 until arc.size - 4) {
            val dot = arc[i]
            val a = arc[i - 3]
            val b = arc[i + 3]
            if (before.time - dot.time !in 0.4..1.4 || dot.time - a.time !in 0.08..0.19 || b.time - dot.time !in 0.08..0.19) continue
            val p = map.floor(dot.image) ?: continue
            if ((p.y > 6.7) != defenderNear || abs(p.y - 6.7) <= 2 || p.x !in 0.46..5.64) continue
            val incoming = (dot.image - a.image) * scale
            val back = (b.image - dot.image) * scale
            if (incoming.y <= 14 || back.y >= -15 || abs(incoming.x) <= 12 || incoming.x * back.x >= 0 ||
                (rest.image.x - dot.image.x) * incoming.x >= 0
            ) continue
            val nearby = feet(dot.time + 0.10).filter { (it.y > 6.7) == defenderNear }
            if (nearby.none { foot -> camera.section(dot.image, foot.y)?.let { abs(it.x - foot.x) < 1.9 && abs(it.height) < 0.55 } == true }) continue
            if (feet(dot.time + 0.55).any { foot ->
                    (foot.y > 6.7) == defenderNear && abs(foot.x - p.x) < 0.85 && nearby.any { abs(foot.x - it.x) > 1.1 }
                }
            ) return true
        }
        return false
    }

    private class Impact(val time: Double, val point: FloorPoint, val stop: FloorPoint, val side: Double, val rebound: Boolean)

    /**
     * Rattraper les impacts brièvement masqués et contrôler les chutes près des lignes avec le prochain
     * service. Sans freinage ou stabilisation mesurable, garder le verdict initial.
     */
    fun finalFlight(dots: List<ShuttleDot>, end: Double, winnerNear: Boolean, initial: Finish): Finish {
        if (setup.doubles || camera == null || dots.size < 8) return initial
        val width = courtWidth()
        if (width <= 0) return initial
        val impact = lastImpact(dots, end, winnerNear, initial, width) ?: return initial
        if (impact.rebound) return Finish.Winner
        val p = impact.point
        val rest = impact.stop
        val near = p.y > 6.7
        val netDistance = abs(p.y - 6.7)
        val margin = margin(p)
        val stopMargin = margin(rest)
        // Ne pas confondre une sortie latérale qui longe le poteau avec un volant ralenti dans les mailles.
        if (near == winnerNear && margin < -0.08 && netDistance > 0.65 && stopMargin < 0) return Finish.Out
        val approach = dots.filter { impact.time - it.time in 0.04..0.7 && it.confidence >= 0.50 }
        val early = approach.firstOrNull()
        val late = approach.lastOrNull()
        // Près du poteau, un vol qui tombe sans freinage du côté du gagnant longe parfois la ligne au lieu
        // de heurter le filet.
        if (initial == Finish.Unknown && near == winnerNear && netDistance > 1 && abs(margin) < 0.18 &&
            abs(stopMargin) < 0.28 && abs(impact.side) > 20 && margin < stopMargin &&
            early != null && late != null && late.time - early.time > 0.42 &&
            approach.zipWithNext().all { (a, b) -> b.time - a.time <= 0.10 && b.image.y > a.image.y }
        ) return Finish.Out
        if (netDistance < 2.1 && abs(rest.y - 6.7) < 1.7) {
            if (margin < -0.1 && stopMargin < -0.1 && netDistance > 0.65) return Finish.Out
            // Le ruban peut dévier le volant sans arrêter l’échange. Vérifier de quel côté il rebondit et
            // finit sa course.
            if (initial == Finish.Net && near != winnerNear && netDistance > 0.60 &&
                (rest.y - 6.7) * (p.y - 6.7) > 0 && abs(rest.y - 6.7) > netDistance &&
                margin > 0.12 && stopMargin > 0.12 && approach.size >= 7 && early != null && late != null &&
                abs(early.image.x - late.image.x) * scale.x > 15 &&
                dots.any { sample ->
                    impact.time - sample.time in 0.7..1.4 && sample.confidence >= 0.5 &&
                        abs(sample.image.x - late.image.x) * scale.x > width * 0.10 &&
                        (sample.image.x - early.image.x) * (early.image.x - late.image.x) > 0
                } && approach.any { reachable(it, near) }
            ) return Finish.Winner
            // Un amorti qui file en diagonale sous le ruban avec une fente du receveur peut s’arrêter près
            // du pied du filet.
            if (initial == Finish.Net && near != winnerNear && netDistance > 0.48 && margin > 0.06 &&
                abs(impact.side) > 90 && impact.side * (rest.x - p.x) > 0 && approach.takeLast(6).any { reachable(it, near) }
            ) return Finish.Winner
            val stopped = approach.count { sample -> camera.section(sample.image, 6.7)?.let { it.height in 0.80..1.57 } == true }
            if ((stopped >= 3 || (netDistance < 0.28 && abs(rest.y - 6.7) < 0.38)) && netDistance < 1.85 && abs(impact.side) < 300) {
                return Finish.Net
            }
        }
        if (initial != Finish.Unknown || netDistance <= 1.3) return initial
        // À hauteur du filet une immobilisation sans glissement peut correspondre à un volant dans les mailles.
        if (netDistance < 5.8 && abs(rest.y - p.y) < 0.55 && abs(impact.side) < 150) return initial
        if (near != winnerNear && margin > -0.5 && (margin > 0.04 || stopMargin < -0.1) && stopMargin > -1.35) return Finish.Winner
        if (near == winnerNear && margin < -0.04 && stopMargin < -0.1) return Finish.Out
        if (near == winnerNear && netDistance > 6.45 && abs(margin) < 0.16 && abs(stopMargin) < 0.14 &&
            abs(rest.y - 6.7) > netDistance && abs(impact.side) < 80
        ) return Finish.Out
        return initial
    }

    private fun lastImpact(dots: List<ShuttleDot>, end: Double, winnerNear: Boolean, initial: Finish, width: Double): Impact? {
        fun projected(dot: ShuttleDot): FloorPoint {
            val h = map.inverse * Vec3(dot.image, 1.0)
            return FloorPoint(h.x * 6.1, h.y * 13.4) / max(h.z, 0.00001)
        }
        var found: Impact? = null
        for (i in 2 until dots.size - 4) {
            val hit = dots[i]
            if (hit.time - end !in -3.2..1.3 || hit.confidence < 0.50) continue
            val a = dots[i - 2]
            val b = dots[i - 1]
            val dt = hit.time - a.time
            if (dt !in 0.04..0.16 || min(a.confidence, b.confidence) < 0.5) continue
            val v = (hit.image - a.image) * scale / dt
            if (v.y <= 120 || v.length >= 2500 || b.image.y <= a.image.y || hit.image.y < b.image.y - 0.004) continue
            val next = dots[i + 1]
            val gap = next.time - hit.time
            if (gap <= 0 || gap > 0.15 || (next.image.y - hit.image.y) * scale.y / gap >= v.y * 0.55) continue
            val post = dots.from(i + 1).head { it.time - hit.time < 0.64 }
            if (post.size < 4) continue
            val last = post.last()
            if (last.time - hit.time < 0.16 || !post.all { span(it, hit) < width * 0.19 } ||
                !post.takeLast(4).all { it.confidence >= 0.5 && span(it, last) < 14 }
            ) continue
            // Lissage du détecteur : le premier ralentissement peut précéder le bas du rebond de quelques
            // images. Conserver uniquement une descente continue vers ce premier minimum.
            var bottom = hit
            var weak = 0
            for (sample in post.take(4)) {
                if (sample.confidence < 0.5) weak++
                if (sample.time - hit.time > 0.17 || weak > 1 || sample.confidence < 0.45 ||
                    sample.image.y < bottom.image.y || span(sample, bottom) >= 22
                ) break
                bottom = sample
            }
            val p = projected(hit)
            val q = projected(last)
            val ground = projected(bottom)
            if (initial == Finish.Unknown && bottom.confidence >= 0.6 && abs(p.y - 6.7) > 3.5 && (ground.y > 6.7) != winnerNear &&
                margin(ground) > 0.28 && (bottom.image.y - hit.image.y) * scale.y > 12 && ground.distance(q) < 0.55 &&
                post.any { it.time > bottom.time && (bottom.image.y - it.image.y) * scale.y > 3 }
            ) {
                found = Impact(bottom.time, ground, q, v.x, true)
                continue
            }
            if (p.x !in -1.0..7.1 || p.y !in -1.6..15.0) continue
            if (found != null && hit.time - found.time < 0.55) continue
            found = Impact(hit.time, p, q, v.x, false)
        }
        return found
    }

    private fun resolved(detection: Detection, serve: AutoStroke?, continuous: Boolean = false): AutoRally {
        val rally = detection.rally
        // Une longue pause ne relie deux points que dans un match où les deux préparations sont visibles,
        // sans reprise intermédiaire.
        val limit = if (continuous) 100.0 else 35.0
        if (serve == null || serve.time - rally.end !in 0.75..limit || changed(rally.end, serve.time)) {
            // Sans confirmation du service, une chute au filet doit suivre une frappe récente, distincte du rebond.
            val trace = detection.terminal
            val last = rally.strokes.lastOrNull()
            val settled = trace != null && trace.settledAtNet && rally.finish == Finish.Unknown && last != null &&
                trace.time - last.time in 0.18..(if (detection.tail.isEmpty()) 1.9 else 0.95)
            return if (settled) AutoRally(rally.strokes, rally.end, Finish.Net) else rally
        }
        // Le serveur donne le côté gagnant. Une chute contradictoire ne permet plus d’attribuer une faute ou
        // un coup gagnant au dernier frappeur.
        val finish = if (rally.finish == Finish.Unknown) detection.tentativeFinish else rally.finish
        val winnerNear = serve.mine == near(rally.end)
        val inferred = detection.terminal?.finish(winnerNear) ?: Finish.Unknown
        val cause = when {
            inferred != Finish.Unknown -> inferred
            finish.pointWon(rally.strokes.lastOrNull()) == serve.mine -> finish
            else -> Finish.Unknown
        }
        var decision = finalFlight(detection.tail, rally.end, winnerNear, cause)
        val trace = detection.terminal
        if (decision == Finish.Net && trace != null && trace.settledAtNet && lowDeflection(detection.tail, trace.time, !winnerNear)) {
            decision = Finish.Winner
        }
        return AutoRally(rally.strokes, rally.end, decision, serve)
    }

    private fun changed(after: Double, until: Double) = setup.changes.any { it > after && it <= until }

    private fun playerIndex(time: Double) = players.firstAtOrAfter(time) { it.time }

    private fun feet(time: Double): List<FloorPoint> {
        val l = playerIndex(time)
        return listOf(l - 1, l).filter { it in players.indices && abs(players[it].time - time) <= 0.25 }
            .sortedBy { abs(players[it].time - time) }
            .flatMap { players[it].feet + players[it].approximate }
    }

    private fun pair(frame: PlayerFrame): Pair? {
        if (frame.feet.size != 2) return null
        return Pair(frame.feet.firstOrNull { it.y > 6.7 } ?: return null, frame.feet.firstOrNull { it.y < 6.7 } ?: return null)
    }

    /**
     * Durée de vol réellement suivie, sans compter les sauts d’une silhouette à l’autre, les points
     * immobiles et les images manquantes.
     */
    private fun flight(dots: List<ShuttleDot>): Double {
        var duration = 0.0
        for (i in 1 until dots.size) {
            val a = dots[i - 1]
            val b = dots[i]
            val dt = b.time - a.time
            if (dt <= 0 || dt >= 0.11 || min(a.confidence, b.confidence) < 0.50) continue
            if (span(a, b) / dt in 85.0..2200.0) duration += dt
        }
        return duration
    }

    /**
     * Le couloir de vol s’élargit du côté où les lignes divergent le plus. Une caméra placée à droite doit
     * donner le reflet de la vue prise à gauche, y compris pour l’exclusion d’un terrain voisin.
     */
    fun flightCorridor(launch: Boolean): ClosedFloatingPointRange<Double> {
        val left = map.screen(FloorPoint(0.0, 6.7)).x
        val right = map.screen(FloorPoint(6.1, 6.7)).x
        val c = setup.corners
        val skew = (c[0].x - c[3].x) - (c[2].x - c[1].x)
        val offset = (skew / 0.30).coerceIn(-1.0, 1.0) * if (launch) 0.0575 else 0.02
        val margin = if (launch) 0.0825 else 0.10
        return (left - margin - offset)..(right + margin - offset)
    }

    private fun pulse(i: Int, every: Int = 512) {
        if (i % every == 0) check()
    }

    /**
     * Caméra basse en simple. Le joueur éloigné peut rester masqué durant presque tout le match. N’utiliser
     * alors que des préparations répétées au premier plan, avec déplacement puis vol dans le couloir du terrain.
     */
    private fun foregroundStarts(dots: List<ShuttleDot>): List<ServiceStart> {
        if (players.isEmpty() || players.last().time - players.first().time <= 80) return emptyList()
        if (players.count { pair(it) != null } * 5 >= players.size) return emptyList()
        val feet = players.map { frame -> frame.feet.filter { it.y > 6.7 }.singleOrNull() }
        if (feet.count { it != null } * 3 <= players.size) return emptyList()
        val corridor = flightCorridor(true)
        var cursor = 0
        val poses = ArrayList<ServiceStart>()
        for (i in 3 until players.size) {
            pulse(i)
            val t = players[i].time
            val foot = feet[i] ?: continue
            if (foot.y !in 8.65..10.6 || abs(foot.x - 3.05) >= 2.35 || t - players[i - 3].time !in 0.55..1.15) continue
            val still = feet.subList(i - 3, i + 1).filterNotNull()
            if (still.size != 4 || !still.all { foot.distance(it) <= 0.28 }) continue
            var response = 0.0
            var travel = 0.0
            for (j in i + 1 until players.size) {
                val dt = players[j].time - t
                if (dt > 2.5) break
                travel = max(travel, foot.distance(feet[j] ?: continue))
                if (dt <= 1.65) response = travel
            }
            if (response < 0.34 || travel < 0.62) continue
            while (cursor < dots.size && dots[cursor].time < t - 0.2) cursor++
            val launch = dots.from(cursor).head { it.time < t + 3.5 }.filter { it.image.x in corridor }
            if (flight(launch.head { it.time < t + 1.7 }) <= 0.16 || flight(launch) <= 0.44) continue
            val ready = still.reduce(FloorPoint::plus) / 4.0
            val prior = poses.lastOrNull()
            if (prior != null && t - prior.time < 2) {
                if ((prior.foot.distance(ready) > 0.45 || t - prior.time >= 1.4) && abs(prior.foot.y - 9.3) < abs(ready.y - 9.3)) continue
                poses.removeAt(poses.lastIndex)
            }
            poses += ServiceStart(t, ready, false)
        }
        // Caler le centre sur les deux positions de service proches de la médiane du court. Les pieds vus en
        // oblique sont souvent décalés.
        val xs = poses.map { it.foot.x }.filter { abs(it - 3.05) < 0.75 }.sorted()
        var lower = 0
        var count = 0
        var center = 3.05
        xs.forEachIndexed { i, x ->
            while (x - xs[lower] > 0.66) lower++
            if (i - lower + 1 > count) {
                count = i - lower + 1
                center = (xs[lower] + x) / 2
            }
        }
        if (count < 4 || abs(center - 3.05) > 0.4) return emptyList()
        val starts = ArrayList<ServiceStart>()
        poses.forEachIndexed { i, pose ->
            pulse(i, 64)
            val distance = abs(pose.foot.x - center)
            if (distance in 0.39..0.53) return@forEachIndexed
            val radius = if (distance > 0.8) FloorPoint(0.27, 0.92) else FloorPoint(0.38, 0.38)
            if (poses.asSequence().filter { ((it.foot - pose.foot) / radius).length < 1 }.take(3).count() < 3) return@forEachIndexed
            if (starts.isNotEmpty() && pose.time - starts.last().time < 8) return@forEachIndexed
            starts += ServiceStart(pose.time - if (distance < 0.39) 0.24 else 0.0, pose.foot, false, distance > 0.53)
        }
        // Écarter les préparations isolées de l’échauffement.
        val first = starts.indices.firstOrNull { it + 2 < starts.size && starts[it + 2].time - starts[it].time < 65 } ?: return emptyList()
        val kept = starts.from(first)
        if (kept.size < 6 || kept.none { it.receiverOnly } || kept.last().time - kept.first().time > (kept.size - 1) * 60.0) return emptyList()
        return kept
    }

    /**
     * En simple, chercher une préparation stable en diagonale. Le joueur le plus près de la ligne centrale
     * est le serveur probable. Il faut aussi un départ du receveur et un vol soutenu du volant.
     */
    private fun serviceStarts(dots: List<ShuttleDot>): List<ServiceStart> {
        if (setup.doubles || dots.isEmpty()) return emptyList()
        val result = ArrayList<ServiceStart>()
        var cursor = 0
        for (i in players.indices) {
            pulse(i)
            val t = players[i].time
            val ready = pair(players[i]) ?: continue
            if (!players[i].feet.all { abs(it.y - 6.7) in 1.65..5.3 && abs(it.x - 3.05) < 1.85 }) continue
            if ((ready.near.x - 3.05) * (ready.far.x - 3.05) >= 0.12) continue
            val preference = servicePreference(ready.near, ready.far)
            val near = abs(ready.near.x - 3.05) < abs(ready.far.x - 3.05)
            val server = if (near) ready.near else ready.far
            val receiver = if (near) ready.far else ready.near
            if (abs(server.x - 3.05) >= 0.65 || abs(receiver.x - 3.05) - abs(server.x - 3.05) <= 0.34) continue
            // Du plus récent au plus ancien.
            val prior = players.subList(0, i).asReversed().head { t - it.time <= 1.0 }.mapNotNull { frame -> pair(frame)?.let { frame.time to it } }
            if (prior.size < 2 || t - prior.last().first < 0.58 || !prior.all { it.second.distance(ready) < 0.42 }) continue
            var response = 0.0
            var recovery = 0.0
            for (next in players.from(i + 1).head { it.time - t <= 2.4 }) for (foot in next.feet) {
                if ((foot.y > 6.7) == near) {
                    recovery = max(recovery, foot.distance(server))
                } else if (next.time - t <= 1.05) {
                    response = max(response, foot.distance(receiver))
                }
            }
            if (response <= 0.46) continue
            while (cursor < dots.size && dots[cursor].time < t - 0.30) cursor++
            val tracked = flight(dots.from(cursor).head { it.time < t + 1.25 })
            // Si les silhouettes se superposent à la reprise, exiger une fente franche et davantage de vol suivi.
            if (tracked < 0.28 || !(recovery > 0.47 || (response > 0.85 && tracked > 0.60))) continue
            val strong = prior.all { it.second.distance(ready) < 0.33 }
            if (!strong && !(abs(preference) >= 2.5 && (preference > 0) == near && tracked > 0.48)) continue
            // Prendre la dernière posture stable avant la reprise, au milieu de l’intervalle d’échantillonnage.
            val time = t - min(0.15, (t - players[i - 1].time) / 2)
            val previous = result.lastOrNull()
            if (previous != null && time - previous.time < 2) {
                if (previous.strong && !strong) continue
                result.removeAt(result.lastIndex)
            }
            result += ServiceStart(time, server, strong)
        }
        if (result.size < 3) foregroundStarts(dots).let { if (it.isNotEmpty()) return it }
        // Une seconde posture incertaine pendant un échange en cours ne constitue pas un nouveau départ, même
        // en cas de perte du volant.
        if (result.size < 3 || !regular(result)) return result.filter { it.strong }
        return result.filterIndexed { i, start -> i == 0 || start.strong || start.time - result[i - 1].time >= 8 }
    }

    private fun regular(starts: List<ServiceStart>) =
        starts.size >= 3 && starts.last().time - starts.first().time <= (starts.size - 1) * 60.0

    private fun moving(a: PlayerFrame, b: PlayerFrame): Boolean {
        val dt = b.time - a.time
        if (dt <= 0 || dt >= 0.55) return false
        return a.feet.any { p -> b.feet.any { q -> (p.y > 6.7) == (q.y > 6.7) && p.distance(q) / dt in 2.25..11.0 } }
    }

    /**
     * Chercher la fin d’activité des deux joueurs en même temps que la perte du volant. Un dégagé peut sortir
     * du cadre pendant plusieurs pas.
     */
    private fun playEnd(dots: List<ShuttleDot>, start: Double, stop: Double, player: Cursor): Double {
        var time = start
        var lastFlight = start
        var lastMove = start
        var cursor = 0
        while (time < stop && time - lastFlight <= 2.4 && time - lastMove <= 2.8) {
            while (cursor < dots.size && dots[cursor].time < time) cursor++
            if (cursor >= dots.size) break
            val span = dots.from(cursor).head { it.time < time + 0.8 }
            val tracked = flight(span)
            if (tracked > 0.24) lastFlight = time + 0.8
            // Une pause du volant sur le terrain bloque les trajectoires parasites captées ensuite, notamment
            // sur le court voisin.
            if (time > start + 1 && span.size >= 6 && span.last().time - span.first().time >= 0.50 &&
                map.floor(span.first().image) != null && span.all { span(it, span.first()) < 16 }
            ) return min(time + 0.35, stop)
            while (player.at + 1 < players.size && players[player.at].time <= time + 0.4) {
                val a = players[player.at]
                val b = players[player.at + 1]
                player.at++
                if (a.time >= time - 0.25 && moving(a, b) && ((pair(a) != null && pair(b) != null) || tracked > 0.36)) lastMove = time + 0.6
            }
            time += 0.4
        }
        return minOf(stop, lastFlight, max(start + 1.8, lastMove + 1.5))
    }

    /**
     * Repérer aussi le jeu entre deux mises en jeu reconnues. Si le départ d’un échange a été manqué, son
     * successeur ne doit pas valider le point d’avant. Un déplacement isolé pour ramasser le volant ne suffit pas.
     */
    private fun interveningPlay(dots: List<ShuttleDot>, allowSingle: Boolean = false): Boolean {
        if (dots.isEmpty() || dots.last().time - dots.first().time < 0.6) return false
        var cursor = 0
        var prior: Double? = null
        for (i in playerIndex(dots.first().time) until players.size) {
            val t = players[i].time
            if (t > dots.last().time || i + 1 >= players.size) break
            if (!(allowSingle || (pair(players[i]) != null && pair(players[i + 1]) != null)) || !moving(players[i], players[i + 1])) continue
            while (cursor < dots.size && dots[cursor].time < t - 0.6) cursor++
            if (flight(dots.from(cursor).head { it.time < t + 0.6 }) > 0.30) {
                if (prior != null && t - prior <= 2.4) return true
                prior = t
            }
        }
        return false
    }

    private fun reviewMatch(dots: List<ShuttleDot>, sampled: Int, starts: List<ServiceStart>): ShuttleReview {
        val sequences = ArrayList<AutoRally>()
        var cursor = 0
        val player = Cursor()
        // En l’absence d’une cadence régulière, conserver aussi les extraits sans préparation visible,
        // notamment dans les vidéos montées.
        val regular = regular(starts)
        val foreground = starts.any { it.receiverOnly }
        var pending: Detection? = null
        fun close(serve: AutoStroke?, continuous: Boolean = false) {
            pending?.let { sequences += resolved(it, serve, continuous) }
            pending = null
        }
        for (i in 0..starts.size) {
            check()
            val start = starts.getOrNull(i)
            val boundary = start?.let { it.time - 0.75 } ?: Double.POSITIVE_INFINITY
            val gap = dots.from(cursor).head { it.time < boundary }
            if (foreground && i > 0 && flight(gap) > 1.8 && interveningPlay(gap, true)) close(null)
            if ((!regular && gap.isNotEmpty()) || interveningPlay(gap)) {
                val next = start?.let { AutoStroke(it.time, it.near == near(it.time), Shot.Serve) }
                // En match continu, une remise isolée ou un ramassage ne justifie pas un point. Un vol soutenu
                // non résolu interdit néanmoins la liaison au service suivant. Avant le premier service
                // reconnu, garder les seuls échanges soutenus qui le précèdent de peu.
                val games = reviewFlights(gap, gap.size, next).sequences.filter { game ->
                    when {
                        !regular -> true
                        i == 0 && start != null -> game.strokes.size >= 4 && start.time - game.end < 90
                        else -> game.strokes.size >= 3 || game.strokes.firstOrNull()?.shot == Shot.Serve
                    }
                }
                if (!regular || games.isNotEmpty() || flight(gap) >= 1.2) {
                    close(null)
                    sequences += games
                }
            }
            if (start == null) break
            val following = starts.getOrNull(i + 1)?.let { it.time - 0.75 } ?: Double.POSITIVE_INFINITY
            val stop = min(following, setup.changes.filter { it > start.time }.minOrNull() ?: following)
            while (cursor < dots.size && dots[cursor].time < start.time) cursor++
            val window = dots.from(cursor).head { it.time <= stop }
            var end = playEnd(window, start.time, stop, player)
            if (regular && (foreground || end - start.time < 8)) {
                // Une brève perte de suivi en plein vol ne clôt pas le rallye.
                val more = window.skip { it.time < end + 0.25 }.head { it.time < end + 4.2 }
                val first = more.firstOrNull()
                if (first != null && first.time - end <= 2.6 &&
                    (interveningPlay(more, foreground) || (flight(more) > 0.78 && first.image.y < 0.16))
                ) end = playEnd(window.skip { it.time < first.time }, first.time, stop, player)
            }
            val run = ArrayList<ShuttleDot>()
            var landing: Int? = null
            for (dot in window) {
                if (dot.time > end + 0.36) break
                if (run.isNotEmpty() && dot.time <= run.last().time) continue
                run += dot
                val impact = landingIndex(run) ?: continue
                if (foreground || run[impact].time > end - 2.5) {
                    landing = impact
                    break
                }
            }
            var detection = analyze(run, landing ?: landingIndex(run, true), start, continuous = regular)
            if (detection != null) {
                val rally = detection.rally
                val last = rally.strokes.lastOrNull()
                if (foreground && last != null && rally.end - last.time > 6.5) {
                    // Un ramassage ou un volant voisin longtemps après la dernière frappe visible ne qualifie
                    // pas la fin de jeu.
                    detection = Detection(AutoRally(rally.strokes, rally.end, Finish.Unknown), detection.serve, Finish.Unknown)
                } else {
                    val tail = window.skip { it.time < rally.end - 4 }.head { it.time <= rally.end + 1.8 }
                    detection = Detection(
                        rally, detection.serve, detection.tentativeFinish, terminalEvidence(tail, rally.end), if (regular) tail else emptyList(),
                    )
                }
                if (regular && !foreground && rally.strokes.size == 1 && rally.end - start.time < 1 &&
                    detection.terminal == null && detection.rally.finish == Finish.Unknown
                ) continue
            }
            close(detection?.serve, regular && !foreground)
            pending = detection
            while (cursor < dots.size && dots[cursor].time < min(end + 1, stop)) cursor++
        }
        close(null)
        return ShuttleReview(sampled, dots.size, sequences)
    }

    fun review(dots: List<ShuttleDot>, sampled: Int): ShuttleReview {
        if (low != null) return reviewLow(dots, sampled, low)
        val raw = segment(dots, sampled)
        if (setup.doubles) return raw.copy(lowCamera = if (camera?.isLow == true) true else null)
        return ShuttleReview(sampled, raw.visible, raw.sequences.map { rally -> rally.copy(strokes = rally.strokes.map(::placed)) })
    }

    /** Ajoute la profondeur du frappeur quand toutes les positions voisines s’accordent. */
    private fun placed(stroke: AutoStroke): AutoStroke {
        val near = stroke.mine == near(stroke.time)
        val rear = feet(stroke.time).filter { (it.y > 6.7) == near && it.y in 0.0..13.4 && it.x in 0.0..6.1 }.map { abs(it.y - 6.7) >= 4.47 }
        return if (rear.isNotEmpty() && rear.all { it == rear.first() }) stroke.copy(rearCourt = rear.first()) else stroke
    }

    private class Passage(val strokes: List<AutoStroke>, val end: Double, val serve: AutoStroke? = null)

    /**
     * Caméra basse : regrouper les passages d’un même échange, écarter les ramassages et l’échauffement, puis
     * ne donner le point qu’à partir d’un service suivant confirmé. La profondeur est trop imprécise pour
     * nommer les coups ou la fin de l’échange.
     */
    private fun reviewLow(dots: List<ShuttleDot>, sampled: Int, low: LowCamera): ShuttleReview {
        val groups = ArrayList<Passage>()
        for (part in reviewFlights(dots, sampled, null).sequences) {
            if (part.strokes.isEmpty()) continue
            val first = part.strokes.first()
            val end = min(part.end, part.strokes.last().time + 3)
            val prior = groups.lastOrNull()
            if (prior != null && first.time - prior.strokes.last().time < 4 && !changed(prior.strokes.last().time, first.time)) {
                groups[groups.lastIndex] = Passage(prior.strokes + part.strokes, end)
            } else {
                groups += Passage(part.strokes, end)
            }
        }
        var rallies = groups.mapNotNull { group ->
            val first = group.strokes.first()
            if (group.strokes.size < 2 || group.strokes.last().time - first.time >= 2.2 * (group.strokes.size - 1)) return@mapNotNull null
            if (!served(first, dots, low)) return@mapNotNull group
            val serve = AutoStroke(first.time, first.mine, Shot.Serve)
            Passage(listOf(serve) + group.strokes.drop(1), group.end, serve)
        }
        val serves = rallies.mapNotNull { it.serve?.time }
        // Un match montre des services réguliers. Dans un court extrait, tout garder.
        if (serves.size >= 6) {
            val begin = serves.zipWithNext().firstOrNull { (a, b) -> b - a < 90 }?.first ?: serves[0]
            rallies = rallies.filterNot { it.strokes[0].time < begin || (it.strokes.size < 3 && it.serve == null) }
        }
        val sequences = rallies.mapIndexed { i, rally ->
            val next = rallies.getOrNull(i + 1)?.serve?.takeIf { it.time - rally.end in 0.75..40.0 && !changed(rally.end, it.time) }
            AutoRally(rally.strokes, rally.end, Finish.Unknown, next)
        }
        return ShuttleReview(sampled, dots.size, sequences, true)
    }

    /**
     * Première frappe précédée d’un volant calme, avec le joueur proche à sa place réglementaire. Un volant
     * déjà en vol signifie que le service a été manqué.
     */
    private fun served(stroke: AutoStroke, dots: List<ShuttleDot>, low: LowCamera): Boolean {
        val before = dots.from(dots.firstAtOrAfter(stroke.time - 1.4) { it.time }).head { it.time <= stroke.time - 0.03 }
        return flight(before.head { it.time < stroke.time - 0.6 }) <= 0.2 &&
            flight(before.skip { it.time < stroke.time - 0.6 }) <= 0.2 &&
            low.confirmsServe(stroke.mine == near(stroke.time), stroke.time)
    }

    private fun segment(dots: List<ShuttleDot>, sampled: Int): ShuttleReview {
        val starts = serviceStarts(dots)
        if (starts.isEmpty()) return reviewFlights(dots, sampled, null)
        if (starts.none { it.receiverOnly }) return reviewMatch(dots, sampled, starts)
        // Limiter la contamination des terrains voisins en hauteur, sans tronquer les chutes près des lignes
        // latérales.
        val corridor = flightCorridor(false)
        val baseline = min(setup.corners[0].y, setup.corners[1].y)
        val filtered = dots.filter { it.image.x in corridor || it.image.y > baseline + 0.025 }
        return reviewMatch(filtered, sampled, starts).copy(visible = dots.size)
    }

    private fun reviewFlights(dots: List<ShuttleDot>, sampled: Int, following: AutoStroke?): ShuttleReview {
        val sequences = ArrayList<AutoRally>()
        var run = ArrayList<ShuttleDot>()
        var pending: Detection? = null
        var visible = 0
        var lastFlight: Double? = null
        fun finish(stop: Int? = null) {
            val done = run
            run = ArrayList()
            val rested = lastFlight?.let { (done.firstOrNull()?.time ?: it) - it >= 2.2 } ?: true
            val detection = analyze(done, stop ?: landingIndex(done, true), rested = rested)
            // Ignorer les restes immobiles au sol, sans sauter par-dessus une trajectoire en mouvement dont les
            // contacts ont été perdus.
            if (detection == null &&
                (done.isEmpty() || done.last().time - done.first().time < 0.35 || done.none { span(it, done.first()) > 55 })
            ) return
            pending?.let { sequences += resolved(it, detection?.serve) }
            pending = detection
            lastFlight = done.lastOrNull()?.time
        }
        val speed = if (low == null) 3300.0 else LowCamera.Speed
        for (i in dots.indices) {
            pulse(i)
            val dot = dots[i]
            val last = run.lastOrNull()
            if (last != null) {
                val dt = dot.time - last.time
                if (dt <= 0) continue
                val gap = span(dot, last)
                if (i + 1 < dots.size && gap > 55 && dots[i + 1].time - last.time < 0.14 && span(dots[i + 1], last) < gap * 0.38) continue
                val highArc = max(last.image.y, dot.image.y) < 0.12 && dt < 1.25 && gap < 210
                val serving = run.size >= 5 && dt < 0.6 && gap < 48 && span(run[run.size - 5], last) < 9
                fun flying() = dt > 0.30 && dt <= 1.60 && run.size >= 4 && run.takeLast(8).any { span(it, last) > 30 } &&
                    landingIndex(run, true) == null
                if ((dt > 0.30 && !highArc && !serving && !flying()) || gap > speed * dt + 30 || near(last.time) != near(dot.time)) finish()
            }
            run += dot
            visible++
            landingIndex(run)?.let { finish(it) }
        }
        finish()
        pending?.let { sequences += resolved(it, if (it.serve == null) null else following) }
        return ShuttleReview(sampled, visible, sequences)
    }

    /**
     * Descente puis arrêt ou petit rebond. Si le suivi s’interrompt juste après l’impact, chercher aussi un
     * arrêt plus court et plus serré.
     */
    private fun landingIndex(run: List<ShuttleDot>, atBreak: Boolean = false): Int? {
        if (run.size < 10) return null
        val dot = run.last()
        var start = run.lastIndex
        while (start > 0 && dot.time - run[start].time < 0.25 && run[start].time - run[start - 1].time < 0.11) start--
        if (start < 3 || run.size - start < 4) return null
        if (!atBreak && (dot.time - run[start].time < 0.24 || run.size - start < 6)) return null
        for (k in start..(if (atBreak) run.size - 4 else start)) {
            var approach = k - 1
            while (approach > 0 && run[k].time - run[approach].time < 0.12) approach--
            val dt = run[k].time - run[approach].time
            if (dt < 0.09 || dt > 0.20 || (run[k].image.y - run[approach].image.y) * scale.y <= 165 * dt) continue
            val impact = (k..min(k + 3, run.lastIndex)).maxBy { run[it].image.y }
            val rest = dot.time - run[impact].time
            val brief = rest < 0.18
            if (brief && !(atBreak && rest >= 0.12)) continue
            if (!run.from(impact).all { span(it, run[impact]) < if (brief) 12 else 23 }) continue
            if (abs(dot.image.y - run[impact].image.y) * scale.y >= if (brief) 6 else 13) continue
            return impact
        }
        return null
    }

    private fun analyze(
        run: List<ShuttleDot>, landing: Int?, start: ServiceStart? = null, rested: Boolean = true, continuous: Boolean = false,
    ): Detection? {
        val end = landing ?: run.lastIndex
        if (end < 7 || run[end].time - run[0].time < 0.35) return null
        if (low != null) {
            val strokes = low.hits(run, end, rested).map { AutoStroke(run[it.index].time, it.near == near(run[it.index].time), Shot.Unknown) }
            if (strokes.isEmpty()) return null
            return Detection(AutoRally(strokes, run[end].time, Finish.Unknown), null, Finish.Unknown)
        }
        val contacts = flights?.rally(run, end, rested, start?.near, classifier)?.map { hit ->
            if (start != null && hit.index == 0) Contact(0, start.foot, 0.0, true, start.receiverOnly)
            else Contact(hit.index, hit.foot, 0.0, hit.service)
        } ?: contacts(run, end, start, rested, continuous)
        val last = contacts.lastOrNull() ?: return null
        val finish = if (landing == null) Finish.Unknown else outcome(run, last.index, end, last.near)
        val strokes = contacts.indices.map { i ->
            val time = if (i == 0 && start != null) start.time else run[contacts[i].index].time
            AutoStroke(time, contacts[i].near == near(time), name(run, contacts, i, end, time, finish))
        }
        val serve = if (start != null || reliableServe(contacts, run, landing)) strokes.first() else null
        if (contacts.size < 2 && finish == Finish.Unknown && serve == null) return null
        val tentative = if (landing != null && finish == Finish.Unknown) outcome(run, last.index, end, last.near, true) else Finish.Unknown
        return Detection(AutoRally(strokes, run[end].time, finish), serve, tentative)
    }

    /** Nom de la frappe [i], inconnu si rien ne la distingue. */
    private fun name(run: List<ShuttleDot>, contacts: List<Contact>, i: Int, end: Int, time: Double, finish: Finish): Shot {
        val hit = contacts[i]
        if (hit.service) return Shot.Serve
        val next = contacts.getOrNull(i + 1)
        val prev = contacts.getOrNull(i - 1)?.takeIf { !it.receiverOnly }
        val until = next?.index ?: end
        val flight = run[until].time - time
        val incoming = prev?.let { time - run[it.index].time }
        if (flights != null) {
            val to = next?.foot ?: flights.foot(!hit.near)
            return classifier.predict(
                flight, hit.foot, to, incoming, prev?.foot,
                receiver = next != null && next.near != hit.near, last = next == null,
                shape = flights.shape(run, hit.index, until, hit.foot, to),
                before = flights.shape(run, prev?.index ?: hit.index, hit.index, prev?.foot ?: hit.foot, hit.foot),
            )
        }
        val rise = (run[hit.index].image.y - (hit.index..until).minOf { run[it].image.y }) * scale.y
        val depth = abs(hit.foot.y - 6.7)
        if (next != null && next.near != hit.near) {
            if (rise > 160 && flight > 1.08 && abs(next.foot.y - 6.7) > 3.8) return if (depth > 4.6) Shot.Clear else Shot.Lift
            return classifier.predict(flight, hit.foot, next.foot, incoming, prev?.foot)
        }
        if (next != null || finish == Finish.Unknown) return Shot.Unknown
        // Dernier coup sans receveur. Seules les signatures franches sont classées.
        if (rise > 145 && flight > 1.05) return if (depth > 4.4) Shot.Clear else Shot.Lift
        if (depth < 2.6 && flight < 1 && rise < 95) return Shot.Net
        if (depth > 4 && rise < 80) {
            val first = run[hit.index + 1]
            val speed = span(first, run[hit.index]) / (first.time - time)
            if (flight < 0.72 || (finish == Finish.Net && speed > 1250)) return Shot.Smash
        }
        return Shot.Unknown
    }

    /** Contacts choisis un par un, en double ou sans perspective exploitable. */
    private fun contacts(run: List<ShuttleDot>, end: Int, start: ServiceStart?, rested: Boolean, continuous: Boolean): List<Contact> {
        val contacts = ArrayList<Contact>()
        if (start != null) contacts += Contact(0, start.foot, 0.0, true, start.receiverOnly)
        for (i in 1 until end) {
            val dot = run[i]
            val t = dot.time
            if (start != null && t - start.time < 0.28) continue
            var a = i - 1
            var b = i + 1
            while (a > 0 && t - run[a].time < 0.09) a--
            while (b < end && run[b].time - t < 0.09) b++
            val before = t - run[a].time
            val after = run[b].time - t
            if (before < 0.06 || before >= 0.21 || after < 0.06 || after >= 0.60) continue
            if (start != null && (a until b).any { span(run[it + 1], run[it]) > 3300 * (run[it + 1].time - run[it].time) + 30 }) continue
            val v = (dot.image - run[a].image) * scale / before
            val w = (run[b].image - dot.image) * scale / after
            val turn = (w - v).length
            val reversal = v.y > 45 && w.y < -42
            val sideways = abs(v.x - w.x) > 125 && (v.x * w.x <= 0 || abs(w.x) > 2 * abs(v.x))
            val overhead = v.y > 40 && w.y - v.y > 170 && w.y > 1.45 * v.y && (w.y - v.y > 305 || abs(w.x - v.x) > 88)
            val hidden = after >= 0.22 && t - run[0].time > 0.30 && (dot.image.y - run[b].image.y) * scale.y > 9 &&
                v.length < 50 && span(dot, run[0]) < 15
            if (after >= 0.22 && !hidden) continue
            val launch = rested && contacts.isEmpty() && i >= 3 && t - run[0].time >= 0.095 &&
                (hidden || (v.length < 60 && w.length > 80 && w.y < -12))
            if (!((reversal && turn > 155) || sideways || overhead || launch)) continue
            if (!(w.length > 75 || hidden) || t >= run[end].time - 0.15) continue
            val prior = contacts.lastOrNull()
            val competing = prior != null && t - run[prior.index].time < 0.235
            // Un premier échantillon tardif peut être suivi d’une déviation quasi immédiate. Elle ne remplace
            // pas le service déjà confirmé.
            if (competing && prior.service && start != null) continue
            val previous = if (competing) contacts.getOrNull(contacts.size - 2) else prior
            var best: Contact? = null
            for (foot in feet(t)) {
                val near = foot.y > 6.7
                val delta = (map.screen(foot) - dot.image) * scale
                val width = (map.screen(FloorPoint(6.1, foot.y)).x - map.screen(FloorPoint(0.0, foot.y)).x) * scale.x
                if (width <= 0) continue
                val height = delta.y / width
                val side = abs(delta.x) / width
                if (height !in -0.015..0.52 || side >= 0.35) continue
                if (!reversal && !sideways && !launch && (near || height < 0.23)) continue
                if (launch && (height > 0.28 || side > 0.17)) continue
                if (previous != null && near == previous.near && t - run[previous.index].time < 1.05) continue
                val penalty = if (previous != null && previous.near == near) 0.42 else 0.0
                // Deux silhouettes peuvent se superposer. À la profondeur du joueur, pénaliser les contacts hors
                // de portée.
                val section = if (continuous) camera?.section(dot.image, foot.y) else null
                val far = section != null && (abs(section.x - foot.x) > 1.6 || section.height !in 0.05..3.3)
                val strength = turn / (1 + side + abs(height - 0.22) + penalty + if (far) 1 else 0)
                if (strength > (best?.strength ?: 0.0)) best = Contact(i, foot, strength, launch)
            }
            if (best == null) continue
            if (!competing) contacts += best else if (best.strength > prior.strength) contacts[contacts.lastIndex] = best
        }
        return contacts
    }

    /**
     * Un simple premier contact ne suffit pas. Vérifier le départ à l’arrêt, la position du serveur et la
     * réception ou la chute du service.
     */
    private fun reliableServe(contacts: List<Contact>, run: List<ShuttleDot>, landing: Int?): Boolean {
        val first = contacts.firstOrNull() ?: return false
        if (!first.service || abs(first.foot.y - 6.7) < 1.65) return false
        val hit = run[first.index]
        // Du plus récent au plus ancien.
        val still = run.subList(0, first.index + 1).asReversed().head { hit.time - it.time <= 0.20 }
        val until = contacts.getOrNull(1)?.index ?: landing ?: return false
        if (still.size < 4 || hit.time - still.last().time < 0.09 || !still.all { span(it, hit) < 12 } || still.none { it.confidence >= 0.50 }) return false
        if (run[until].time - hit.time !in 0.18..3.0) return false
        if (run.subList(first.index, until + 1).none { it.confidence >= 0.50 && span(it, hit) > 26 }) return false
        return contacts.size == 1 || contacts[1].near != first.near
    }

    fun outcome(run: List<ShuttleDot>, hit: Int, end: Int, near: Boolean, withServe: Boolean = false): Finish {
        if (end <= hit + 4 || run.size <= end + 3 || run.last().time - run[end].time < (if (withServe) 0.12 else 0.18)) return Finish.Unknown
        val flight = run[end].time - run[hit].time
        if (flight < 0.18 || flight >= 3) return Finish.Unknown
        if (!(hit + 1..end).all { run[it].time - run[it - 1].time <= 0.18 }) return Finish.Unknown
        if (!run.from(end).all { span(it, run[end]) < 23 } || !(end - 3..end).all { run[it].confidence >= 0.50 }) return Finish.Unknown
        val p = map.ground(run[end].image) ?: return Finish.Unknown
        val across = (6.7 - p.y) * if (near) 1 else -1
        val edge = if (setup.doubles) 0.0 else 0.46
        val margin = minOf(p.x - edge, 6.1 - edge - p.x, min(p.y, 13.4 - p.y))
        if (abs(across) < 0.46 && p.x in 0.0..6.1) {
            // Une cassure au niveau du ruban puis une chute vers la base du filet.
            val base = map.screen(FloorPoint(p.x, 6.7))
            val width = courtWidth()
            for (i in hit + 1 until end - 2) {
                val delta = (base - run[i].image) * scale
                val incoming = (run[i].image - run[i - 1].image) * scale / (run[i].time - run[i - 1].time)
                val outgoing = (run[i + 2].image - run[i].image) * scale / (run[i + 2].time - run[i].time)
                val slower = withServe && abs(across) < 0.25 && outgoing.y > 0 && incoming.length > 260 && abs(delta.x) < width * 0.12
                if (delta.y / width in 0.15..0.29 && abs(delta.x) < width * 0.24 &&
                    (incoming.length > 430 || slower) && outgoing.length < incoming.length * 0.50
                ) return Finish.Net
            }
            return Finish.Unknown
        }
        if (across <= 0.46 || margin <= -2.0) return Finish.Unknown
        // Une chute proche de la ligne reste exploitable si le service suivant la corrobore. Sur la ligne même,
        // seule l’équipe est connue.
        val clearance = if (withServe) 0.08 else 0.22
        return if (margin < -clearance) Finish.Out else if (margin > clearance) Finish.Winner else Finish.Unknown
    }

    companion object {
        /**
         * Régression logistique sur les positions des deux joueurs au service (ShuttleSet, 36 matchs). Comparer
         * les deux hypothèses dans le repère du terrain rend le choix indépendant du côté de la caméra.
         */
        fun servicePreference(near: FloorPoint, far: FloorPoint): Double {
            val lateral = abs(far.x - 3.05) - abs(near.x - 3.05)
            val a = abs(far.y - 6.7)
            val b = abs(near.y - 6.7)
            return 6.83076 * lateral + 0.07326 * (a - b) + 0.17860 * (a * a - b * b)
        }
    }
}
