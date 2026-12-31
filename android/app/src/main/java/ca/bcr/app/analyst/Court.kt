package ca.bcr.app.analyst

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// Portage de `ios/BCR/Analyst/CourtAnalysis.swift`. Les deux fichiers doivent rendre les mêmes valeurs.

/** Point de l’image normalisé depuis le haut gauche, ou position au sol en mètres. */
internal data class FloorPoint(val x: Double, val y: Double) {
    operator fun plus(o: FloorPoint) = FloorPoint(x + o.x, y + o.y)
    operator fun minus(o: FloorPoint) = FloorPoint(x - o.x, y - o.y)
    operator fun times(o: FloorPoint) = FloorPoint(x * o.x, y * o.y)
    operator fun div(o: FloorPoint) = FloorPoint(x / o.x, y / o.y)
    operator fun times(k: Double) = FloorPoint(x * k, y * k)
    operator fun div(k: Double) = FloorPoint(x / k, y / k)
    infix fun dot(o: FloorPoint) = x * o.x + y * o.y
    val length: Double get() = hypot(x, y)
    fun distance(o: FloorPoint) = hypot(x - o.x, y - o.y)

    companion object {
        val Zero = FloorPoint(0.0, 0.0)
    }
}

internal data class Vec3(val x: Double, val y: Double, val z: Double) {
    constructor(p: FloorPoint, z: Double) : this(p.x, p.y, z)

    operator fun plus(o: Vec3) = Vec3(x + o.x, y + o.y, z + o.z)
    operator fun times(k: Double) = Vec3(x * k, y * k, z * k)
    operator fun div(k: Double) = Vec3(x / k, y / k, z / k)
    infix fun dot(o: Vec3) = x * o.x + y * o.y + z * o.z
    infix fun cross(o: Vec3) = Vec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x)
    val length: Double get() = sqrt(this dot this)
}

/** Matrice 3 × 3 rangée par colonnes. */
internal data class Mat3(val a: Vec3, val b: Vec3, val c: Vec3) {
    operator fun times(v: Vec3) = a * v.x + b * v.y + c * v.z
    operator fun times(m: Mat3) = Mat3(this * m.a, this * m.b, this * m.c)
    val determinant: Double get() = a dot (b cross c)
    val inverse: Mat3
        get() {
            val d = determinant
            val u = (b cross c) / d
            val v = (c cross a) / d
            val w = (a cross b) / d
            return Mat3(Vec3(u.x, v.x, w.x), Vec3(u.y, v.y, w.y), Vec3(u.z, v.z, w.z))
        }

    /** Déplace un point de l’image. */
    fun move(p: FloorPoint): FloorPoint = (this * Vec3(p, 1.0)).let { FloorPoint(it.x / it.z, it.y / it.z) }

    companion object {
        val Identity = Mat3(Vec3(1.0, 0.0, 0.0), Vec3(0.0, 1.0, 0.0), Vec3(0.0, 0.0, 1.0))
    }
}

/** Passage de l’image au sol. Coins extérieurs du double, sens horaire depuis le fond à gauche. */
internal class CourtMap private constructor(val inverse: Mat3) {
    /** Du terrain ramené au carré unité vers l’image. */
    val projection: Mat3 = inverse.inverse

    fun floor(p: FloorPoint): FloorPoint? {
        val h = inverse * Vec3(p, 1.0)
        if (h.z <= 0.00001) return null
        val point = FloorPoint(h.x * 6.1 / h.z, h.y * 13.4 / h.z)
        return point.takeIf { it.x in -0.5..6.6 && it.y in -0.5..13.9 }
    }

    /** Même calcul sans limite de terrain, pour un volant sorti. Nul derrière la caméra. */
    fun ground(p: FloorPoint): FloorPoint? {
        val h = inverse * Vec3(p, 1.0)
        return if (h.z > 0.0001) FloorPoint(h.x * 6.1 / h.z, h.y * 13.4 / h.z) else null
    }

    /** Position au sol replacée dans l’image. */
    fun screen(p: FloorPoint): FloorPoint = projection.move(FloorPoint(p.x / 6.1, p.y / 13.4))

