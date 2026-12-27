package ca.bcr.app.people

import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Failure
import ca.bcr.app.data.Items
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.DeserializationStrategy
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.HttpUrl

/** Ce qui accompagne un nom dans toutes les listes : photo de profil et mise en évidence Élite. */
internal data class Faces(val avatars: Map<String, String> = emptyMap(), val elite: Set<String> = emptySet())

/**
 * Le serveur ne joint pas encore ces deux renseignements aux listes. Ils sont donc lus par page
 * entière, 100 fiches au plus par appel, et jamais ligne par ligne. Sans réponse, la silhouette
 * et le nom ordinaire restent affichés.
 */
internal class PeopleStore(
    private val client: BcrClient,
    private val base: HttpUrl,
    private val scope: CoroutineScope,
    now: () -> Long,
) {
    @Serializable
    private class Avatar(@SerialName("id_bcr") val id: String, @SerialName("avatar_url") val url: String? = null)

    private val current = MutableStateFlow(Faces())
    val faces = current.asStateFlow()

    private val changes = MutableSharedFlow<String>(extraBufferCapacity = 4)
    /** Fiches que le titulaire vient de modifier dans l’app. */
    val edits = changes.asSharedFlow()

    fun edited(player: String) {
        changes.tryEmit(player)
    }

    /** Photo que le titulaire vient de déposer ou de retirer, sans attendre la prochaine lecture. */
    fun setAvatar(player: String, path: String?) =
        current.update { now -> now.copy(avatars = safe(path)?.let { now.avatars + (player to it) } ?: (now.avatars - player)) }

    private val avatars = Batches(now)
    private val elite = Batches(now)

    fun show(ids: Collection<String?>) {
        val known = ids.filterNotNull().filter { it.isNotEmpty() }.distinct()
        if (known.isEmpty()) return
        scope.launch {
            avatars.read(known) { batch ->
                val found = call("bcr_avatars_v1", Items.serializer(Avatar.serializer()), batch)
                    .mapNotNull { item -> safe(item.url)?.let { item.id to it } }
                current.update { it.copy(avatars = it.avatars - batch.toSet() + found) }
            }
        }
        scope.launch {
            elite.read(known) { batch ->
                val found = call("bcr_elite_players_v1", Items.serializer(String.serializer()), batch)
                current.update { it.copy(elite = it.elite - batch.toSet() + found) }
            }
        }
    }

    private suspend fun <T> call(function: String, result: DeserializationStrategy<Items<T>>, ids: List<String>) =
        client.call(function, result, mapOf("p_players" to JsonArray(ids.map(::JsonPrimitive)))).items

    /** Seulement une image publique du projet BCR, jamais une adresse venue d’ailleurs. */
    private fun safe(path: String?): String? = path?.let(base::resolve)?.takeIf {
        it.isHttps && it.host == base.host && it.port == base.port &&
            it.encodedPath.startsWith("/storage/v1/object/public/bcr-avatars/")
    }?.toString()

    /** Une lecture à la fois : les fiches demandées entre-temps ne sont pas redemandées. */
    private class Batches(private val now: () -> Long) {
        private val turn = Mutex()
        private val read = mutableMapOf<String, Long>()

        suspend fun read(ids: List<String>, fetch: suspend (List<String>) -> Unit) = turn.withLock {
            ids.filter { id -> read[id]?.let { now() - it < Fresh } != true }.chunked(Limit).forEach { batch ->
                try {
                    fetch(batch)
                    batch.forEach { read[it] = now() }
                } catch (_: Failure) {
                    // La prochaine liste affichée réessaiera.
                }
            }
        }
    }

    private companion object {
        const val Limit = 100
        const val Fresh = 5 * 60_000L
    }
}
