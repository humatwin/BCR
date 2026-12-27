package ca.bcr.app.account

import ca.bcr.app.data.AuthApi
import ca.bcr.app.data.AuthReason
import ca.bcr.app.data.AuthVault
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.BcrJson
import ca.bcr.app.data.Failure
import ca.bcr.app.data.SecretStore
import ca.bcr.app.data.Session
import java.io.File
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.DeserializationStrategy
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationStrategy
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive

/** Réponse de `bcr_me_v1` et des fonctions qui changent le compte. */
@Serializable
internal data class Me(
    val state: String,
    val roles: List<String> = emptyList(),
    @SerialName("active_role") val activeRole: String? = null,
    @SerialName("athlete_id") val athleteId: String? = null,
    @SerialName("contract_accepted") val contractAccepted: Boolean = false,
) {
    val ready: Boolean get() = state == "ready"
}

@Serializable
internal data class Contract(val version: String, val body: String? = null)

internal enum class Entry { Guest, Account }
internal enum class NextStep { Eligibility, Contract, Claim, Done }

/** Ce que la personne doit savoir après être revenue à l’accueil sans l’avoir demandé. */
internal enum class Notice { SessionEnded, DeletionUnknown, Deleted }

internal data class AccountState(
    val loaded: Boolean = false,
    val entry: Entry? = null,
    /** Identité de la session ouverte sur cet appareil. */
    val user: String? = null,
    val me: Me? = null,
    val mode: Mode? = null,
    val follower: Follower? = null,
    /** L’accueil a été rouvert depuis l’app : on peut y revenir sans rien changer. */
    val canReturn: Boolean = false,
    val notice: Notice? = null,
) {
    val signedIn: Boolean get() = user != null
    val athlete: Boolean get() = signedIn && mode == Mode.Athlete

    /** Fiche associée au compte, en mode Joueur seulement. */
    val ownProfile: String? get() = if (athlete) me?.athleteId else null
}

