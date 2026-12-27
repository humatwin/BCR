package ca.bcr.app.shop

import android.app.Activity
import ca.bcr.app.R
import ca.bcr.app.account.AccountState
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.welcome.Message
import ca.bcr.app.welcome.message
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * Droits du compte selon le serveur (`bcr_analyst_wallet_v1`). Un achat fait sur iPhone y compte aussi.
 * [play] et [playMember] n’existent pas encore côté serveur : absents, rien ne se vend sur Android.
 */
@Serializable
internal data class Rights(
    /** Jeton aléatoire du compte, seul identifiant remis à Google. */
    val token: String,
    val free: Boolean = false,
    val unlimited: Boolean = false,
    val credits: Int = 0,
    val member: Boolean = false,
    val plan: String? = null,
    val remaining: Int = 0,
    val expires: Long? = null,
    /** Vente ouverte sur Google Play. Le champ `store` ne concerne que l’App Store. */
    val play: Boolean = false,
    /** Abonnement payé par Google Play, donc géré là. */
    val playMember: Boolean = false,
    /** Achats que le serveur vient de vérifier et d’inscrire. */
    val accepted: List<String> = emptyList(),
) {
    val coach: Boolean get() = member && plan == "coach"
}

internal data class ShopState(
    val rights: Rights? = null,
    val offers: List<Offer> = emptyList(),
    val loading: Boolean = false,
    val working: Boolean = false,
    /** Paiement que Google attend encore. */
    val pending: Boolean = false,
    /** Abonnement Google en pause ou impayé. */
    val suspended: Boolean = false,
    /** Payé à Google, pas encore inscrit par le serveur. Un autre achat risquerait un double paiement. */
    val unconfirmed: Boolean = false,
    /** Un achat vient d’être confirmé par le serveur. */
    val thanks: Boolean = false,
    val error: Message? = null,
) {
    /** Sans signal du serveur ni abonnement Google, l’app ne montre rien. */
    val open: Boolean get() = rights?.play == true || rights?.playMember == true || suspended
    val busy: Boolean get() = loading || working

    /** Un second abonnement, ou une unité inutile, n’est jamais proposé. */
    fun sells(product: Product): Boolean {
        val now = rights ?: return false
        if (!now.play || now.unlimited || pending || suspended || unconfirmed) return false
        return !now.member || (product == Product.Single && !now.coach && now.remaining <= 0)
    }
}

/**
 * Achats Google Play. Seul le serveur accorde un droit : l’app lui remet la preuve d’achat, puis confirme
 * à Google seulement ce qu’il a accepté. Un achat interrompu est repris au passage suivant.
 */
