package ca.bcr.app.analyst

import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

// Portage de `ios/BCR/Analyst/LowCamera.swift`. Mesures et réglages : `ios/ANALYSTE.md`.

/** Part du trajet au sol parcourue après une part [u] du temps, avec le freinage de l’air. */
private fun along(u: Double) = (1 - exp(-1.2 * u)) / (1 - exp(-1.2))

/**
 * Vols plausibles entre deux joueurs. Caméra posée près du sol : l’échange est résolu en entier, car
 * ni la hauteur du volant ni les pieds ne disent qui frappe. Caméra haute, en simple : le même calcul
 * complète le réseau des frappes ([rally]).
 */
internal class LowCamera(
    private val camera: CourtCamera,
    private val aspect: Double,
    private val scale: FloorPoint,
    private val players: List<PlayerFrame>,
) {
    data class Hit(val index: Int, val near: Boolean, val foot: FloorPoint, val service: Boolean)

    private class Sides(val near: FloorPoint?, val far: FloorPoint?)
    private class Node(val index: Int, val turn: Double, val launch: Boolean, val sides: Sides, val reach: DoubleArray)
    private class Flight(val sign: Double, val misfit: Double)
    private class Fit(val x: Double, val h: Double, val feet: Double, val below: Double)
    private class Link(val node: Int, val side: Int)

    private fun index(time: Double) = players.firstAtOrAfter(time) { it.time }

    /** Joueur du côté demandé, au plus près de l’instant. Absent s’il est masqué trop longtemps. */
    private fun player(time: Double, near: Boolean): FloorPoint? {
        val l = index(time)
        var gap = Double.POSITIVE_INFINITY
        var best: FloorPoint? = null
        fun look(i: Int): Boolean {
            val d = abs(players[i].time - time)
            if (d > 0.7 || d >= gap) return true
            val foot = players[i].let { f -> f.feet.firstOrNull { (it.y > 6.7) == near } ?: f.approximate.firstOrNull { (it.y > 6.7) == near } }
                ?: return false
            gap = d
            best = foot
            return true
        }
        for (i in l - 1 downTo max(0, l - 4)) if (look(i)) break
        for (i in l until min(players.size, l + 4)) if (look(i)) break
        return best
    }

    /**
     * Sens d’un vol entre deux frappes, en logit (positif : parti du joueur proche), et écart au carré,
     * en mètres, à un vol plausible. Régression ajustée sur 342 vols annotés de quatre matchs.
     */
    private fun direction(run: List<ShuttleDot>, a: Int, b: Int, from: Sides, to: Sides): Flight? {
        if (b - a < 5) return null
        val begin = run[a].time
        val total = run[b].time - begin
        fun speed(i: Int, j: Int): Double {
            var length = 0.0
            for (k in i until j) length += ((run[k + 1].image - run[k].image) * FloorPoint(1.0, 1 / aspect)).length
            return length / (run[j].time - run[i].time)
        }
        val third = (b - a) / 3
        // Un volant qui s’éloigne ralentit beaucoup plus dans l’image qu’un volant qui arrive.
        val pace = ln((speed(a, a + third) + 0.02) / (speed(b - third, b) + 0.02))
        fun fit(near: Boolean): Fit? {
            val p = if (near) from.near else from.far
            val q = if (near) to.far else to.near
            val ya = p?.y ?: if (near) NearDepth else FarDepth
            val yb = q?.y ?: if (near) FarDepth else NearDepth
            val s = camera.section(run[a].image, ya) ?: return null
            val e = camera.section(run[b].image, yb) ?: return null
            var dx = 0.0
            var dh = 0.0
            var low = min(s.height, e.height)
            var n = 0
            for (i in a..b step max(1, (b - a) / 12)) {
                val u = (run[i].time - begin) / total
                val way = along(u)
                val c = camera.section(run[i].image, ya + (yb - ya) * way) ?: return null
                val x = c.x - (s.x + (e.x - s.x) * way)
                val h = c.height - (s.height + (e.height - s.height) * u + 4 * total * total * u * (1 - u))
                dx += x * x
                dh += h * h
                low = min(low, c.height)
                n++
            }
            val feet = (p?.let { abs(s.x - it.x) } ?: 0.9) + (q?.let { abs(e.x - it.x) } ?: 0.9)
            return Fit(sqrt(dx / n), sqrt(dh / n), feet, max(0.0, -low))
        }
        val away = fit(true) ?: return null
        val back = fit(false) ?: return null
        fun clip(v: Double, limit: Double) = max(-limit, min(limit, v))
        val sign = -0.31 + 0.162 * clip(pace, 3.0) +
            2.134 * clip(ln((back.x + 0.1) / (away.x + 0.1)), 3.0) +
            0.652 * clip(ln((back.h + 0.1) / (away.h + 0.1)), 3.0) +
            1.807 * clip(back.feet - away.feet, 3.0) +
            1.278 * clip(back.below - away.below, 2.0)
        val best = if (sign > 0) away else back
        return Flight(sign, best.x * best.x + best.h * best.h / (1 + total * total))
    }

    private fun nodes(run: List<ShuttleDot>, end: Int, rested: Boolean, least: Double = 155.0, exit: Double = 75.0): ArrayList<Node> {
        val nodes = ArrayList<Node>()
        for (i in 1 until end) {
            val dot = run[i]
            val t = dot.time
            var a = i - 1
            var b = i + 1
            while (a > 0 && t - run[a].time < 0.09) a--
            while (b < end && run[b].time - t < 0.09) b++
            val before = t - run[a].time
            val after = run[b].time - t
            if (before < 0.06 || before >= 0.21 || after < 0.06 || after >= 0.60) continue
            val v = (dot.image - run[a].image) * scale / before
            val w = (run[b].image - dot.image) * scale / after
            val turn = (w - v).length
            val hidden = after >= 0.22 && t - run[0].time > 0.30 &&
                (dot.image.y - run[b].image.y) * scale.y > 9 && v.length < 50 &&
                ((dot.image - run[0].image) * scale).length < 15
            if (after >= 0.22 && !hidden) continue
            val launch = rested && i >= 3 && t - run[0].time >= 0.095 &&
                (hidden || (v.length < 60 && w.length > 80 && w.y < -12))
            if (!(turn > least || launch) || !(w.length > exit || hidden) || t >= run[end].time - 0.15) continue
            val sides = Sides(player(t, true), player(t, false))
            fun reach(foot: FloorPoint?, depth: Double): Double {
                val s = camera.section(dot.image, foot?.y ?: depth) ?: return 9.0
                val x = foot?.let { max(0.0, abs(s.x - it.x) - 1.3) } ?: 0.4
                val h = maxOf(0.0, -s.height, s.height - 3.2) / 0.4
                return min(9.0, 4 * x * x + h * h)
            }
            val node = Node(i, turn, launch, sides, doubleArrayOf(reach(sides.near, NearDepth), reach(sides.far, FarDepth)))
            // Ne garder que la cassure la plus nette dans son voisinage.
            val last = nodes.lastOrNull()
            if (last != null && t - run[last.index].time < 0.10) {
                if (turn > last.turn || (launch && !last.launch)) nodes[nodes.lastIndex] = node
            } else {
                nodes += node
            }
        }
        return nodes
    }

    /**
     * Meilleure suite de frappes du passage. L’alternance reste un indice : deux frappes de suite du même
     * joueur sont permises, avec un coût, si celle du milieu est perdue.
     */
    fun hits(run: List<ShuttleDot>, end: Int, rested: Boolean): List<Hit> {
        if (end <= 1) return emptyList()
        val nodes = nodes(run, end, rested)
        val score = ArrayList<DoubleArray>()
        val from = ArrayList<Array<Link>>()
        for (j in nodes.indices) {
            val best = doubleArrayOf(0.0, 0.0)
            val back = arrayOf(Link(-1, 0), Link(-1, 0))
            // Après un repos, la place du joueur proche désigne le serveur probable.
            val t = run[nodes[j].index].time
            if (rested && t - run[0].time < 1.5) {
                if (confirmsServe(true, t)) best[1] = -3.0 else if (confirmsServe(false, t)) best[0] = -3.0
            }
            for (i in j - 1 downTo 0) {
                val dt = t - run[nodes[i].index].time
                if (dt < 0.3) continue
                if (dt > 6) break
                val flight = if (dt < 2.8) direction(run, nodes[i].index, nodes[j].index, nodes[i].sides, nodes[j].sides) else null
                for (side in 0..1) for (prior in 0..1) {
                    var cost = if (dt < 1) 8.0 else 4.0
                    if (side != prior) cost = flight?.let { cost(it, prior == 0) + 0.5 * min(4.0, it.misfit) } ?: 3.0
                    if (nodes[j].launch) cost += 0.5
                    val total = score[i][prior] - cost
                    if (total > best[side]) {
                        best[side] = total
                        back[side] = Link(i, prior)
                    }
                }
            }
            val gain = 1.5 + min(3.0, nodes[j].turn * 0.004)
            score += DoubleArray(2) { best[it] + gain - nodes[j].reach[it] }
            from += back
        }
        return path(nodes, score, from, 0.0)
    }

    /** Remonte la suite de meilleure note, si elle dépasse [floor]. */
    private fun path(nodes: List<Node>, score: List<DoubleArray>, from: List<Array<Link>>, floor: Double): List<Hit> {
        var node = -1
        var side = 0
        var top = floor
        for (j in nodes.indices) for (s in 0..1) if (score[j][s] > top) {
            top = score[j][s]
            node = j
            side = s
        }
        val result = ArrayList<Hit>()
        while (node >= 0) {
            val n = nodes[node]
            val prior = from[node][side]
            val near = side == 0
            result += Hit(n.index, near, (if (near) n.sides.near else n.sides.far) ?: foot(near), prior.node < 0 && n.launch)
            node = prior.node
            side = prior.side
        }
        return result.asReversed()
    }

    /** Place habituelle d’un joueur dont on ne voit pas la frappe. */
    fun foot(near: Boolean) = FloorPoint(3.05, if (near) NearDepth else FarDepth)

    /**
     * Description d’une cassure pour le réseau. Les vitesses latérales sont retournées dans le sens de la
     * cassure : une frappe vers la gauche et son reflet donnent la même entrée.
     */
    private fun features(run: List<ShuttleDot>, end: Int, nodes: List<Node>, j: Int): DoubleArray {
        val n = nodes[j]
        val dot = run[n.index]
        val t = dot.time
        fun squash(v: Double) = (if (v < 0) -1 else 1) * ln(1 + abs(v) / 60)
        val f = ArrayList<Double>(56)
        f += if (n.launch) 1.0 else 0.0
        f += dot.confidence
        f += dot.image.y
        for (window in Windows) {
            var a = n.index
            var b = n.index
            while (a > 0 && t - run[a].time < window) a--
            while (b < end && run[b].time - t < window) b++
            val before = t - run[a].time
            val after = run[b].time - t
            val v = if (before > 0) (dot.image - run[a].image) * scale / before else FloorPoint.Zero
            val w = if (after > 0) (run[b].image - dot.image) * scale / after else FloorPoint.Zero
            val flip = if (w.x - v.x < 0) -1.0 else 1.0
            val sv = v.length
            val sw = w.length
            f += squash(v.x) * flip
            f += squash(v.y)
            f += squash(w.x) * flip
            f += squash(w.y)
            f += ln(1 + (w - v).length / 60)
            f += (v dot w) / (sv * sw + 100)
            f += ln((sw + 60) / (sv + 60))
            f += min(before, 1.0)
            f += min(after, 1.0)
        }
        for (near in listOf(true, false)) {
            val foot = if (near) n.sides.near else n.sides.far
            val y = foot?.y ?: if (near) NearDepth else FarDepth
            val s = camera.section(dot.image, y)
            val x = s?.let { abs(it.x - (foot?.x ?: 3.05)) } ?: 9.0
            val h = s?.height ?: 9.0
            f += if (foot == null) 0.0 else 1.0
            f += min(x, 4.0)
            f += min(max(h, -2.0), 6.0)
            f += max(0.0, x - 1.3)
            f += max(0.0, -h)
            f += max(0.0, min(h, 8.0) - 3)
            f += abs(y - 6.7)
        }
        // Une cassure isolée est plus sûre que la voisine d’une cassure plus nette.
        val rival = nodes.indices.filter { it != j && abs(run[nodes[it].index].time - t) < 0.35 }.maxOfOrNull { nodes[it].turn } ?: 0.0
        f += if (j > 0) min(2.0, t - run[nodes[j - 1].index].time) else 2.0
        f += if (j + 1 < nodes.size) min(2.0, run[nodes[j + 1].index].time - t) else 2.0
        f += ln((n.turn + 60) / (rival + 60))
        return f.toDoubleArray()
    }

    /**
     * Vol entre deux frappes, en mètres entre les deux joueurs : hauteurs à 0, 10, 25, 50, 75 et 100 % du
     * temps, sommet, montées et vitesses au départ et à l’arrivée, écart latéral, trous.
     */
    fun shape(run: List<ShuttleDot>, a: Int, b: Int, p: FloorPoint, q: FloorPoint): DoubleArray {
        if (b <= a) return DoubleArray(17)
        val begin = run[a].time
        val total = max(0.01, run[b].time - begin)
        fun at(i: Int) = camera.section(run[i].image, p.y + (q.y - p.y) * along((run[i].time - begin) / total))
            ?: CourtCamera.Section(3.05, 1.5)
        fun closest(t: Double) = (a..b).minBy { abs(run[it].time - t) }
        fun speed(i: Int, j: Int, depth: Double): Double {
            val u = camera.section(run[i].image, depth) ?: return 0.0
            val v = camera.section(run[j].image, depth) ?: return 0.0
            return (FloorPoint(u.x - v.x, u.height - v.height).length / max(0.03, abs(run[i].time - run[j].time))).coerceIn(0.0, 80.0)
        }
        val f = ArrayList<Double>(17)
        for (part in Moments) f += at(closest(begin + part * total)).height.coerceIn(-2.0, 9.0)
        f += (a..b).maxOf { at(it).height }.coerceIn(-2.0, 10.0)
        val first = at(a)
        val last = at(b)
        for (window in listOf(0.1, 0.2)) {
            val i = closest(begin + window)
            val j = closest(begin + total - window)
            f += ((at(i).height - first.height) / max(0.03, run[i].time - begin)).coerceIn(-40.0, 40.0)
            f += ((last.height - at(j).height) / max(0.03, run[b].time - run[j].time)).coerceIn(-40.0, 40.0)
            f += speed(a, i, p.y)
            f += speed(j, b, q.y)
        }
        f += abs((last.x - first.x).coerceIn(-7.0, 7.0))
        f += (a until b).count { run[it + 1].time - run[it].time > 0.11 }.toDouble()
        return f.toDoubleArray()
    }

    /**
     * Caméra haute : meilleure suite de frappes de l’échange. Le réseau note chaque cassure, les vols entre
     * deux frappes départagent les joueurs. Avec un service reconnu ([server] : serveur proche), l’échange
     * part de lui. Un coup perdu n’inverse pas les suivants.
     */
    fun rally(run: List<ShuttleDot>, end: Int, rested: Boolean, server: Boolean?, net: StrokeClassifier): List<Hit> {
        if (end <= 1) return emptyList()
        val nodes = nodes(run, end, rested, 70.0, 40.0)
        if (server != null) {
            nodes.removeAll { run[it.index].time - run[0].time < 0.28 }
            nodes.add(0, Node(0, 0.0, true, Sides(player(run[0].time, true), player(run[0].time, false)), DoubleArray(2)))
        }
        val score = ArrayList<DoubleArray>()
        val from = ArrayList<Array<Link>>()
        for (j in nodes.indices) {
            val t = run[nodes[j].index].time
            val open = if (server == null || j == 0) 0.0 else -60.0
            val gain = doubleArrayOf(0.0, 0.0)
            val best = doubleArrayOf(open, open)
            val back = arrayOf(Link(-1, 0), Link(-1, 0))
            if (j == 0 && server != null) {
                gain[if (server) 1 else 0] = -40.0
            } else {
                val odds = net.contact(features(run, end, nodes, j))
                gain[0] = odds.near + Boldness
                gain[1] = odds.far + Boldness
            }
            for (i in j - 1 downTo 0) {
                val dt = t - run[nodes[i].index].time
                if (dt < 0.28) continue
                if (dt > 6) break
                val flight = if (dt <= 2.8) direction(run, nodes[i].index, nodes[j].index, nodes[i].sides, nodes[j].sides) else null
                for (side in 0..1) for (prior in 0..1) {
                    val cost = if (side == prior) {
                        if (dt < 1) 5.0 else 2.5
                    } else {
                        flight?.let { 0.5 * cost(it, prior == 0) + 0.3 * min(4.0, it.misfit) } ?: 1.0
                    }
                    if (score[i][prior] - cost > best[side]) {
                        best[side] = score[i][prior] - cost
                        back[side] = Link(i, prior)
                    }
                }
            }
            score += DoubleArray(2) { best[it] + gain[it] }
            from += back
        }
        return path(nodes, score, from, if (server == null) 0.0 else Double.NEGATIVE_INFINITY)
    }

    /**
     * Le règlement place le serveur près de la ligne centrale et le receveur à l’écart. Le joueur proche,
     * toujours visible, suffit donc à confirmer ou à écarter le serveur.
     */
    fun confirmsServe(server: Boolean, time: Double): Boolean {
        val feet = players.from(index(time - 1)).asSequence().takeWhile { it.time <= time + 0.1 }
            .mapNotNull { frame -> frame.feet.firstOrNull { it.y > 6.7 } }.toList()
        if (feet.size < 2) return false
        fun median(v: List<Double>) = v.sorted()[v.size / 2]
        if (median(feet.map { it.y }) !in 7.5..9.3) return false
        val offset = abs(median(feet.map { it.x }) - 3.05)
        return if (server) offset < 0.55 else offset > 0.65
    }

    companion object {
        /** En dessous, le terrain est trop écrasé pour mesurer une profondeur. */
        const val Height = 3.0

        /** Étirement vertical maximal par rapport à l’image. */
        const val Stretch = 1.6

        /** Saut maximal entre deux images. Un smash du joueur proche passe tout près de l’objectif. */
        const val Speed = 9000.0

        /** Équilibre entre coups oubliés et coups en trop. */
        private const val Boldness = 2.0
        private const val NearDepth = 10.0
        private const val FarDepth = 3.2
        private val Windows = doubleArrayOf(0.06, 0.09, 0.2, 0.4)
        private val Moments = doubleArrayOf(0.0, 0.1, 0.25, 0.5, 0.75, 1.0)

        /** Vrai si les coins décrivent une prise de vue trop basse pour les coups et les distances. */
        fun applies(corners: List<FloorPoint>, aspect: Double): Boolean =
            CourtMap.of(corners)?.let { CourtCamera.of(it, aspect) }?.isLow == true

        /** Coût d’un vol parti du côté indiqué. */
        private fun cost(flight: Flight, near: Boolean): Double =
            min(8.0, ln(1 + exp(if (near) -flight.sign else flight.sign)))
    }
}
