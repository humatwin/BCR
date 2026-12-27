package ca.bcr.app.data

import kotlinx.serialization.DeserializationStrategy
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull

/**
 * Fonctions du backend : `POST /rest/v1/rpc/<fonction>`. Le jeton accompagne l’appel si une
 * session existe. L’adresse n’est jamais choisie par un écran.
 */
internal class BcrClient(private val transport: Transport, private val vault: AuthVault) {
    /** [account] : la fonction exige une session, aucun appel d’invité ne la remplace. */
    suspend fun <T> call(
        function: String,
        result: DeserializationStrategy<T>,
        params: Map<String, JsonElement> = emptyMap(),
        account: Boolean = false,
    ): T = ask("rest/v1/rpc/$function", result, params, account)

    /** Fonction Edge liée au compte : la session est obligatoire. */
    suspend fun <T> service(path: String, result: DeserializationStrategy<T>, params: Map<String, JsonElement>): T =
        ask("functions/v1/$path", result, params, account = true)

    private suspend fun <T> ask(path: String, result: DeserializationStrategy<T>, params: Map<String, JsonElement>, account: Boolean): T {
        val body = JsonObject(params)
        val (reply, token) = authorized(account) { transport.send(path, body, bearer = it) }
        try {
            val json = BcrJson.parseToJsonElement(reply.body)
            val envelope = json as? JsonObject
            if ((envelope?.get("ok") as? JsonPrimitive)?.booleanOrNull == false) {
                val code = envelope.text("code") ?: "unknown"
                if (code == "session_required" && token != null) refuse(token)
                val message = envelope["message"] as? JsonObject
                throw Failure.Refused(code, message?.text("fr"), message?.text("en"))
            }
            return BcrJson.decodeFromJsonElement(result, json)
        } catch (_: SerializationException) {
            throw Failure.Format()
        }
    }

    /** Fonction Edge publique, sans jeton : la réponse ne dépend jamais du compte. */
    suspend fun <T> edge(path: String, result: DeserializationStrategy<T>, params: Map<String, JsonElement>): T {
        val reply = transport.send("functions/v1/$path", JsonObject(params))
        if (!reply.ok) throw Failure.Http(reply.status)
        try {
            return BcrJson.decodeFromString(result, reply.body)
        } catch (_: SerializationException) {
            throw Failure.Format()
        }
    }

    /** Fichier du titulaire. [jpeg] nul efface le fichier. */
    suspend fun file(path: String, jpeg: ByteArray?) {
        authorized(account = true) { transport.file("storage/v1/object/$path", jpeg, checkNotNull(it)) }
    }

    /** Joint le jeton et le renouvelle une seule fois si le serveur le rejette. */
    private suspend fun authorized(account: Boolean, send: suspend (String?) -> Reply): Pair<Reply, String?> {
        var token = vault.token()
        if (token == null && account) throw Failure.Auth(AuthReason.SessionEnded)
        var reply = send(token)
        if (reply.status == 401 && token != null) {
            // Jeton rejeté avant toute exécution, par exemple si l’horloge de l’appareil est fausse.
            token = vault.token(refused = token) ?: throw Failure.Auth(AuthReason.SessionEnded)
            reply = send(token)
            if (reply.status == 401) refuse(token)
        }
        if (!reply.ok) throw Failure.Http(reply.status)
        return reply to token
    }

    private suspend fun refuse(token: String): Nothing {
        vault.end(token)
        throw Failure.Auth(AuthReason.SessionEnded)
    }

    private fun JsonObject.text(name: String) = (get(name) as? JsonPrimitive)?.contentOrNull
}
