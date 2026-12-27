package ca.bcr.app.shop

import android.app.Activity
import kotlinx.coroutines.flow.Flow

/** Mêmes produits que sur l’iPhone. Le serveur ne connaît que ces trois identifiants. */
internal enum class Product(val id: String, val subscription: Boolean) {
    Monthly("ca.bcrapp.premium.monthly", true),
    Coach("ca.bcrapp.coach.monthly", true),
    Single("ca.bcrapp.analyst.single", false);

    companion object {
        fun of(id: String): Product? = entries.firstOrNull { it.id == id }
    }
}

/** Prix tel que Google l’écrit, dans la devise de la personne. Aucun prix n’est écrit dans l’app. */
internal data class Offer(val product: Product, val price: String)

/** Achat rapporté par Google. Il ne donne aucun droit avant la réponse du serveur. */
internal data class Receipt(
    val product: Product,
    /** Preuve d’achat, à faire vérifier par le serveur. Jamais journalisée ni gardée par l’app. */
    val token: String,
    /** Jeton du compte BCR joint à l’achat, absent pour un achat fait hors de l’app. */
    val account: String?,
    /** Paiement pas encore reçu par Google. */
    val pending: Boolean = false,
    /** Abonnement en pause ou renouvellement refusé. */
    val suspended: Boolean = false,
    /** Déjà confirmé à Google. */
    val finished: Boolean = false,
)

internal sealed interface Outcome {
    data class Bought(val receipts: List<Receipt>) : Outcome
    data object Cancelled : Outcome
    data object AlreadyOwned : Outcome
    data class Failed(val reason: MarketReason) : Outcome
}

internal enum class MarketReason { Unavailable, Trouble }
internal class MarketFailure(val reason: MarketReason) : Exception("market $reason")

/** Boutique du téléphone. Remplacée par une fausse dans les tests. */
internal interface Market {
    /** Résultats des achats, y compris ceux acceptés plus tard ou hors de l’app. */
    val outcomes: Flow<Outcome>

    suspend fun offers(): List<Offer>
    suspend fun owned(): List<Receipt>

    /** Ouvre la fenêtre de paiement de Google. [account] : jeton aléatoire du compte, sans donnée personnelle. */
    suspend fun buy(activity: Activity, product: Product, account: String)

    /** Dit à Google que l’achat est livré. Sans cette étape, Google rembourse après trois jours. */
    suspend fun finish(receipt: Receipt)
}
