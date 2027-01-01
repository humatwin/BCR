package ca.bcr.app.analyst

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/** Image en niveaux de gris, de 0 à 255, rangée par lignes depuis le haut gauche. */
internal class Gray(val width: Int, val height: Int, val data: FloatArray)

/**
 * Portage de `ios/BCR/Analyst/CameraMotion.swift`.
 *
 * Recale chaque image sur celle où le terrain a été repéré. Alignement direct (Lucas-Kanade inverse,
 * Baker et Matthews 2004) sur des points contrastés, avec poids robustes : les joueurs et le volant
 * sont écartés comme valeurs aberrantes. Une caméra fixe garde la matrice identité et la lecture d’origine.
 */
internal class CameraMotion {
    /** Points contrastés d’un niveau. [steepest] : 8 dérivées par point. */
    private class Level(val width: Int, val height: Int, val x: DoubleArray, val y: DoubleArray, val values: DoubleArray, val steepest: DoubleArray) {
        val count get() = values.size
    }

    private class Fit(val warp: Mat3, val score: Double)

    private var levels: List<Level> = emptyList()
    private var height = 216

    /** Référence vers image courante, en pixels du niveau le plus fin. */
    private var warp = Mat3.Identity
    private var held = Mat3.Identity
    private var steady = 0
    private var count = 0

    /** Accord habituel de cette vidéo, moyenne glissante. */
    private var usual = 1.0

    /** Image courante vers référence, coordonnées normalisées depuis le haut gauche. */
    var correction = Mat3.Identity
        private set
    var moved = false
        private set
    var lost = false
        private set

    /** Vrai quand la prochaine image doit être lue. Caméra immobile : une image sur huit suffit. */
    val due: Boolean get() = levels.isNotEmpty() && (steady < 32 || lost || (count + 1) % 8 == 0)

    fun start(image: Gray) {
        height = image.height
        levels = pyramid(contrast(image)).map(::level)
        rewind()
    }

    /** Renonce au recalage : toutes les images sont lues telles quelles. */
    fun stop() {
        levels = emptyList()
        rewind()
    }

    /** Repart de l’image de réglage, par exemple avant de relire la vidéo depuis le début. */
    fun rewind() {
        warp = Mat3.Identity
        held = warp
        correction = warp
        moved = false
        lost = false
        steady = 0
        count = 0
        usual = 1.0
    }

    /** Faux si l’image ne montre pas la même scène (coupure, passage devant l’objectif). [image] n’est lue que si [due]. */
    fun update(image: () -> Gray): Boolean {
        if (levels.isEmpty()) return true
        val read = due
        count++
        if (!read) return true
        val planes = pyramid(contrast(image()))
        var fit = align(planes, warp, if (lost) 0 else 1)
        // Une vidéo peu contrastée a toujours un accord modeste : seule une chute signale un saut.
        if (fit.score < min(0.55, 0.75 * usual)) {
            for (start in coarse(planes[0])) {
                val next = align(planes, start, 0)
                if (next.score > fit.score) fit = next
                if (fit.score > 0.7) break
            }
        }
        // Après un saut, continuer tant que l’accord avec l’image de réglage progresse.
        for (i in 0 until 4) {
            if (fit.score < 0.30 || fit.score >= 0.95 || fit.score >= 0.97 * usual) break
            val next = align(planes, fit.warp, 1)
            if (next.score <= fit.score + 0.005) break
            fit = next
        }
        // Mesuré : autre scène au plus 0,20, même plan de club compressé au moins 0,37.
        lost = fit.score < 0.30
        if (lost) return false
        usual += 0.1 * (fit.score - usual)
        // Un grand joueur qui traverse un plan fixe ne doit pas simuler un mouvement : la position
        // déjà retenue l’emporte à qualité égale.
        val level = levels.last()
        val fine = planes.last()
        val limit = spread(level, fine, fit.warp) * 1.25 + 0.5
        warp = when {
            spread(level, fine, Mat3.Identity) <= limit -> Mat3.Identity
            spread(level, fine, held) <= limit -> held
            else -> fit.warp
        }
        held = warp
        val n = scale(Width.toDouble(), height.toDouble())
        val next = n.inverse * warp.inverse * n
        // Sous un demi-pixel en 1280, garder la correction en place.
        if (shift(next, correction) > 0.0006) {
            correction = next / next.c.z
            steady = 0
        } else {
            steady++
        }
        moved = shift(correction, Mat3.Identity) > 0.0016
        if (!moved) correction = Mat3.Identity
        return true
    }