/** Compte et mode d’utilisation. Les droits réels sont revérifiés par le serveur à chaque appel. */
internal class AccountStore(
    private val auth: AuthApi,
    private val vault: AuthVault,
    private val client: BcrClient,
    private val secrets: SecretStore,
    private val caches: List<File> = emptyList(),
    private val now: () -> Long = System::currentTimeMillis,
    private val disk: CoroutineDispatcher = Dispatchers.IO,
) {
    @Serializable
    private class Saved(
        val entry: Entry? = null,
        val user: String? = null,
        val mode: Mode? = null,
        val follower: Follower? = null,
    )

    private val current = MutableStateFlow(AccountState())
    val state = current.asStateFlow()

    private val starting = Mutex()
    private var revision = 0

    /** Autres données locales d’un compte, ou de l’invité si l’identité est nulle. */
    var onErase: suspend (user: String?) -> Unit = {}

    init {
        vault.onEnded = { user -> ended(user) }
    }

    // Lancement

    suspend fun start() = starting.withLock {
        if (current.value.loaded) return@withLock
        resume()
        val user = vault.current()?.user
        val saved = read(Profile, Saved.serializer())?.takeIf { it.user == user }
        val entry = saved?.entry?.takeIf { (it == Entry.Account) == (user != null) }
        // Une suppression sans réponse suivie d’un arrêt de l’app reste à signaler.
        val unknown = user == null && read(Deletion, String.serializer()) != null
        current.value = AccountState(
            loaded = true, entry = entry, user = user, mode = saved?.mode, follower = saved?.follower,
            notice = if (unknown) Notice.DeletionUnknown else null,
        )
    }

    /** Relit le compte. Sans réponse, l’écran garde le dernier état connu. */
    suspend fun refresh() {
        val user = current.value.user ?: return
        val before = revision
        try {
            val me = client.call("bcr_me_v1", Me.serializer(), account = true)
            // Le compte répond : une ancienne demande de suppression sans réponse n’a pas abouti.
            forget(Deletion)
            // Une lecture partie avant un changement de rôle ne l’écrase pas.
            if (revision == before) keep(user, me)
        } catch (_: Failure) {
        }
    }

    // Accueil

    suspend fun continueAsGuest() {
        if (current.value.signedIn) return
        forget(Deletion)
        current.update { it.copy(entry = Entry.Guest, notice = null, canReturn = false) }
        remember()
    }

    /** Rouvre l’accueil sans fermer la session. */
    suspend fun showWelcome() {
        current.update { it.copy(entry = null, canReturn = it.signedIn) }
        remember()
    }

    suspend fun finish() {
        if (!current.value.signedIn) return
        current.update { it.copy(entry = Entry.Account, notice = null, canReturn = false) }
        remember()
    }

    // Compte

    suspend fun signUp(email: String, password: String, mode: Mode, follower: Follower, eligibility: Eligibility) {
        auth.signUp(email, password)
        try {
            write(Pending, PendingSignUp.serializer(), PendingSignUp(email, mode, follower, eligibility, now()))
        } catch (_: Failure.Storage) {
            // Le compte est créé. L’âge et la province seront simplement redemandés.
        }
    }

    suspend fun resend(email: String) = auth.resend(email)

    suspend fun pendingSignUp(): PendingSignUp? {
        if (current.value.signedIn) return null
        val pending = read(Pending, PendingSignUp.serializer()) ?: return null
        if (pending.isFresh(now())) return pending
        forget(Pending)
        return null
    }

    /** Connexion, puis inscription BCR si elle manque, puis le rôle du mode choisi. */
    suspend fun signIn(email: String, password: String, mode: Mode, follower: Follower, locale: String): NextStep {
        val session = auth.signIn(email, password)
        try {
            val old = vault.current()
            vault.adopt(session)
            if (old != null) vault.close(old)
        } catch (failure: Failure.Storage) {
            vault.close(session)
            throw failure
        }
        forget(Deletion)
        revision++
        current.update { AccountState(loaded = true, user = session.user) }
        remember()
        return use(mode, follower, locale)
    }

    /** Applique un mode au compte connecté. Rien n’est changé à l’écran tant que le serveur refuse. */
    suspend fun use(mode: Mode, follower: Follower, locale: String): NextStep {
        val me = change("bcr_me_v1")
        if (me.ready) {
            forget(Pending)
            return apply(me, mode, follower)
        }
        val email = vault.current()?.email
        val pending = read(Pending, PendingSignUp.serializer())
            ?.takeIf { it.isFresh(now()) && it.belongsTo(email) } ?: return NextStep.Eligibility
        return onboard(pending.eligibility, mode, follower, locale)
    }

    /** Un photographe commence sans rôle : la signature du contrat l’ajoute. */
    suspend fun onboard(eligibility: Eligibility, mode: Mode, follower: Follower, locale: String): NextStep {
        val roles = when (mode) {
            Mode.Athlete -> listOf("athlete")
            Mode.Follower -> listOf(follower.role)
            Mode.Photographer -> emptyList()
        }
        val me = try {
            change(
                "bcr_onboard_v1",
                mapOf(
                    "p_roles" to JsonArray(roles.map(::JsonPrimitive)),
                    "p_locale" to JsonPrimitive(locale),
                    "p_age" to JsonPrimitive(eligibility.age),
                    "p_province" to JsonPrimitive(eligibility.province),
                    "p_understood" to JsonPrimitive(eligibility.understood),
                ),
            )
        } catch (refusal: Failure.Refused) {
            // Une réponse précédente s’est perdue : l’inscription était bien faite.
            if (refusal.code != "already_registered") throw refusal
            change("bcr_me_v1")
        }
        forget(Pending)
        return apply(me, mode, follower)
    }

    private suspend fun apply(from: Me, mode: Mode, follower: Follower): NextStep {
        var me = from
        val role = when (mode) {
            Mode.Athlete -> "athlete"
            Mode.Follower -> follower.role
            Mode.Photographer -> "photographer".takeIf { it in me.roles }
        }
        if (role != null) {
            val params = mapOf("p_role" to JsonPrimitive(role))
            if (role !in me.roles) me = change("bcr_add_role_v1", params)
            if (me.activeRole != role) me = change("bcr_switch_role_v1", params)
        }
        current.update { it.copy(mode = mode, follower = follower.takeIf { mode == Mode.Follower }) }
        remember()
        return when {
            mode == Mode.Photographer && !me.contractAccepted -> NextStep.Contract
            mode == Mode.Athlete && me.athleteId == null -> NextStep.Claim
            else -> NextStep.Done
        }
    }

    /**
     * Associe la fiche de compétition au compte. Le numéro reste un texte : ses zéros de tête comptent.
     * Rien n’est gardé sur l’appareil.
     */
    suspend fun claim(name: String, member: String) {
        val user = current.value.user
        val claimed = client.call(
            "bcr_claim_profile_v1", Claimed.serializer(),
            mapOf("p_name" to JsonPrimitive(name), "p_member" to JsonPrimitive(member)), account = true,
        )
        try {
            change("bcr_me_v1")
        } catch (_: Failure) {
            // L’association est faite : seule sa relecture a échoué.
            val me = current.value.me
            if (user != null && me != null) keep(user, me.copy(athleteId = me.athleteId ?: claimed.id))
        }
    }

    @Serializable
    private class Claimed(@SerialName("id_bcr") val id: String? = null)

    suspend fun contract(): Contract = client.call("bcr_contract_v1", Contract.serializer(), account = true)

    suspend fun acceptContract(version: String) {
        change("bcr_accept_contract_v1", mapOf("p_version" to JsonPrimitive(version), "p_checked" to JsonPrimitive(true)))
        val role = "photographer"
        if (current.value.me?.activeRole != role) change("bcr_switch_role_v1", mapOf("p_role" to JsonPrimitive(role)))
    }

    // Récupération. La session provisoire ne passe jamais par le gardien.

    suspend fun recover(email: String) = auth.recover(email)
    suspend fun verifyRecovery(email: String, code: String): Session = auth.verifyRecovery(email, code)
    suspend fun changePassword(password: String, session: Session) = auth.changePassword(password, session.access)
    fun discard(session: Session) = vault.close(session)

    // Sortie

    /** [erase] efface aussi ce que BCR garde sur l’appareil. Le compte en ligne reste intact. */
    suspend fun signOut(erase: Boolean) {
        val user = current.value.user
        if (erase) mark(user)
        // La session part en dernier : en cas d’échec, la personne voit l’erreur et peut recommencer.
        if (erase) eraseLocal(user) else secrets(Pending, Profile)
        vault.clear()
        if (erase) forget(Erasing)
        leave(null)
    }

    /**
     * Supprime le compte sur le serveur, puis ce qui en reste ici. Sans confirmation explicite,
     * rien n’est déclaré supprimé et la demande n’est jamais répétée d’elle-même.
     */
    suspend fun deleteAccount() {
        val user = current.value.user
        try {
            client.call("bcr_account_delete_v1", Done.serializer(), account = true)
        } catch (failure: Failure) {
            if (failure.outcomeUnknown) {
                try { write(Deletion, String.serializer(), "1") } catch (_: Failure.Storage) {}
            }
            throw failure
        }
        mark(user)
        // Le compte n’existe plus : un fichier local récalcitrant ne doit pas garder la session ouverte.
        try { vault.clear() } catch (_: Failure.Storage) {}
        leave(Notice.Deleted)
        try {
            eraseLocal(user)
            forget(Erasing)
        } catch (_: Failure.Storage) {
            // Le prochain lancement recommence.
        }
    }

    @Serializable
    private class Done(val ok: Boolean)

    /** Session refusée par le serveur. Si une suppression attendait sa réponse, le dire. */
    private suspend fun ended(user: String?) {
        if (current.value.user != user) return
        val unknown = read(Deletion, String.serializer()) != null
        leave(if (unknown) Notice.DeletionUnknown else Notice.SessionEnded)
        remember()
    }

    private fun leave(notice: Notice?) {
        revision++
        current.value = AccountState(loaded = true, notice = notice)
    }

    /** Un effacement commencé se termine toujours, même si l’app s’arrête au milieu. */
    private suspend fun mark(user: String?) {
        try { write(Erasing, String.serializer(), user.orEmpty()) } catch (_: Failure.Storage) {}
    }

    private suspend fun resume() {
        val old = read(Erasing, String.serializer()) ?: return
        val user = old.ifEmpty { null }
        try {
            // Un autre compte a pu s’ouvrir depuis : seules les données de l’ancien partent.
            if (vault.current()?.user == user) {
                eraseLocal(user)
                vault.clear()
            } else {
                purge(user)
            }
            forget(Erasing)
        } catch (_: Failure.Storage) {
            // Nouvel essai au prochain lancement.
        }
    }

    private suspend fun eraseLocal(user: String?) {
        secrets(Pending, Profile, Deletion)
        purge(user)
    }

    private suspend fun purge(user: String?) {
        onErase(user)
        withContext(disk) { caches.forEach { root -> root.listFiles()?.forEach { it.deleteRecursively() } } }
    }

    // Appels et rangement

    private suspend fun change(function: String, params: Map<String, JsonElement> = emptyMap()): Me {
        val user = current.value.user ?: throw Failure.Auth(AuthReason.SessionEnded)
        val me = client.call(function, Me.serializer(), params, account = true)
        keep(user, me)
        return me
    }

    private fun keep(user: String, me: Me) {
        // Réponse tardive d’un compte qu’on vient de quitter.
        if (current.value.user != user) throw CancellationException("compte changé")
        revision++
        current.update { it.copy(me = me) }
    }

    private suspend fun remember() {
        val now = current.value
        try {
            write(Profile, Saved.serializer(), Saved(now.entry, now.user, now.mode, now.follower))
        } catch (_: Failure.Storage) {
            // Seul effet : l’accueil sera proposé de nouveau au prochain lancement.
        }
    }

    private suspend fun <T> read(name: String, type: DeserializationStrategy<T>): T? = withContext(disk) {
        secrets.read(name)?.let {
            try { BcrJson.decodeFromString(type, it) } catch (_: IllegalArgumentException) { null }
        }
    }

    private suspend fun <T> write(name: String, type: SerializationStrategy<T>, value: T) =
        withContext(disk) { secrets.write(name, BcrJson.encodeToString(type, value)) }

    private suspend fun forget(name: String) {
        try { secrets(name) } catch (_: Failure.Storage) {}
    }

    private suspend fun secrets(vararg names: String) = withContext(disk) { names.forEach(secrets::delete) }

    private companion object {
        const val Profile = "profile"
        const val Pending = "pending"
        const val Deletion = "deletion"
        const val Erasing = "erasing"
    }
}
