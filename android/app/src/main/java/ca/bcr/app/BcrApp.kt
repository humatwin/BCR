package ca.bcr.app

import android.app.Application
import ca.bcr.app.account.AccountStore
import ca.bcr.app.data.AuthApi
import ca.bcr.app.data.AuthVault
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Environment
import ca.bcr.app.data.KeystoreStore
import ca.bcr.app.data.SecretStore
import ca.bcr.app.data.Transport
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import okhttp3.HttpUrl.Companion.toHttpUrl

/** Dépendances partagées, construites une seule fois. Aucun écran ne connaît l’adresse du serveur. */
internal class Services(transport: Transport, secrets: SecretStore, caches: List<File>, scope: CoroutineScope) {
    private val auth = AuthApi(transport)
    private val vault = AuthVault(secrets, auth, scope)
    val client = BcrClient(transport, vault)
    val account = AccountStore(auth, vault, client, secrets, caches)
}

class BcrApp : Application() {
    internal val services: Services by lazy {
        val environment = checkNotNull(
            Environment.resolve(BuildConfig.BCR_ENVIRONMENT, BuildConfig.BCR_SUPABASE_URL, BuildConfig.BCR_SUPABASE_KEY),
        ) { "Réglages BCR absents ou invalides." }
        Services(
            Transport(environment.url.toHttpUrl(), environment.key),
            KeystoreStore(File(noBackupFilesDir, "bcr"), "bcr.${environment.name}.v1"),
            listOf(cacheDir),
            CoroutineScope(SupervisorJob() + Dispatchers.Default),
        )
    }
}
