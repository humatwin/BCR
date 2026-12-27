package ca.bcr.app.share

import ca.bcr.app.data.Division
import ca.bcr.app.data.LocalizedName
import ca.bcr.app.data.Lossy
import ca.bcr.app.players.Pool
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Carte publique d’une fiche, `bcr_profile_card_v1`. */
@Serializable
internal data class ProfileCard(
    @SerialName("id_bcr") val id: String,
    val name: String,
    val club: String? = null,
    val city: String? = null,
    val province: String? = null,
    @Serializable(with = Ratings::class) val ratings: List<Rating> = emptyList(),
    val season: Season? = null,
    val headline: Headline? = null,
) {
    @Serializable
    data class Rating(
        val pool: String,
        val rating: Double,
        val matches: Int? = null,
        val provisional: Boolean? = null,
        val division: Division? = null,
    ) {
        val unsettled: Boolean get() = provisional ?: ((matches ?: 0) < 15)
    }

    object Ratings : Lossy<Rating>(Rating.serializer())

    /** Douze derniers mois, comme l’indique la carte. */
    @Serializable
    data class Season(val matches: Int? = null, val wins: Int? = null)

    /** Meilleur classement avec sa vraie portée, choisi et rédigé par le serveur. */
    @Serializable
    data class Headline(val label: LocalizedName, val detail: LocalizedName? = null)

    val elite: Boolean get() = ratings.any { it.division?.tier == 6 }

    /** Club, puis ville et province. */
    val place: String?
        get() {
            val town = listOfNotNull(city, province).filter { it.isNotBlank() }.joinToString(", ")
            return listOfNotNull(club, town).filter { it.isNotBlank() }.joinToString(" · ").ifEmpty { null }
        }

    fun rating(pool: Pool): Rating? = ratings.firstOrNull { it.pool == pool.code }

    /** Discipline de la meilleure cote, montrée seulement sans aucun rang. */
    val best: Pair<Pool, Rating>?
        get() = Pool.entries.mapNotNull { pool -> rating(pool)?.let { pool to it } }.maxByOrNull { it.second.rating }
}
