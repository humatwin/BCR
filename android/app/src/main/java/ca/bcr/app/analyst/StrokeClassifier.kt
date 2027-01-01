package ca.bcr.app.analyst

import ca.bcr.app.data.BcrJson
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlinx.serialization.Serializable

@Serializable
internal class Layer(private val w: List<DoubleArray>, private val b: DoubleArray) {
    val outputs: Int get() = b.size

    fun valid(inputs: Int): Boolean = b.size == w.size && w.all { it.size == inputs }

    /** Sortie de la couche, sans activation. */
    operator fun invoke(x: DoubleArray) = DoubleArray(w.size) { i ->
        var sum = b[i]
        val row = w[i]
        for (k in row.indices) sum += row[k] * x[k]
        sum
    }
}

private fun softmax(x: DoubleArray): DoubleArray {
    val top = x.max()
    val e = DoubleArray(x.size) { exp(x[it] - top) }
    val sum = e.sum()
    return DoubleArray(e.size) { e[it] / sum }
}

private fun DoubleArray.positive() = DoubleArray(size) { max(0.0, this[it]) }

/** Petits réseaux moyennés, à une couche cachée. Rend une probabilité par classe. */
@Serializable
internal class NetPool(private val mean: DoubleArray, private val scale: DoubleArray, private val nets: List<List<Layer>>) {
    fun valid(inputs: Int, outputs: Int): Boolean =
        mean.size == inputs && scale.size == inputs && scale.all { it > 0 } && nets.isNotEmpty() && nets.all { net ->
            net.size == 2 && net[0].valid(inputs) && net[1].valid(net[0].outputs) && net[1].outputs == outputs
        }

    operator fun invoke(raw: DoubleArray): DoubleArray {
        val x = DoubleArray(raw.size) { ((raw[it] - mean[it]) / scale[it]).coerceIn(-5.0, 5.0) }
        val p = DoubleArray(nets[0][1].outputs)
        for (net in nets) softmax(net[1](net[0](x).positive())).forEachIndexed { i, v -> p[i] += v }
        return DoubleArray(p.size) { p[it] / nets.size }
    }
}

/**
 * Reconnaît les frappes et nomme les coups. Mêmes réseaux que l’app iPhone (`AnalystShots.json`).
 * Entrées en secondes et en mètres. Les services et les fins au sol ont un traitement distinct.
 */
@Serializable
internal class StrokeClassifier private constructor(
    private val classes: List<Shot>,
    private val mean: DoubleArray,
    private val scale: DoubleArray,
    private val layers: List<Layer>,
    /** Dit d’une cassure de la trajectoire si c’est une frappe du joueur proche, de l’éloigné, ou aucune. */
    private val contacts: NetPool,
    /** Nomme le coup d’après le vol mesuré en mètres. */
    private val flights: NetPool,
) {
    data class Odds(val near: Double, val far: Double)

    private fun valid(): Boolean {
        if (mean.size != 6 || scale.size != 6 || !scale.all { it > 0 } || classes.isEmpty() || layers.isEmpty()) return false
        var width = 6
        for (layer in layers) {
            if (!layer.valid(width)) return false
            width = layer.outputs
        }
        return width == classes.size && contacts.valid(56, 3) && flights.valid(50, width)
    }

    private fun families(flight: Double, from: FloorPoint, to: FloorPoint, incoming: Double?, previous: FloorPoint?): DoubleArray {
        val raw = doubleArrayOf(
            flight, abs(from.y - 6.7), abs(to.y - 6.7), abs(from.x - to.x),
            incoming ?: mean[4], previous?.let { abs(it.y - 6.7) } ?: mean[5],
        )
        var x = DoubleArray(6) { (raw[it] - mean[it]) / scale[it] }
        layers.forEachIndexed { i, layer -> x = layer(x).let { if (i < layers.lastIndex) it.positive() else it } }
        return softmax(x)
    }

    private inline fun best(p: DoubleArray, least: (Shot) -> Double): Shot {
        val k = p.indices.maxBy { p[it] }
        return if (p[k] >= least(classes[k])) classes[k] else Shot.Unknown
    }

    fun predict(flight: Double, from: FloorPoint, to: FloorPoint, incoming: Double?, previous: FloorPoint?): Shot {
        if (flight !in 0.18..3.0) return Shot.Unknown
        return best(families(flight, from, to, incoming, previous)) { if (it == Shot.Drive) 0.73 else 0.6 }
    }

    /**
     * Coup d’après la forme du vol, en simple. [receiver] : la frappe suivante est celle de l’adversaire.
     * [last] : aucune frappe ne suit. [shape] et [before] viennent de [LowCamera.shape].
     */
    fun predict(
        flight: Double, from: FloorPoint, to: FloorPoint, incoming: Double?, previous: FloorPoint?,
        receiver: Boolean, last: Boolean, shape: DoubleArray, before: DoubleArray,
    ): Shot {
        val old = families(flight, from, to, incoming, previous)
        val x = doubleArrayOf(
            min(flight, 3.0), incoming?.let { min(it, 3.0) } ?: 1.0, if (incoming == null) 0.0 else 1.0,
            abs(from.y - 6.7), abs(to.y - 6.7), abs(from.x - to.x), previous?.let { abs(it.y - 6.7) } ?: 3.6,
            if (receiver) 1.0 else 0.0, if (last) 1.0 else 0.0,
        ) + shape + before + DoubleArray(old.size) { ln(old[it] + 1e-3) }
        return best(flights(x)) { 0.5 }
    }

    /** Logarithme du rapport entre « frappe de ce joueur » et « pas une frappe ». */
    fun contact(features: DoubleArray): Odds {
        val p = contacts(features)
        fun log(i: Int) = ln(p[i] + 1e-6)
        return Odds(log(1) - log(0), log(2) - log(0))
    }

    companion object {
        /** Nul si le fichier ne correspond pas à ce que le calcul attend. */
        fun parse(json: String): StrokeClassifier? =
            BcrJson.decodeFromString(serializer(), json).takeIf { it.valid() }
    }
}
