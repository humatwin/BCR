package ca.bcr.app.shop

import android.app.Activity
import android.content.Context
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClient.BillingResponseCode
import com.android.billingclient.api.BillingClient.ProductType
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingFlowParams.ProductDetailsParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.ConsumeParams
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.Purchase.PurchaseState
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import kotlin.coroutines.resume
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** Google Play. Traduit ses réponses, sans décider d’aucun droit. */
internal class PlayMarket(context: Context) : Market {
    private val results = Channel<Outcome>(Channel.UNLIMITED)
    override val outcomes = results.receiveAsFlow()

    private val opening = Mutex()
    @Volatile private var details = emptyMap<Product, ProductDetails>()

    private val client = BillingClient.newBuilder(context.applicationContext)
        .setListener { result, purchases -> results.trySend(result.outcome(purchases.orEmpty())) }
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .build()

    override suspend fun offers(): List<Offer> {
        connect()
        // Google refuse de mélanger abonnements et achats uniques dans une même question.
        val found = details(true) + details(false)
        details = found
        return found.mapNotNull { (product, detail) -> detail.price(product)?.let { Offer(product, it) } }
    }

    private suspend fun details(subscription: Boolean): Map<Product, ProductDetails> = wait { reply ->
        val asked = Product.entries.filter { it.subscription == subscription }.map {
            QueryProductDetailsParams.Product.newBuilder().setProductId(it.id).setProductType(it.type).build()
        }
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder().setProductList(asked).build()) { result, found ->
            reply(result) { found.productDetailsList.mapNotNull { detail -> Product.of(detail.productId)?.let { it to detail } }.toMap() }
        }
    }

    override suspend fun owned(): List<Receipt> {
        connect()
        return owned(ProductType.SUBS) + owned(ProductType.INAPP)
    }

    private suspend fun owned(type: String): List<Receipt> = wait { reply ->
        val params = QueryPurchasesParams.newBuilder().setProductType(type).includeSuspendedSubscriptions(type == ProductType.SUBS).build()
        client.queryPurchasesAsync(params) { result, purchases -> reply(result) { purchases.flatMap { it.receipts() } } }
    }

    override suspend fun buy(activity: Activity, product: Product, account: String) {
        connect()
        val detail = details[product] ?: throw MarketFailure(MarketReason.Trouble)
        val item = ProductDetailsParams.newBuilder().setProductDetails(detail)
            .apply { if (product.subscription) setOfferToken(detail.plan?.offerToken ?: throw MarketFailure(MarketReason.Trouble)) }
            .build()
        val params = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(item)).setObfuscatedAccountId(account).build()
        val result = withContext(Dispatchers.Main) { client.launchBillingFlow(activity, params) }
        if (result.responseCode != BillingResponseCode.OK) results.trySend(result.outcome(emptyList()))
    }

    override suspend fun finish(receipt: Receipt) {
        connect()
        if (receipt.product.subscription) {
            wait { reply ->
                client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(receipt.token).build()) { reply(it) {} }
            }
        } else {
            wait { reply -> client.consumeAsync(ConsumeParams.newBuilder().setPurchaseToken(receipt.token).build()) { result, _ -> reply(result) {} } }
        }
    }

    // Connexion et réponses

    /** Refaite à chaque question si elle est tombée. La reconnexion de Google cacherait la raison d’un refus. */
    private suspend fun connect() = opening.withLock {
        if (client.isReady) return@withLock
        wait { reply ->
            client.startConnection(object : BillingClientStateListener {
                override fun onBillingSetupFinished(result: BillingResult) = reply(result) {}
                override fun onBillingServiceDisconnected() = Unit
            })
        }
    }

    private suspend fun <T> wait(ask: (reply: (BillingResult, () -> T) -> Unit) -> Unit): T {
        val answer = suspendCancellableCoroutine { waiting: CancellableContinuation<Result<T>> ->
            ask { result, value ->
                val done = if (result.responseCode == BillingResponseCode.OK) Result.success(value())
                else Result.failure(MarketFailure(result.reason))
                // Google rappelle parfois deux fois la même écoute.
                if (waiting.isActive) waiting.resume(done)
            }
        }
        return answer.getOrThrow()
    }

    private val BillingResult.reason: MarketReason
        get() = when (responseCode) {
            BillingResponseCode.BILLING_UNAVAILABLE, BillingResponseCode.FEATURE_NOT_SUPPORTED -> MarketReason.Unavailable
            else -> MarketReason.Trouble
        }

    private fun BillingResult.outcome(purchases: List<Purchase>): Outcome = when (responseCode) {
        BillingResponseCode.OK -> Outcome.Bought(purchases.flatMap { it.receipts() })
        BillingResponseCode.USER_CANCELED -> Outcome.Cancelled
        BillingResponseCode.ITEM_ALREADY_OWNED -> Outcome.AlreadyOwned
        else -> Outcome.Failed(reason)
    }

    private fun Purchase.receipts(): List<Receipt> = productsList.mapNotNull { Product.of(it.productId) }.map {
        Receipt(
            it, purchaseToken, accountIdentifiers?.obfuscatedAccountId,
            pending = purchaseState != PurchaseState.PURCHASED, suspended = isSuspended, finished = isAcknowledged,
        )
    }

    private val Product.type: String get() = if (subscription) ProductType.SUBS else ProductType.INAPP

    /** Forfait mensuel de base. Une offre d’essai ou un rabais demanderait d’abord un texte à l’écran. */
    private val ProductDetails.plan: ProductDetails.SubscriptionOfferDetails?
        get() = subscriptionOfferDetails?.firstOrNull { offer ->
            offer.offerId == null && offer.pricingPhases.pricingPhaseList.singleOrNull()?.billingPeriod == "P1M"
        }

    private fun ProductDetails.price(product: Product): String? =
        if (product.subscription) plan?.pricingPhases?.pricingPhaseList?.single()?.formattedPrice
        else oneTimePurchaseOfferDetails?.formattedPrice
}