internal class Shop(
    private val client: BcrClient,
    private val account: StateFlow<AccountState>,
    private val market: Market?,
    private val scope: CoroutineScope,
) {
    private val current = MutableStateFlow(ShopState())
    val state = current.asStateFlow()

    /** Une seule opération à la fois : une preuve n’est jamais envoyée par deux chemins ensemble. */
    private val turn = Mutex()

    init {
        if (market != null) {
            scope.launch {
                account.map { it.user }.distinctUntilChanged().collectLatest {
                    current.value = ShopState()
                    if (it != null) refresh()
                }
            }
            scope.launch { market.outcomes.collect(::settle) }
        }
    }

    /** À l’ouverture de l’écran, pour « Réessayer » et pour « Restaurer les achats ». */
    fun load() {
        val before = current.value
        if (market == null || account.value.user == null || before.busy) return
        if (current.compareAndSet(before, before.copy(loading = true))) scope.launch { refresh() }
    }

    fun buy(activity: Activity, product: Product) {
        val market = market ?: return
        val before = current.value
        if (before.busy || !before.sells(product) || before.offers.none { it.product == product }) return
        // Le second toucher d’un double toucher s’arrête ici.
        if (!current.compareAndSet(before, before.copy(working = true, thanks = false, error = null))) return
        scope.launch {
            turnOf({ copy(working = false) }) { user ->
                // Un achat a pu se faire entre-temps sur un autre appareil.
                val rights = read(user)
                if (current.value.sells(product)) market.buy(activity, product, rights.token)
            }
        }
    }

    private suspend fun refresh() {
        val market = market ?: return
        turnOf({ copy(loading = false) }) { user ->
            show(user) { copy(loading = true, error = null, thanks = false) }
            val rights = read(user)
            deliver(user, market.owned())
            // Vente fermée : aucun prix demandé à Google.
            val offers = if (rights.play) market.offers() else emptyList()
            show(user) { copy(offers = offers) }
        }
    }

    private suspend fun settle(outcome: Outcome) {
        when (outcome) {
            Outcome.Cancelled -> Unit
            is Outcome.Failed -> current.update { it.copy(error = outcome.reason.message()) }
            is Outcome.Bought -> turnOf({ copy(working = false) }) { user ->
                show(user) { copy(working = true, error = null) }
                if (current.value.rights == null) read(user)
                deliver(user, outcome.receipts, bought = true)
            }
            Outcome.AlreadyOwned -> {
                refresh()
                // Google connaît l’achat, mais il appartient à un autre compte BCR.
                current.update {
                    if (it.error == null && it.rights?.member == false && !it.suspended && !it.pending) it.copy(error = Message.Local(R.string.shop_error_other))
                    else it
                }
            }
        }
    }

    private suspend fun read(user: String): Rights =
        client.call("bcr_analyst_wallet_v1", Rights.serializer(), account = true).also { show(user) { copy(rights = it) } }

    private suspend fun deliver(user: String, receipts: List<Receipt>, bought: Boolean = false) {
        val rights = current.value.rights ?: return
        // Un achat d’un autre compte BCR n’est ni livré ni confirmé. Sans jeton, le serveur décide.
        val mine = receipts.filter { it.account == null || it.account == rights.token }
        show(user) {
            copy(pending = mine.any { it.pending } || (bought && pending), suspended = mine.any { it.suspended } || (bought && suspended))
        }
        val ready = mine.filter { !it.pending && !it.suspended && (!it.finished || !rights.playMember) }
        if (ready.isEmpty()) {
            if (!bought) show(user) { copy(unconfirmed = false) }
            if (bought && mine.isEmpty() && receipts.isNotEmpty()) show(user) { copy(error = Message.Local(R.string.shop_error_other)) }
            return
        }
        val fresh = try {
            client.service("bcr-play/v1/purchases", Rights.serializer(), mapOf("purchases" to JsonArray(ready.map { it.proof() })))
        } catch (failure: Failure) {
            if (failure.sessionEnded) throw failure
            // Payé, mais pas encore inscrit. La même preuve repart au prochain passage.
            show(user) { copy(unconfirmed = true, error = Message.Local(R.string.shop_unconfirmed)) }
            return
        }
        val accepted = ready.filter { it.token in fresh.accepted }
        val refused = ready.any { !it.finished && it !in accepted }
        show(user) {
            copy(
                rights = fresh.copy(accepted = emptyList()), thanks = accepted.any { !it.finished },
                pending = pending && !(bought && accepted.isNotEmpty()),
                unconfirmed = refused || (bought && unconfirmed),
                error = if (refused) Message.Local(R.string.shop_unconfirmed) else error,
            )
        }
        for (receipt in accepted) {
            // Le serveur a déjà confirmé de son côté. Ici, un échec attend le prochain passage.
            if (!receipt.finished) try { market?.finish(receipt) } catch (_: MarketFailure) {}
        }
    }

    private fun Receipt.proof() = JsonObject(mapOf("product" to JsonPrimitive(product.id), "token" to JsonPrimitive(token)))

    private suspend fun turnOf(end: ShopState.() -> ShopState, block: suspend (String) -> Unit) = turn.withLock {
        val user = account.value.user ?: return@withLock
        try {
            block(user)
        } catch (failure: Failure) {
            // Une session fermée est déjà annoncée à l’accueil.
            if (!failure.sessionEnded) show(user) { copy(error = failure.message()) }
        } catch (failure: MarketFailure) {
            show(user) { copy(error = failure.reason.message()) }
        } finally {
            show(user, end)
        }
    }

    /** Une réponse tardive n’écrit jamais dans l’état d’un autre compte. */
    private fun show(user: String, change: ShopState.() -> ShopState) {
        current.update { if (account.value.user == user) it.change() else it }
    }

    private fun MarketReason.message() = Message.Local(
        when (this) {
            MarketReason.Unavailable -> R.string.shop_error_unavailable
            MarketReason.Trouble -> R.string.shop_error_play
        },
    )
}
