package ca.bcr.app.data

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.async
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * Gardien de la session. Un seul renouvellement à la fois, une minute avant l’expiration.
 * Il vit dans [scope] : quitter un écran ne perd pas les jetons que le serveur vient de remplacer.
 */
internal class AuthVault(
    private val store: SecretStore,
    private val api: AuthApi,
    private val scope: CoroutineScope,
    private val now: () -> Long = System::currentTimeMillis,
    private val disk: CoroutineDispatcher = Dispatchers.IO,
) {
    /** Prévient que le serveur a refusé la session de ce compte. Jamais appelé pour une panne. */
    var onEnded: suspend (user: String?) -> Unit = {}

    private val lock = Mutex()
    private var loaded = false
    private var session: Session? = null
    private var renewal: Deferred<String>? = null

    suspend fun current(): Session? = lock.withLock { load() }

    suspend fun adopt(new: Session) = lock.withLock {
        save(new)
        loaded = true
        session = new
        renewal = null
    }

    /** Efface la session locale, puis tente de la fermer sur le serveur sans attendre. */
    suspend fun clear() {
        val old = lock.withLock {
            val old = load()
            withContext(disk) { store.delete(Name) }
            session = null
            renewal = null
            old
        }
        if (old != null) close(old)
    }

    /**
     * Jeton à joindre à un appel, `null` sans session. [refused] est un jeton que le serveur vient
     * de rejeter : il est renouvelé même si l’horloge de l’appareil le croit encore valide.
     */
    suspend fun token(refused: String? = null): String? {
        val pending = lock.withLock {
            val old = load() ?: return null
            if (old.access != refused && old.expiresAt - now() > MarginMillis) return old.access
            renewal ?: scope.async { renew(old) }.also { renewal = it }
        }
        return pending.await()
    }

    /** Le serveur ne reconnaît plus ce jeton, même renouvelé. */
    suspend fun end(access: String) {
        val old = lock.withLock {
            val old = load()?.takeIf { it.access == access } ?: return
            forget()
            old
        }
        onEnded(old.user)
    }

    fun close(old: Session) {
        scope.launch {
            try { api.signOut(old.access) } catch (_: Failure) { /* La session locale est déjà partie. */ }
        }
    }

    private suspend fun renew(old: Session): String {
        val self = currentCoroutineContext()[Job]
        try {
            val new = api.refresh(old.refresh)
            val kept = lock.withLock {
                (session == old).also { same ->
                    if (same) {
                        session = new
                        try {
                            save(new)
                        } catch (_: Failure.Storage) {
                            // L’ancien jeton est consommé : mieux vaut se reconnecter au prochain lancement.
                            try { withContext(disk) { store.delete(Name) } } catch (_: Failure.Storage) {}
                        }
                    }
                }
            }
            if (!kept) {
                // Une réponse tardive ne rouvre jamais le compte qu’on vient de quitter.
                close(new)
                throw Failure.Auth(AuthReason.SessionEnded)
            }
            return new.access
        } catch (failure: Failure) {
            if (!failure.sessionEnded) throw failure.asCallFailure()
            val ended = lock.withLock { (session == old).also { if (it) forget() } }
            if (ended) onEnded(old.user)
            throw failure
        } finally {
            withContext(NonCancellable) {
                lock.withLock { if (renewal === self) renewal = null }
            }
        }
    }

    private suspend fun load(): Session? {
        if (!loaded) {
            session = withContext(disk) { store.read(Name) }?.let {
                try { BcrJson.decodeFromString<Session>(it) } catch (_: IllegalArgumentException) { null }
            }
            loaded = true
        }
        return session
    }

    private suspend fun save(new: Session) = withContext(disk) {
        store.write(Name, BcrJson.encodeToString(Session.serializer(), new))
    }

    private suspend fun forget() {
        session = null
        renewal = null
        try { withContext(disk) { store.delete(Name) } } catch (_: Failure.Storage) {}
    }

    /** Panne passagère du renouvellement : l’appel lui-même n’est jamais parti. */
    private fun Failure.asCallFailure(): Failure =
        if (this is Failure.Offline) Failure.Offline(mayHaveArrived = false) else Failure.Http(429)

    private companion object {
        const val Name = "session"
        const val MarginMillis = 60_000L
    }
}
