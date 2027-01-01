package ca.bcr.app.analyst

import ca.bcr.app.data.BcrJson
import java.io.File

/** Fichiers livrés dans l’app, lus depuis le dossier du module. */
internal object Fixtures {
    val classifier: StrokeClassifier by lazy { StrokeClassifier.parse(asset("shots"))!! }
    val sample: AnalystReport by lazy { BcrJson.decodeFromString(asset("sample")) }

    private fun asset(name: String) = File("src/main/assets/analyst/$name.json").readText()
}
