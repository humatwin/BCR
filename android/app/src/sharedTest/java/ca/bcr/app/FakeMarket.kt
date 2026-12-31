package ca.bcr.app

import android.app.Activity
import ca.bcr.app.shop.Market
import ca.bcr.app.shop.MarketFailure
import ca.bcr.app.shop.MarketReason
import ca.bcr.app.shop.Offer
import ca.bcr.app.shop.Outcome
import ca.bcr.app.shop.Product
import ca.bcr.app.shop.Receipt
import java.util.Collections
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** Boutique du téléphone en mémoire. Les prix sont fictifs. */
internal class FakeMarket : Market {
    private val results = Channel<Outcome>(Channel.UNLIMITED)
    override val outcomes = results.receiveAsFlow()

    val bought: MutableList<Receipt> = Collections.synchronizedList(mutableListOf())
    val opened: MutableList<Pair<Product, String>> = Collections.synchronizedList(mutableListOf())
    val finished: MutableList<String> = Collections.synchronizedList(mutableListOf())
    val asked = java.util.concurrent.atomic.AtomicInteger()
    @Volatile var failure: MarketReason? = null
    @Volatile var failFinish = false
    /** Réponse à la fenêtre de paiement. Par défaut, l’achat réussit. */
    @Volatile var answer: (Receipt) -> Outcome = { bought += it; Outcome.Bought(listOf(it)) }

    override suspend fun offers(): List<Offer> {
        asked.incrementAndGet()
        failure?.let { throw MarketFailure(it) }
        return listOf(Offer(Product.Monthly, "1,11 $"), Offer(Product.Coach, "2,22 $"), Offer(Product.Single, "3,33 $"))
    }

    override suspend fun owned(): List<Receipt> {
        failure?.let { throw MarketFailure(it) }
        return synchronized(bought) { bought.toList() }
    }

    override suspend fun buy(activity: Activity, product: Product, account: String) {
        opened += product to account
        results.trySend(answer(Receipt(product, "preuve-${opened.size}", account)))
    }

    override suspend fun finish(receipt: Receipt) {
        if (failFinish) throw MarketFailure(MarketReason.Trouble)
        finished += receipt.token
        synchronized(bought) {
            bought.removeAll { it.token == receipt.token }
            if (receipt.product.subscription) bought += receipt.copy(finished = true)
        }
    }

    fun send(outcome: Outcome) { results.trySend(outcome) }
}

/** Réponse proposée au serveur pour Android, dans `BESOINS-SERVEUR.md`. Elle n’existe pas encore sur staging. */
internal class FakeWallet {
    @Volatile var play = true
    @Volatile var plan: String? = null
    @Volatile var apple = false
    @Volatile var remaining = 5
    @Volatile var credits = 0
    @Volatile var free = false
    @Volatile var unlimited = false
    @Volatile var refuses = false
    private val seen = mutableSetOf<String>()

    /** Rapports débités : le même identifiant ne coûte jamais deux fois. */
    val debited: MutableSet<String> = Collections.synchronizedSet(linkedSetOf())

    fun token(user: String) = user.replaceRange(0, 8, "aaaaaaaa")

    fun reply(call: FakeBcr.Call, user: String): String? = when (call.name) {
        "bcr_analyst_wallet_v1" -> synchronized(seen) {
            val report = call.body["p_report"]?.jsonPrimitive?.content
            if (report == null || report in debited || debit(call.body.getValue("p_source").jsonPrimitive.content)) {
                report?.let(debited::add)
                state(user, emptyList())
            } else """{"ok":false,"code":"exhausted","message":{"fr":"Plus d’analyse.","en":"No analysis left."}}"""
        }
        "purchases" -> synchronized(seen) {
            val proofs = call.body.getValue("purchases").jsonArray.map { it.jsonObject }
            val accepted = if (refuses) emptyList() else proofs.map { proof ->
                val token = proof.getValue("token").jsonPrimitive.content
                // Rejouer la même preuve ne donne rien de plus.
                if (seen.add(token)) when (Product.of(proof.getValue("product").jsonPrimitive.content)) {
                    Product.Monthly -> plan = "monthly"
                    Product.Coach -> plan = "coach"
                    Product.Single -> credits++
                    null -> error("produit inconnu")
                }
                token
            }
            state(user, accepted)
        }
        else -> null
    }

    /** Même ordre que le serveur : illimité, forfait, essai, puis crédit seulement si l’app l’a annoncé. */
    private fun debit(source: String): Boolean {
        if (unlimited || plan == "coach") return true
        if (plan == "monthly" && remaining > 0) remaining--
        else if (free) free = false
        else if (source == "credit" && credits > 0) credits--
        else return false
        return true
    }

    private fun state(user: String, accepted: List<String>) =
        """{"ok":true,"token":"${token(user)}","free":$free,"unlimited":$unlimited,"store":true,"credits":$credits,"member":${plan != null},
            "appleMember":${plan != null && apple},"plan":${plan?.let { "\"$it\"" }},"remaining":${if (plan == "monthly") remaining else 0},
            "expires":${if (plan == null) null else 1_800_600_000_000},"play":$play,"playMember":${plan != null && !apple},
            "accepted":[${accepted.joinToString(",") { "\"$it\"" }}]}"""
}