    companion object {
        val Initial = listOf(FloorPoint(0.35, 0.35), FloorPoint(0.65, 0.35), FloorPoint(0.8, 0.9), FloorPoint(0.2, 0.9))

        /** Un coin coupé par le bord de l’image se place dans la marge autour d’elle. */
        private val Reach = -0.5..1.5

        /** Nul si les quatre coins ne dessinent pas un terrain vu de derrière. */
        fun of(p: List<FloorPoint>): CourtMap? {
            if (p.size != 4 || !p.all { it.x in Reach && it.y in Reach }) return null
            if (p[1].x - p[0].x <= 0.06 || p[2].x - p[3].x <= 0.09) return null
            if (p[3].y - p[0].y <= 0.1 || p[2].y - p[1].y <= 0.1) return null
            for (i in p.indices) {
                val a = p[(i + 1) % 4] - p[i]
                val b = p[(i + 2) % 4] - p[(i + 1) % 4]
                if (a.x * b.y - a.y * b.x <= 0.008) return null
            }
            val u = p[1] - p[2]
            val v = p[3] - p[2]
            val s = p[0] - p[1] + p[2] - p[3]
            val det = u.x * v.y - v.x * u.y
            val dx = (v.y * s.x - v.x * s.y) / det
            val dy = (u.x * s.y - u.y * s.x) / det
            val m = Mat3(
                Vec3(p[1] * (1 + dx) - p[0], dx),
                Vec3(p[3] * (1 + dy) - p[0], dy),
                Vec3(p[0], 1.0),
            )
            // `!(… > …)` écarte aussi une valeur non numérique.
            if (!(abs(m.determinant) > 0.0001)) return null
            return CourtMap(m.inverse)
        }

        /** Axe horizontal du joueur face au filet. Profondeur comptée depuis le filet. */
        fun half(p: FloorPoint, near: Boolean): FloorPoint? {
            if (if (near) p.y <= 6.7 else p.y >= 6.7) return null
            return FloorPoint(if (near) p.x else 6.1 - p.x, abs(p.y - 6.7))
        }
    }
}

/**
 * Sténopé à pixels carrés, centre optique au milieu de l’image. La hauteur estimée n’est valable
 * que dans le plan de profondeur demandé.
 */
internal class CourtCamera private constructor(private val ground: Mat3, private val vertical: Vec3) {
    data class Section(val x: Double, val height: Double)

    /** Hauteur de l’objectif au-dessus du sol, en mètres. */
    val height: Double get() = -(Mat3(ground.a, vertical, ground.b).inverse * ground.c).y
    val isLow: Boolean get() = height.let { it >= 0.2 && it < LowCamera.Height }

    /** Intersection du rayon de visée et du plan vertical à la profondeur demandée. */
    fun section(image: FloorPoint, depth: Double): Section? {
        val plane = Mat3(ground.a, vertical, ground.c + ground.b * depth)
        if (!(abs(plane.determinant) > 1e-10)) return null
        val h = plane.inverse * Vec3(image, 1.0)
        return if (h.z > 0.00001) Section(h.x / h.z, h.y / h.z) else null
    }

    companion object {
        /** [tolerance] : écart admis entre les axes du terrain et un angle droit, dû aux coins placés à la main. */
        fun of(map: CourtMap, aspect: Double, tolerance: Double = 0.12): CourtCamera? {
            if (!aspect.isFinite() || aspect <= 0) return null
            fun centered(v: Vec3) = FloorPoint((v.x - 0.5 * v.z) * aspect, v.y - 0.5 * v.z)
            val x = map.projection.a / 6.1
            val y = map.projection.b / 13.4
            val denominator = y.z * y.z - x.z * x.z
            if (!(abs(denominator) > 1e-10)) return null
            val f2 = (centered(x).let { it dot it } - centered(y).let { it dot it }) / denominator
            if (f2 !in 0.04..100.0) return null
            val f = sqrt(f2)
            val a = Vec3(centered(x), x.z * f)
            val b = Vec3(centered(y), y.z * f)
            val length = a.length
            if (!(length > 0) || !(abs(a dot b) < tolerance * length * length)) return null
            val up = (b cross a).let { it / it.length } * length
            val z = up.z / f
            return CourtCamera(Mat3(x, y, map.projection.c), Vec3(up.x / aspect + 0.5 * z, up.y + 0.5 * z, z))
        }
    }
}

