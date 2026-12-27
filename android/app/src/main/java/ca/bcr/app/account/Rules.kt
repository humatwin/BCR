package ca.bcr.app.account

import kotlinx.serialization.Serializable

/** Les trois modes avec compte. Le mode décide de l’affichage, jamais d’un droit. */
internal enum class Mode { Athlete, Follower, Photographer }

/** Deux rôles distincts sur le serveur, réunis sous une seule carte. */
internal enum class Follower(val role: String) { Parent("parent"), Coach("coach") }

/** 8 caractères au minimum et 72 octets UTF-8 au maximum, la limite de Supabase Auth. */
internal object PasswordRule {
    fun isValid(password: String) =
        password.codePointCount(0, password.length) >= 8 && password.toByteArray().size <= 72
}

/** Code reçu par courriel, de 6 à 10 chiffres selon le réglage du serveur. */
internal object RecoveryCode {
    fun clean(text: String) = text.filter { it in '0'..'9' }.take(10)
    fun isComplete(code: String) = code.length in 6..10 && code == clean(code)
}

/** Contrôle léger avant l’envoi. Le serveur décide ensuite. */
internal object EmailRule {
    private val common = listOf(
        "gmail.com", "hotmail.com", "hotmail.ca", "hotmail.fr", "outlook.com", "outlook.fr",
        "live.ca", "live.com", "icloud.com", "yahoo.com", "yahoo.ca", "yahoo.fr", "videotron.ca",
    )

    /** Vrais services à une lettre d’un domaine courant : jamais corrigés. */
    private val genuine = listOf("mail.com", "ymail.com", "email.com")

    fun isPlausible(email: String) = email.trim().let { it.length >= 5 && '@' in it }

    /** Adresse probable si le domaine a une seule faute de frappe. Une suggestion, jamais un refus. */
    fun suggestion(email: String): String? {
        val value = email.trim()
        val at = value.lastIndexOf('@')
        if (at < 0) return null
        val domain = value.substring(at + 1).lowercase()
        if (domain in common || domain in genuine) return null
        return common.firstOrNull { oneTypo(domain, it) }?.let { value.substring(0, at + 1) + it }
    }

    /** Une lettre ajoutée, oubliée, remplacée, ou deux lettres voisines inversées. */
    private fun oneTypo(typed: String, expected: String): Boolean {
        val start = typed.commonPrefixWith(expected).length
        val left = typed.substring(start)
        val right = expected.substring(start)
        val end = left.commonSuffixWith(right).length
        val a = left.dropLast(end)
        val b = right.dropLast(end)
        return (a.length <= 1 && b.length <= 1) || (a.length == 2 && b == a.reversed())
    }
}

/** Déclaration demandée avant le courriel. Le serveur ne garde ni l’âge exact ni la province. */
@Serializable
internal data class Eligibility(
    val age: Int? = null,
    val province: String? = null,
    val understood: Boolean = false,
) {
    val tooYoung: Boolean get() = age != null && age < MinimumAge
    val isValid: Boolean get() = age in MinimumAge..120 && province in Provinces && understood

    // Une donnée d’admission ne doit pas se retrouver dans un journal.
    override fun toString() = "Eligibility"

    companion object {
        const val MinimumAge = 14
        val Provinces = listOf("QC", "ON", "BC", "AB", "MB", "SK", "NS", "NB", "NL", "PE", "YT", "NT", "NU")
    }
}

/** Inscription qui attend la confirmation du courriel. Chiffrée, valide 24 h, pour une seule adresse. */
@Serializable
internal class PendingSignUp(
    val email: String,
    val mode: Mode,
    val follower: Follower,
    val eligibility: Eligibility,
    val createdAt: Long,
) {
    fun isFresh(now: Long) = now - createdAt in 0 until 24 * 3_600_000L
    fun belongsTo(address: String?) = address != null && email.trim().equals(address.trim(), ignoreCase = true)
}
