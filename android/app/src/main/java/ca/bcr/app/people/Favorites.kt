package ca.bcr.app.people

import ca.bcr.app.account.AccountState
import ca.bcr.app.data.BcrJson
import ca.bcr.app.data.Failure
import ca.bcr.app.data.SecretStore
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.builtins.ListSerializer

/**
 * Joueurs ou tournois favoris de cet appareil, un rangement par compte et un pour l’invité. Un même
 * compte retrouve sa liste dans tous ses modes et après une déconnexion. Rien n’est envoyé au serveur.
 */
internal class Favorites<T>(
    /** Nom du rangement, propre à chaque genre de favori. */
    private val kind: String,
    item: KSerializer<T>,
    private val id: (T) -> String,
    private val secrets: SecretStore,
    account: Flow<AccountState>,
    private val scope: CoroutineScope,
    private val disk: CoroutineDispatcher,
) {
    private class Shelf<T>(val owner: String? = null, val items: List<T> = emptyList())

    private val serializer = ListSerializer(item)
    private val shelf = MutableStateFlow(Shelf<T>())
    /** Dans l’ordre d’ajout. */
    val items: Flow<List<T>> = shelf.map { it.items }.distinctUntilChanged()
    private val turn = Mutex()

    init {
        scope.launch {
            account.map { state -> state.entry?.let { state.user ?: Guest } }.distinctUntilChanged().collect { owner ->
                shelf.value = Shelf()
                if (owner != null) turn.withLock { shelf.value = Shelf(owner, read(owner)) }
            }
        }
    }

    fun toggle(item: T) {
        shelf.update { now ->
            if (now.owner == null) return
            val without = now.items.filter { id(it) != id(item) }
            Shelf(now.owner, if (without.size < now.items.size) without else without + item)
        }
        scope.launch {
            turn.withLock {
                // Toujours le dernier état : deux touchers rapides ne se contredisent pas.
                val now = shelf.value
                val owner = now.owner ?: return@withLock
                try {
                    withContext(disk) { secrets.write(name(owner), BcrJson.encodeToString(serializer, now.items)) }
                } catch (_: Failure.Storage) {
                    // Rien n’a été gardé : l’étoile montre ce qui est vraiment enregistré.
                    val kept = read(owner)
                    shelf.update { if (it.owner == owner) Shelf(owner, kept) else it }
                }
            }
        }
    }

    /** Efface la liste d’un compte, ou celle de l’invité si [user] est nul. */
    suspend fun erase(user: String?) = turn.withLock {
        val owner = user ?: Guest
        shelf.update { if (it.owner == owner) Shelf() else it }
        withContext(disk) { secrets.delete(name(owner)) }
    }

    private suspend fun read(owner: String): List<T> = withContext(disk) {
        secrets.read(name(owner))?.let {
            try { BcrJson.decodeFromString(serializer, it) } catch (_: IllegalArgumentException) { null }
        }.orEmpty()
    }

    private fun name(owner: String) = "$kind.$owner"

    private companion object {
        const val Guest = "guest"
    }
}