    private fun shift(a: Mat3, b: Mat3) = Probes.maxOf { a.move(it).distance(b.move(it)) }

    private fun align(planes: List<Gray>, start: Mat3, first: Int): Fit {
        val failed = Fit(start, 0.0)
        var current = start
        var score = 0.0
        for (l in first until levels.size) {
            val level = levels[l]
            val plane = planes[l]
            val w = level.width
            val h = level.height
            if (level.count < 60) continue
            val toLevel = scale(w.toDouble() / Width, w.toDouble() / Width)
            var m = toLevel * current * toLevel.inverse
            val center = rows(w.toDouble(), 0.0, w / 2.0, 0.0, w.toDouble(), h / 2.0, 0.0, 0.0, 1.0)
            val uncenter = center.inverse
            val residual = DoubleArray(level.count)
            val inside = BooleanArray(level.count)
            var sigma = 20.0
            for (round in 0 until if (l == levels.lastIndex) 8 else 14) {
                var visible = 0
                for (i in 0 until level.count) {
                    val value = sample(plane, m, level.x[i], level.y[i])
                    inside[i] = !value.isNaN()
                    if (inside[i]) {
                        residual[i] = value - level.values[i]
                        visible++
                    }
                }
                if (round < 6) {
                    if (visible < 40) return failed
                    sigma = max(3.0, 1.48 * median(residual, inside, visible))
                }
                val hessian = DoubleArray(64)
                val b = DoubleArray(8)
                for (i in 0 until level.count) {
                    if (!inside[i]) continue
                    val r = residual[i] / (3 * sigma)
                    if (abs(r) >= 1) continue
                    val weight = (1 - r * r) * (1 - r * r)
                    val s = i * 8
                    for (c in 0 until 8) {
                        val v = weight * level.steepest[s + c]
                        b[c] += v * residual[i]
                        for (d in c until 8) hessian[c * 8 + d] += v * level.steepest[s + d]
                    }
                }
                for (c in 0 until 8) {
                    for (d in 0 until c) hessian[c * 8 + d] = hessian[d * 8 + c]
                    hessian[c * 9] = hessian[c * 9] * 1.0005 + 1e-6
                }
                if (!solve(hessian, b)) return failed
                val delta = rows(1 + b[0], b[1], b[2], b[3], 1 + b[4], b[5], b[6], b[7], 1.0)
                m = m * (center * delta.inverse * uncenter)
                m = m / m.c.z
                if (!m.a.x.isFinite() || !m.b.y.isFinite()) return failed
                if (b.maxOf { abs(it) } * w < 0.02) break
            }
            current = toLevel.inverse * m * toLevel
            // Corrélation des points contrastés, sans les plus grands écarts.
            var ab = 0.0
            var aa = 0.0
            var bb = 0.0
            var seen = 0
            for (i in 0 until level.count) {
                if (!inside[i]) continue
                val t = level.values[i]
                val v = residual[i] + t
                ab += t * v
                aa += t * t
                bb += v * v
                seen++
            }
            score = if (seen * 5 < level.count * 2) 0.0 else ab / max(1.0, sqrt(aa * bb))
        }
        // Mouvement plausible d’un même cadrage.
        val c = FloorPoint(Width / 2.0, height / 2.0)
        val size = abs(current.a.x * current.b.y - current.a.y * current.b.x)
        return if (current.move(c).distance(c) > 0.45 * Width || size !in 0.5..2.0) failed else Fit(current, score)
    }

    /** Écart médian des points contrastés, insensible aux joueurs. */
    private fun spread(level: Level, plane: Gray, m: Mat3): Double {
        val sizes = DoubleArray(level.count)
        val inside = BooleanArray(level.count)
        var visible = 0
        for (i in 0 until level.count) {
            val value = sample(plane, m, level.x[i], level.y[i])
            if (value.isNaN()) continue
            inside[i] = true
            sizes[i] = value - level.values[i]
            visible++
        }
        return if (visible == 0 || visible * 5 < level.count * 2) Double.POSITIVE_INFINITY else median(sizes, inside, visible)
    }

