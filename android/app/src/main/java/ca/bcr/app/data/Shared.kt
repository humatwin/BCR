package ca.bcr.app.data

import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonTransformingSerializer

/** Nom rédigé par le serveur dans les deux langues, affiché dans celle de l’app. */
@Serializable
internal data class LocalizedName(val fr: String? = null, val en: String? = null) {
    fun text(english: Boolean): String = (if (english) en ?: fr else fr ?: en).orEmpty()
}

/** Division d’une cote établie. Les seuils et les noms viennent du serveur, rien n’est calculé ici. */
@Serializable
internal data class Division(
    val tier: Int,
    val name: LocalizedName,
    /** Seuil d’entrée du palier, absent en Bronze. */
    @SerialName("min_rating") val floor: Int? = null,
    /** Cote entière que le serveur compare aux seuils. */
    val rating: Int? = null,
    /** Palier suivant, absent en Élite. */
    val next: Next? = null,
) {
    @Serializable
    data class Next(
        val tier: Int,
        val name: LocalizedName,
        @SerialName("min_rating") val floor: Int,
        @SerialName("points_to_go") val points: Int,
    )

    /** Avancement entre deux seuils, de 0 à 1. Bronze part de 1 250 pour la barre seulement. */
    val progress: Float
        get() {
            val next = next ?: return 1f
            val start = floor ?: 1250
            val span = next.floor - start
            if (span <= 0) return 0f
            return (((rating ?: (next.floor - next.points)) - start).toFloat() / span).coerceIn(0f, 1f)
        }
}

/** Réponse à un seul champ `items`. */
@Serializable
internal class Items<T>(val items: List<T> = emptyList())

/** Fiche publique citée dans une liste. Jamais de numéro de membre. */
@Serializable
internal data class Person(@SerialName("id_bcr") val id: String, val name: String)

/** Liste dont un élément illisible, ou nul après un retrait, n’empêche pas d’afficher les autres. */
internal open class Lossy<T>(private val item: KSerializer<T>) :
    JsonTransformingSerializer<List<T>>(ListSerializer(item)) {
    override fun transformDeserialize(element: JsonElement) = JsonArray(
        (element as? JsonArray).orEmpty().filter {
            try {
                BcrJson.decodeFromJsonElement(item, it)
                true
            } catch (_: SerializationException) {
                false
            }
        },
    )
}