/** Filtre 1€, remis à zéro après une perte de suivi. */
private class EuroFilter(var position: FloorPoint) {
    private var velocity = FloorPoint.Zero

    fun update(p: FloorPoint, dt: Double): FloorPoint {
        fun alpha(cutoff: Double) = (2 * PI * dt * cutoff).let { it / (1 + it) }
        velocity += ((p - position) / dt - velocity) * alpha(1.0)
        position += (p - position) * alpha(0.8 + 0.4 * velocity.length)
        return position
    }
}

/** Deux groupes de vitesse. Tirage à graine fixe : la même vidéo rend toujours la même analyse. */
internal object PaceGroups {
    fun threshold(speeds: List<Double>): Double? {
        if (speeds.size < 8) return null
        var low = speeds[speeds.size / 2]
        val weights = speeds.map { (it - low) * (it - low) }
        val sum = weights.sum()
        if (!(sum > 0.0001)) return null
        var target = sum * 0.61803398875
        val index = weights.indexOfFirst { target -= it; target < 0 }
        if (index < 0) return null
        var high = speeds[index]
        if (low > high) low = high.also { high = low }
        for (round in 0 until 32) {
            var a = 0.0
            var b = 0.0
            var n = 0
            for (value in speeds) if (value <= (low + high) / 2) { a += value; n++ } else b += value
            if (n == 0 || n == speeds.size) return null
            val x = a / n
            val y = b / (speeds.size - n)
            val shift = abs(x - low) + abs(y - high)
            low = x
            high = y
            if (shift < 0.001) break
        }
        return if (high - low >= 0.6 && high >= 1.2) (low + high) / 2 else null
    }
}

@Serializable
internal data class Movement(
    val seconds: Double = 0.0,
    val distance: Double = 0.0,
    val lateral: Double = 0.0,
    val depth: Double = 0.0,
    /** Temps passé dans neuf zones, du filet au fond, face au filet. */
    val zones: List<Double> = List(9) { 0.0 },
    val peak: Double = 0.0,
    val peakTime: Double = 0.0,
    val fastShare: Double? = null,
    val fastRuns: Int = 0,
    val recoveries: List<Double> = emptyList(),
    val widestTime: Double = 0.0,
    val reach: Double = 0.0,
    val netVisits: Int = 0,
    val rearVisits: Int = 0,
    val parallel: Double = 0.0,
    val spacing: Double = 0.0,
    val firstDistance: Double = 0.0,
    val firstTime: Double = 0.0,
) {
    val speed: Double get() = distance / max(seconds, 0.001)
    val medianReturn: Double?
        get() {
            if (recoveries.isEmpty()) return null
            val values = recoveries.sorted()
            return (values[values.size / 2] + values[(values.size - 1) / 2]) / 2
        }

    fun reliable(duration: Double): Boolean =
        distance >= 0.65 && seconds >= min(5.0, duration * 0.6) && seconds >= max(1.5, duration * 0.25)
}

internal class MovementTracker(private val doubles: Boolean, private val duration: Double) {
    private class Segment(val start: Double, val dt: Double, val speed: Double)

    private var last = emptyList<FloorPoint>()
    private var filters = emptyList<EuroFilter>()
    private var time = -1.0
    private var excursion: Double? = null
    private var band: Int? = null
    private val segments = ArrayList<Segment>()

    private var seconds = 0.0
    private var distance = 0.0
    private var lateral = 0.0
    private var depth = 0.0
    private val zones = DoubleArray(9)
    private val recoveries = ArrayList<Double>()
    private var widestTime = 0.0
    private var reach = 0.0
    private var netVisits = 0
    private var rearVisits = 0
    private var parallel = 0.0
    private var spacing = 0.0
    private var firstDistance = 0.0
    private var firstTime = 0.0

    fun reset() {
        time = -1.0
        last = emptyList()
        excursion = null
        band = null
    }

