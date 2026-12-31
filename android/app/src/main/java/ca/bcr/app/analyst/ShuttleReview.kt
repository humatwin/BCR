package ca.bcr.app.analyst

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Position du volant dans une image, normalisée depuis le haut gauche. */
internal data class ShuttleDot(val time: Double, val image: FloorPoint, val confidence: Double)

internal data class PlayerFrame(
    val time: Double,
    val feet: List<FloorPoint>,
    /**
     * Une seule cheville ou bas de silhouette. Assez précis pour attribuer une frappe et mesurer un
     * déplacement, pas pour reconnaître la posture d’un service.
     */
    val approximate: List<FloorPoint> = emptyList(),
)

@Serializable
internal data class AutoStroke(
    val time: Double,
    val mine: Boolean,
    val shot: Shot,
    /** Position du frappeur en simple, absente si le suivi est ambigu. */
    val rearCourt: Boolean? = null,
)

@Serializable
internal enum class Finish {
    @SerialName("winner") Winner,
    @SerialName("out") Out,
    @SerialName("net") Net,
    @SerialName("unknown") Unknown;

    fun pointWon(last: AutoStroke?): Boolean? = when (this) {
        Winner -> last?.mine
        Net, Out -> last?.let { !it.mine }
        Unknown -> null
    }
}

@Serializable
internal data class AutoRally(
    val strokes: List<AutoStroke>,
    val end: Double,
    val finish: Finish,
    /** Indice indépendant de la chute : le service suivant dit qui a gagné le point. */
    val nextServe: AutoStroke? = null,
) {
    val start: Double get() = strokes.firstOrNull()?.time ?: end
    val won: Boolean? get() = nextServe?.mine ?: finish.pointWon(strokes.lastOrNull())
}

@Serializable
internal data class ShuttleReview(
    val sampled: Int,
    val visible: Int,
    val sequences: List<AutoRally>,
    /** Caméra trop basse : échanges et joueurs seulement. */
    val lowCamera: Boolean? = null,
) {
    val limited: Boolean get() = lowCamera == true
    val usable: Boolean
        get() = visible >= 12 && sequences.any { rally ->
            rally.strokes.size >= 2 && (limited || rally.strokes.any { it.shot != Shot.Unknown })
        }
}

/** Même forme que le rapport de l’app iPhone, pour partager l’exemple `AnalystSample.json`. */
@Serializable
internal data class AnalystReport(
    val id: String,
    /** Secondes depuis le 1er janvier 2001, comme sur iPhone. */
    val date: Double,
    val duration: Double,
    val doubles: Boolean,
    val mine: Movement,
    val opponent: Movement? = null,
    val shuttle: ShuttleReview? = null,
)

/** Suite de la liste, sans copie. */
internal fun <T> List<T>.from(index: Int): List<T> = subList(index, size)

/** Premier élément dont l’instant atteint [time], dans une liste triée. Taille de la liste s’il n’y en a pas. */
internal inline fun <T> List<T>.firstAtOrAfter(time: Double, at: (T) -> Double): Int {
    var low = 0
    var high = size
    while (low < high) {
        val middle = (low + high) / 2
        if (at(this[middle]) < time) low = middle + 1 else high = middle
    }
    return low
}

/** Début de la liste tant que [test] est vrai, sans copie. */
internal inline fun <T> List<T>.head(test: (T) -> Boolean): List<T> {
    var n = 0
    while (n < size && test(this[n])) n++
    return subList(0, n)
}

/** Liste sans son début tant que [test] est vrai, sans copie. */
internal inline fun <T> List<T>.skip(test: (T) -> Boolean): List<T> = from(head(test).size)