    /** Grand déplacement soudain : meilleures translations et rotations sur la plus petite image. */
    private fun coarse(plane: Gray): List<Mat3> {
        val level = levels[0]
        if (level.count == 0) return emptyList()
        val w = level.width
        val h = level.height
        val step = max(1, level.count / 500)
        val picks = (0 until level.count step step).toList().toIntArray()
        val up = scale(Width.toDouble() / w, Width.toDouble() / w)
        val cx = w / 2.0
        val cy = h / 2.0
        val px = IntArray(picks.size)
        val py = IntArray(picks.size)
        return listOf(0.0, -3.0, 3.0, -6.0, 6.0).map { angle ->
            val c = cos(angle * PI / 180)
            val s = sin(angle * PI / 180)
            for ((k, i) in picks.withIndex()) {
                val x = level.x[i] - cx
                val y = level.y[i] - cy
                px[k] = (c * x - s * y + cx + 0.5).toInt()
                py[k] = (s * x + c * y + cy + 0.5).toInt()
            }
            var best = -1.0
            var at = Mat3.Identity
            for (ty in -(h / 4)..h / 4 step 2) for (tx in -(w / 4)..w / 4 step 2) {
                var ab = 0.0
                var aa = 1.0
                var bb = 1.0
                var n = 0
                for (k in picks.indices) {
                    val x = px[k] + tx
                    val y = py[k] + ty
                    if (x < 0 || y < 0 || x >= w || y >= h) continue
                    val v = plane.data[y * w + x].toDouble()
                    val t = level.values[picks[k]]
                    ab += v * t
                    aa += t * t
                    bb += v * v
                    n++
                }
                val score = if (n * 2 < picks.size) 0.0 else ab / sqrt(aa * bb)
                if (score > best) {
                    best = score
                    at = rows(c, -s, cx - c * cx + s * cy + tx, s, c, cy - s * cx - c * cy + ty, 0.0, 0.0, 1.0)
                }
            }
            best to up * at * up.inverse
        }.sortedByDescending { it.first }.take(3).map { it.second }
    }

