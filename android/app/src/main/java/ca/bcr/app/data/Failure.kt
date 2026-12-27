package ca.bcr.app.data

/** Échecs connus de l’app. Aucun message technique, adresse ou jeton n’y est gardé. */
internal sealed class Failure(name: String) : Exception(name) {
    /** Refus métier (`ok:false`) avec son message bilingue. */
    class Refused(val code: String, val fr: String?, val en: String?) : Failure("refused")

    /** [mayHaveArrived] : la demande a pu être exécutée même si aucune réponse n’est revenue. */
    class Offline(val mayHaveArrived: Boolean) : Failure("offline")

    class Http(val status: Int) : Failure("http $status")
    class Format : Failure("format")

    /** Le stockage protégé de l’appareil a refusé l’opération. */
    class Storage : Failure("storage")

    class Auth(val reason: AuthReason) : Failure("auth $reason")

    val sessionEnded: Boolean get() = this is Auth && reason == AuthReason.SessionEnded

    /** Une suppression est peut-être faite : ne jamais conclure ni répéter sans le dire. */
    val outcomeUnknown: Boolean
        get() = (this is Offline && mayHaveArrived) || this is Format || (this is Http && status >= 500)
}

internal enum class AuthReason {
    Credentials, Unconfirmed, WeakPassword, SamePassword, InvalidCode, InvalidEmail,
    RateLimited, SignupClosed, SessionEnded, Unavailable,
}
