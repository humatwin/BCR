package ca.bcr.app.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Appels REST à Supabase Auth, avec les mêmes routes que l’iPhone. */
internal class AuthApi(
    private val transport: Transport,
    private val now: () -> Long = System::currentTimeMillis,
) {
    @Serializable
    private class Token(
        @SerialName("access_token") val access: String,
        @SerialName("refresh_token") val refresh: String,
        @SerialName("expires_in") val seconds: Long,
    )

    @Serializable
    private class Refusal(@SerialName("error_code") val code: String? = null, val error: String? = null)

    /** Une adresse déjà inscrite reçoit la même réponse : ne jamais affirmer que le compte est neuf. */
    suspend fun signUp(email: String, password: String) {
        send("signup", "email" to email, "password" to password)
    }

    suspend fun resend(email: String) {
        send("resend", "type" to "signup", "email" to email)
    }

    suspend fun signIn(email: String, password: String): Session =
        session(send("token", "email" to email, "password" to password, grant = "password"))

    suspend fun refresh(token: String): Session = try {
        session(send("token", "refresh_token" to token, grant = "refresh_token"))
    } catch (failure: Failure.Auth) {
        // Un jeton mal formé ou refusé ne redeviendra jamais valide. Constaté sur staging.
        val final = failure.reason == AuthReason.InvalidEmail || failure.reason == AuthReason.Credentials
        throw if (final) Failure.Auth(AuthReason.SessionEnded) else failure
    }

    suspend fun recover(email: String) {
        send("recover", "email" to email)
    }

    /** Le code ne sert qu’une fois. La session obtenue sert seulement à changer le mot de passe. */
    suspend fun verifyRecovery(email: String, code: String): Session =
        session(send("verify", "type" to "recovery", "email" to email, "token" to code))

    /** Reprendre son mot de passe actuel n’est pas une erreur. */
    suspend fun changePassword(password: String, access: String) {
        try {
            send("user", "password" to password, method = "PUT", bearer = access)
        } catch (failure: Failure.Auth) {
            if (failure.reason != AuthReason.SamePassword) throw failure
        }
    }

    suspend fun signOut(access: String) {
        send("logout", query = "scope" to "local", bearer = access)
    }

    private fun session(reply: Reply): Session = try {
        val token = BcrJson.decodeFromString<Token>(reply.body)
        Session(token.access, token.refresh, now() + token.seconds * 1000)
            .takeIf { it.user != null } ?: throw Failure.Auth(AuthReason.Unavailable)
    } catch (_: SerializationException) {
        throw Failure.Auth(AuthReason.Unavailable)
    }

    private suspend fun send(
        path: String,
        vararg body: Pair<String, String>,
        method: String = "POST",
        grant: String? = null,
        query: Pair<String, String>? = grant?.let { "grant_type" to it },
        bearer: String? = null,
    ): Reply {
        val json = JsonObject(body.associate { (name, value) -> name to JsonPrimitive(value) })
        val reply = transport.send("auth/v1/$path", json, method, query, bearer)
        if (!reply.ok) throw Failure.Auth(reason(reply))
        return reply
    }

    private fun reason(reply: Reply): AuthReason {
        if (reply.status == 429) return AuthReason.RateLimited
        val refusal = try {
            BcrJson.decodeFromString<Refusal>(reply.body)
        } catch (_: SerializationException) {
            Refusal()
        }
        return when (refusal.code ?: refusal.error) {
            "invalid_credentials", "invalid_grant" -> AuthReason.Credentials
            "email_not_confirmed" -> AuthReason.Unconfirmed
            "weak_password" -> AuthReason.WeakPassword
            "same_password" -> AuthReason.SamePassword
            "otp_expired" -> AuthReason.InvalidCode
            "email_address_invalid", "validation_failed" -> AuthReason.InvalidEmail
            "over_email_send_rate_limit", "over_request_rate_limit" -> AuthReason.RateLimited
            "signup_disabled", "email_provider_disabled" -> AuthReason.SignupClosed
            "refresh_token_not_found", "refresh_token_already_used", "session_not_found",
            "session_expired", "user_not_found", "bad_jwt", "no_authorization" -> AuthReason.SessionEnded
            else -> AuthReason.Unavailable
        }
    }
}