    companion object {
        /** Largeur des images comparées. Leur hauteur suit la vidéo. */
        const val Width = 384

        fun height(width: Int, height: Int) = max(64, (Width.toDouble() * height / width).roundToInt())

        private val Probes = listOf(FloorPoint(0.2, 0.3), FloorPoint(0.8, 0.3), FloorPoint(0.85, 0.95), FloorPoint(0.15, 0.95))

        private operator fun Mat3.div(k: Double) = Mat3(a / k, b / k, c / k)
        private fun scale(x: Double, y: Double) = Mat3(Vec3(x, 0.0, 0.0), Vec3(0.0, y, 0.0), Vec3(0.0, 0.0, 1.0))
        private fun rows(a: Double, b: Double, c: Double, d: Double, e: Double, f: Double, g: Double, h: Double, i: Double) =
            Mat3(Vec3(a, d, g), Vec3(b, e, h), Vec3(c, f, i))

        /** Valeur interpolée au point déplacé, ou NaN hors de l’image. */
        private fun sample(plane: Gray, m: Mat3, px: Double, py: Double): Double {
            val z = m.a.z * px + m.b.z * py + m.c.z
            if (!(z > 0.1)) return Double.NaN
            val x = (m.a.x * px + m.b.x * py + m.c.x) / z
            val y = (m.a.y * px + m.b.y * py + m.c.y) / z
            val w = plane.width
            if (!(x >= 1 && y >= 1 && x < w - 2 && y < plane.height - 2)) return Double.NaN
            val ix = x.toInt()
            val iy = y.toInt()
            val a = x - ix
            val b = y - iy
            val j = iy * w + ix
            val d = plane.data
            return (d[j] * (1 - a) + d[j + 1] * a) * (1 - b) + (d[j + w] * (1 - a) + d[j + w + 1] * a) * b
        }

        /** Médiane des valeurs absolues retenues. */
        private fun median(values: DoubleArray, inside: BooleanArray, count: Int): Double {
            val sizes = DoubleArray(count)
            var n = 0
            for (i in values.indices) if (inside[i]) sizes[n++] = abs(values[i])
            sizes.sort()
            return sizes[count / 2]
        }

        /** Retirer la moyenne locale : l’exposition automatique ne compte plus. */
        private fun contrast(p: Gray): Gray {
            val w = p.width
            val h = p.height
            val r = 12
            val sum = DoubleArray((w + 1) * (h + 1))
            for (y in 0 until h) {
                var row = 0.0
                for (x in 0 until w) {
                    row += p.data[y * w + x]
                    sum[(y + 1) * (w + 1) + x + 1] = sum[y * (w + 1) + x + 1] + row
                }
            }
            val out = FloatArray(w * h)
            for (y in 0 until h) {
                val a = max(0, y - r) * (w + 1)
                val b = min(h, y + r + 1) * (w + 1)
                for (x in 0 until w) {
                    val c = max(0, x - r)
                    val d = min(w, x + r + 1)
                    val mean = (sum[b + d] - sum[a + d] - sum[b + c] + sum[a + c]) / ((b - a) / (w + 1) * (d - c))
                    out[y * w + x] = (p.data[y * w + x] - mean.toFloat()).coerceIn(-60f, 60f)
                }
            }
            return Gray(w, h, out)
        }

        /** Du plus petit au plus fin. */
        private fun pyramid(p: Gray): List<Gray> {
            val half = half(p)
            return listOf(half(half), half, p)
        }

        private fun half(s: Gray): Gray {
            val w = s.width / 2
            val h = s.height / 2
            return Gray(w, h, FloatArray(w * h) {
                val i = 2 * (it / w) * s.width + 2 * (it % w)
                (s.data[i] + s.data[i + 1] + s.data[i + s.width] + s.data[i + s.width + 1]) / 4
            })
        }

        private fun level(p: Gray): Level {
            val w = p.width
            val h = p.height
            // Au plus un point par petite case, pour couvrir toute l’image.
            val cell = max(2, w / 96)
            val picks = ArrayList<Int>()
            fun dx(i: Int) = p.data[i + 1] - p.data[i - 1]
            fun dy(i: Int) = p.data[i + w] - p.data[i - w]
            for (cy in 2 until h - 2 - cell step cell) for (cx in 2 until w - 2 - cell step cell) {
                var best = 64f
                var at = -1
                for (y in cy until cy + cell) for (x in cx until cx + cell) {
                    val i = y * w + x
                    val g = dx(i) * dx(i) + dy(i) * dy(i)
                    if (g > best) {
                        best = g
                        at = i
                    }
                }
                if (at >= 0) picks += at
            }
            val steepest = DoubleArray(picks.size * 8)
            for ((n, i) in picks.withIndex()) {
                val gx = dx(i).toDouble() * w / 2
                val gy = dy(i).toDouble() * w / 2
                val u = (i % w - w / 2.0) / w
                val v = (i / w - h / 2.0) / w
                val k = -(gx * u + gy * v)
                doubleArrayOf(gx * u, gx * v, gx, gy * u, gy * v, gy, k * u, k * v).copyInto(steepest, n * 8)
            }
            return Level(
                w, h,
                DoubleArray(picks.size) { (picks[it] % w).toDouble() },
                DoubleArray(picks.size) { (picks[it] / w).toDouble() },
                DoubleArray(picks.size) { p.data[picks[it]].toDouble() },
                steepest,
            )
        }

        /** Pivot de Gauss, 8 inconnues. La réponse remplace [b]. */
        private fun solve(a: DoubleArray, b: DoubleArray): Boolean {
            val n = 8
            for (k in 0 until n) {
                val pivot = (k until n).maxBy { abs(a[it * n + k]) }
                if (!(abs(a[pivot * n + k]) > 1e-12)) return false
                if (pivot != k) {
                    for (j in 0 until n) a[k * n + j] = a[pivot * n + j].also { a[pivot * n + j] = a[k * n + j] }
                    b[k] = b[pivot].also { b[pivot] = b[k] }
                }
                for (i in k + 1 until n) {
                    val f = a[i * n + k] / a[k * n + k]
                    if (f == 0.0) continue
                    for (j in k until n) a[i * n + j] -= f * a[k * n + j]
                    b[i] -= f * b[k]
                }
            }
            for (k in n - 1 downTo 0) {
                for (j in k + 1 until n) b[k] -= a[k * n + j] * b[j]
                b[k] /= a[k * n + k]
            }
            return true
        }
    }
}
