package ca.bcr.app.data

import java.net.URI
import java.net.URISyntaxException

/** Réglages d’un seul environnement. Une compilation ne peut pas en mélanger deux. */
internal data class Environment(val name: String, val url: String, val key: String) {
    companion object {
        /**
         * Refuse un réglage manquant, une adresse autre que `https://<projet>.supabase.co`
         * et toute clé qui n’est pas publiable.
         */
        fun resolve(name: String, url: String, key: String): Environment? {
            if (name != "staging" && name != "production") return null
            val uri = try { URI(url) } catch (_: URISyntaxException) { return null }
            val host = uri.host ?: return null
            val plain = uri.userInfo == null && uri.query == null && uri.fragment == null &&
                uri.port == -1 && (uri.path.isNullOrEmpty() || uri.path == "/")
            if (uri.scheme != "https" || !host.endsWith(".supabase.co") || !plain) return null
            if (!key.startsWith("sb_publishable_") || key.length <= 20) return null
            return Environment(name, "https://$host/", key)
        }
    }
}
