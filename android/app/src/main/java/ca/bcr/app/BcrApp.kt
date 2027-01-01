package ca.bcr.app

import android.app.Application
import android.os.Build
import android.webkit.CookieManager
import android.webkit.WebStorage
import ca.bcr.app.account.AccountStore
import ca.bcr.app.alerts.AlertDevice
import ca.bcr.app.alerts.AlertStore
import ca.bcr.app.alerts.PhoneAlerts
import ca.bcr.app.analyst.AnalystFailure
import ca.bcr.app.analyst.AnalystStore
import ca.bcr.app.analyst.FootageSource
import ca.bcr.app.analyst.LiteRtNetworks
import ca.bcr.app.analyst.PhoneFootageSource
import ca.bcr.app.analyst.ShuttleTrack
import ca.bcr.app.analyst.Trouble
import ca.bcr.app.data.AuthApi
import ca.bcr.app.data.AuthVault
import ca.bcr.app.data.BcrClient
import ca.bcr.app.data.Environment
import ca.bcr.app.data.Failure
import ca.bcr.app.data.KeystoreStore
import ca.bcr.app.data.Person
import ca.bcr.app.data.SecretStore
import ca.bcr.app.data.Transport
import ca.bcr.app.events.EventSummary
import ca.bcr.app.events.MyEvents
import ca.bcr.app.home.HomeViewModel
import ca.bcr.app.people.Favorites
import ca.bcr.app.people.PeopleStore
import ca.bcr.app.players.PhotoLink
import ca.bcr.app.reels.ClipLink
import ca.bcr.app.reels.ClipStore
import ca.bcr.app.shop.Market
import ca.bcr.app.shop.Shop
import ca.bcr.app.shop.market
import ca.bcr.app.widgets.PhoneWidgets
import ca.bcr.app.widgets.SummaryStore
import ca.bcr.app.widgets.WidgetDevice
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.disk.DiskCache
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import coil3.request.crossfade
import java.io.File
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okio.Path.Companion.toOkioPath

/** Dépendances partagées, construites une seule fois. Aucun écran ne connaît l’adresse du serveur. */
internal class Services(
    base: HttpUrl,
    transport: Transport,
    val secrets: SecretStore,
    caches: List<File>,
    private val scope: CoroutineScope,
    now: () -> Long = System::currentTimeMillis,
    val disk: CoroutineDispatcher = Dispatchers.IO,
    /** Efface les images publiques et les données du lecteur web gardées sur l’appareil. */
    clearMedia: () -> Unit = {},
    /** Lecteur des moments forts, créé à la première ouverture. */
    clips: (ClipLink) -> ClipStore? = { null },
    val device: AlertDevice = AlertDevice.None,
    widgets: WidgetDevice = WidgetDevice.None,
    /** Boutique du téléphone, absente tant que la vente n’est pas ouverte. */
    market: Market? = null,
    /** Trajectoires du volant gardées avec les rapports de l’Analyste. */
    tracks: File = File(System.getProperty("java.io.tmpdir").orEmpty(), "bcr-analyste"),
    /** Lecture et analyse d’une vidéo sur le téléphone. */
    val footage: FootageSource = FootageSource { throw AnalystFailure(Trouble.Unsupported) },
    /** Rapport d’exemple de l’Analyste, livré dans l’app. */
    val example: suspend () -> String = { "" },
) {
    val auth = AuthApi(transport, now)
    val vault = AuthVault(secrets, auth, scope, now)
    val client = BcrClient(transport, vault)
    val account = AccountStore(auth, vault, client, secrets, caches, now, disk)
    val people = PeopleStore(client, base, scope, now)
    val favorites = Favorites("favorites", Person.serializer(), Person::id, secrets, account.state, scope, disk)
    val events = Favorites("events", EventSummary.serializer(), EventSummary::id, secrets, account.state, scope, disk)
    val mine = MyEvents(client, account.state, scope, now)
    val photos = PhotoLink(client, base)
    val summary = SummaryStore(secrets, account.state, scope, now, disk, widgets)
    val alerts = AlertStore(client, account, secrets, summary, device, scope, now, disk)
    val shop = Shop(client, account.state, market, scope)
    val analyst = AnalystStore(client, account.state, secrets, { ShuttleTrack(File(tracks, it)) }, scope, disk)
    val clips by lazy { clips(ClipLink(client, base, now)) }

    init {
        account.onErase = { user ->
            favorites.erase(user)
            events.erase(user)
            alerts.erase(user)
            analyst.erase(user)
            summary.save(null)
            withContext(disk) {
                secrets.delete(HomeViewModel.Opened)
                clearMedia()
                this@Services.clips?.clear()
            }
        }
    }

    /** Une édition lue depuis une alerte ne s’ouvre pas une seconde fois d’elle-même à l’accueil. */
    fun opened(month: String) {
        scope.launch(disk) { try { secrets.write(HomeViewModel.Opened, month) } catch (_: Failure.Storage) {} }
    }
}

class BcrApp : Application(), SingletonImageLoader.Factory {
    internal val services: Services by lazy {
        val environment = checkNotNull(
            Environment.resolve(BuildConfig.BCR_ENVIRONMENT, BuildConfig.BCR_SUPABASE_URL, BuildConfig.BCR_SUPABASE_KEY),
        ) { "Réglages BCR absents ou invalides." }
        val base = environment.url.toHttpUrl()
        Services(
            base,
            Transport(base, environment.key),
            KeystoreStore(File(noBackupFilesDir, "bcr"), "bcr.${environment.name}.v1"),
            listOf(cacheDir),
            CoroutineScope(SupervisorJob() + Dispatchers.Default),
            clearMedia = {
                val images = SingletonImageLoader.get(this)
                images.memoryCache?.clear()
                images.diskCache?.clear()
                // Le lecteur web n’est réveillé que s’il a déjà servi.
                if (File(dataDir, "app_webview").exists()) {
                    WebStorage.getInstance().deleteAllData()
                    CookieManager.getInstance().removeAllCookies(null)
                }
            },
            clips = { ClipStore(this, it, File(noBackupFilesDir, "clips")) },
            device = PhoneAlerts(this), widgets = PhoneWidgets(this), market = market(this),
            tracks = File(noBackupFilesDir, "analyste"),
            footage = PhoneFootageSource(this, LiteRtNetworks(assets, slow = BuildConfig.BCR_ENVIRONMENT == "staging" && Build.HARDWARE in setOf("ranchu", "goldfish"))),
            example = { withContext(Dispatchers.IO) { assets.open("analyst/sample.json").use { it.readBytes().decodeToString() } } },
        )
    }

    /** Images publiques, sans jeton ni clé, avec le même client strict que le reste de l’app. */
    override fun newImageLoader(context: PlatformContext): ImageLoader = ImageLoader.Builder(context)
        .components { add(OkHttpNetworkFetcherFactory(callFactory = { Transport.client() })) }
        // Hors du dossier vidé à l’effacement : seul Coil supprime ses propres fichiers ouverts.
        .diskCache {
            DiskCache.Builder().directory(File(noBackupFilesDir, "images").toOkioPath()).maxSizeBytes(20L * 1024 * 1024).build()
        }
        .crossfade(true)
        .build()
}
