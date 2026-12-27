package ca.bcr.app.people

import ca.bcr.app.account.AccountState
import ca.bcr.app.data.BcrJson
import ca.bcr.app.data.Failure
import ca.bcr.app.data.Person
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
import kotlinx.serialization.builtins.ListSerializer

/**
 * Joueurs favoris de cet appareil, un rangement par compte et un pour l’invité. Un même compte
 * retrouve sa liste dans tous ses modes et après une déconnexion. Rien n’est envoyé au serveur.
 */
internal class Favorites(
    private val secrets: SecretStore,
    account: Flow<AccountState>,
    private val scope: CoroutineScope,
    private val disk: CoroutineDispatcher,
) {
    private data class Shelf(val owner: String? = null, val players: List<Person> = emptyList())

    private val shelf = MutableStateFlow(Shelf())
    val players: Flow<List<Person>> = shelf.map { it.players }.distinctUntilChanged()
    private val turn = Mutex()

    init {
        scope.launch {
            account.map { state -> state.entry?.let { state.user ?: Guest } }.distinctUntilChanged().collect { owner ->
                shelf.value = Shelf()
                if (owner != null) turn.withLock { shelf.value = Shelf(owner, read(owner)) }
            }
        }
    }

    fun toggle(player: Person) {
        shelf.update { now ->
            if (now.owner == null) return
            val without = now.players.filter { it.id != player.id }
            now.copy(players = if (without.size < now.players.size) without else without + player)
        }
        scope.launch {
            turn.withLock {
                // Toujours le dernier état : deux touchers rapides ne se contredisent pas.
                val now = shelf.value
                val owner = now.owner ?: return@withLock
                try {
                    withContext(disk) { secrets.write(name(owner), BcrJson.encodeToString(serializer, now.players)) }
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

    private suspend fun read(owner: String): List<Person> = withContext(disk) {
        secrets.read(name(owner))?.let {
            try { BcrJson.decodeFromString(serializer, it) } catch (_: IllegalArgumentException) { null }
        }.orEmpty()
    }

    private companion object {
        const val Guest = "guest"
        val serializer = ListSerializer(Person.serializer())
        fun name(owner: String) = "favorites.$owner"
    }
}
