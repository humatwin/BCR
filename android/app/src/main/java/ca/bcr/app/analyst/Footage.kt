package ca.bcr.app.analyst

import android.graphics.Bitmap

/** Image fixe de la vidéo, à l’endroit, et son instant réel. */
internal class Still(val image: Bitmap?, val time: Double)

internal class Analysis(
    val report: AnalystReport,
    /** Trajectoire dans les images d’origine, pour la relecture. */
    val dots: List<ShuttleDot>,
)

/** Vidéo choisie sur le téléphone. Lue sur place, jamais envoyée ni copiée. */
internal interface Footage : AutoCloseable {
    /** Adresse donnée par le sélecteur d’Android. */
    val uri: String
    /** En secondes. */
    val duration: Double
    /** Largeur divisée par la hauteur, vidéo à l’endroit. */
    val aspect: Double

    suspend fun still(time: Double): Still

    /** Terrain repéré par ses lignes, à vérifier par la personne. */
    suspend fun corners(still: Still): List<FloorPoint>?

    /** Analyse complète. Lance [AnalystFailure] si le suivi ne suffit pas. */
    suspend fun analyze(setup: AnalystSetup, progress: (Double) -> Unit): Analysis

    override fun close() {}

    companion object {
        /** De 2 secondes à 3 heures. */
        val Durations = 2.0..10_800.0

        /** Même vidéo que celle du rapport, d’après sa durée. */
        fun matches(seconds: Double, duration: Double) = seconds >= 2 && kotlin.math.abs(seconds - duration) < 0.08
    }
}

internal fun interface FootageSource {
    /** Lance [AnalystFailure] si la vidéo est illisible. */
    suspend fun open(uri: String): Footage
}