    fun observe(points: List<FloorPoint>, t: Double) {
        if (points.size != if (doubles) 2 else 1) return reset()
        var p = points
        // Appariement de moindre déplacement. Aucune attribution individuelle en double.
        if (doubles && last.size == 2 &&
            last[0].distance(p[1]) + last[1].distance(p[0]) < last[0].distance(p[0]) + last[1].distance(p[1])
        ) p = listOf(p[1], p[0])
        val dt = t - time
        if (time >= 0 && dt > 0 && dt <= 0.55 && p.indices.all { it >= last.size || p[it].distance(last[it]) <= dt * 12 }) {
            step(p, t, dt)
        } else {
            reset()
            filters = p.map(::EuroFilter)
        }
        last = p
        time = t
    }

    private fun step(p: List<FloorPoint>, t: Double, dt: Double) {
        var metres = 0.0
        val current = p.mapIndexed { i, point ->
            val before = filters[i].position
            val now = filters[i].update(point, dt)
            val delta = now - before
            if (delta.length >= 0.08) {
                metres += delta.length
                lateral += abs(delta.x)
                depth += abs(delta.y)
            }
            val column = (now.x / 6.1 * 3).toInt().coerceIn(0, 2)
            val row = (now.y / 6.7 * 3).toInt().coerceIn(0, 2)
            zones[row * 3 + column] += dt / p.size
            now
        }
        seconds += dt
        distance += metres
        segments += Segment(time, dt, metres / dt / p.size)
        if (t <= duration / 2) {
            firstDistance += metres
            firstTime += dt
        }
        if (doubles) {
            val gap = current[0] - current[1]
            spacing += gap.length * dt
            if (abs(gap.x) >= abs(gap.y)) parallel += dt
            return
        }
        val q = current[0]
        val radius = q.distance(FloorPoint(3.05, 3.35))
        if (radius > reach) {
            reach = radius
            widestTime = t
        }
        if (radius >= 2 && excursion == null) excursion = t
        if (radius <= 1) excursion?.let {
            recoveries += t - it
            excursion = null
        }
        val next = if (q.y < 1.98) 0 else if (q.y >= 4.5) 2 else 1
        if (band != null && next != band) {
            if (next == 0) netVisits++
            if (next == 2) rearVisits++
        }
        band = next
    }

    fun finish(): Movement {
        val threshold = PaceGroups.threshold(segments.map { it.speed })
        var fast = 0.0
        var runs = 0
        var peak = 0.0
        var peakTime = 0.0
        var run = 0.0
        var end = -1.0
        val window = ArrayDeque<Segment>()
        for (s in segments) {
            if (abs(s.start - end) > 0.001) {
                window.clear()
                run = 0.0
            }
            end = s.start + s.dt
            window += s
            while (window.size > 1 && end - window[1].start >= 1) window.removeFirst()
            val span = end - window[0].start
            if (span >= 0.95) {
                val speed = window.sumOf { it.dt * it.speed } / span
                if (speed > peak) {
                    peak = speed
                    peakTime = window[0].start
                }
            }
            if (threshold != null && s.speed > threshold) {
                if (run < 0.5 && run + s.dt >= 0.5) runs++
                fast += s.dt
                run += s.dt
            } else {
                run = 0.0
            }
        }
        return Movement(
            seconds, distance, lateral, depth, zones.toList(), peak, peakTime,
            if (threshold != null) fast / seconds else null, runs, recoveries.toList(), widestTime, reach,
            netVisits, rearVisits, parallel, spacing, firstDistance, firstTime,
        )
    }
}

@Serializable
internal enum class Shot {
    @SerialName("unknown") Unknown,
    @SerialName("serve") Serve,
    @SerialName("smash") Smash,
    @SerialName("clear") Clear,
    @SerialName("drop") Drop,
    @SerialName("drive") Drive,
    @SerialName("net") Net,
    @SerialName("lift") Lift,
    @SerialName("block") Block,
}

/** Réglages vérifiés par la personne avant l’analyse. */
internal data class AnalystSetup(
    val corners: List<FloorPoint> = CourtMap.Initial,
    val near: Boolean = true,
    val doubles: Boolean = false,
    /** Instants des changements de côté. */
    val changes: List<Double> = emptyList(),
    /** Instant de l’image sur laquelle les coins ont été placés. */
    val reference: Double = 0.0,
) {
    fun isNear(time: Double): Boolean = if (changes.count { it <= time } % 2 == 0) near else !near
}
