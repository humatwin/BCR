package ca.bcr.app

import ca.bcr.app.alerts.AlertDevice
import ca.bcr.app.alerts.Notice
import ca.bcr.app.alerts.Topic
import ca.bcr.app.analyst.AnalystFailure
import ca.bcr.app.analyst.FootageSource
import ca.bcr.app.analyst.Trouble
import ca.bcr.app.data.Failure
import ca.bcr.app.data.SecretStore
import ca.bcr.app.data.Transport
import ca.bcr.app.reels.ClipLink
import ca.bcr.app.reels.ClipStore
import ca.bcr.app.shop.Market
import ca.bcr.app.widgets.WidgetDevice
import java.io.File
import java.io.IOException
import java.util.Base64
import java.util.Collections
import kotlinx.coroutines.CoroutineScope
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer

internal class MemoryStore : SecretStore {
    val values: MutableMap<String, String> = Collections.synchronizedMap(mutableMapOf())
    @Volatile var failWrites = false
    @Volatile var failDeletes = false
    override fun read(name: String) = values[name]
    override fun write(name: String, value: String) {
        if (failWrites) throw Failure.Storage()
        values[name] = value
    }
    override fun delete(name: String) {
        if (failDeletes) throw Failure.Storage()
        values.remove(name)
    }
}

/**
 * Imite les réponses relevées sur staging, en mémoire et sans réseau. Les règles viennent de la
 * lecture des fonctions du serveur : elles ne prouvent pas un parcours réel.
 */
internal class FakeBcr : Interceptor {
    class Call(
        val name: String,
        val body: JsonObject,
        val bearer: String?,
        val method: String = "POST",
        val path: String = "",
        /** Fichier déposé, sans corps JSON. */
        val file: ByteArray? = null,
    )
    class User(val id: String, val email: String, var password: String, var confirmed: Boolean) {
        var onboarded = false
        val roles = mutableListOf<String>()
        var active: String? = null
        var adult = true
        var athlete: String? = null
        var avatar: String? = null
        /** Derniers champs de fiche envoyés, et leur numéro de révision. */
        var fields: JsonObject? = null
        var revision = 4
        /** Tournois marqués « J’y participe ». */
        val plans = mutableListOf<String>()
    }

    val calls: MutableList<Call> = Collections.synchronizedList(mutableListOf())
    val users = mutableListOf<User>()
    private val access = mutableMapOf<String, User>()
    private val refresh = mutableMapOf<String, User>()
    var contract: String? = "2026-1"
    var code = "123456"
    var tokenSeconds = 3600L
    private var serial = 0

    /** Remplace une réponse : `null` laisse le faux serveur répondre. */
    val clips = FakeClips()
    val wallet = FakeWallet()
    @Volatile var before: (Call) -> Pair<Int, String>? = { null }
    /** Appelé après l’exécution : lancer une exception simule une réponse perdue. */
    @Volatile var after: (Call) -> Unit = {}

    fun user(email: String, password: String, confirmed: Boolean = true, vararg roles: String) =
        User("00000000-0000-4000-8000-%012d".format(++serial), email, password, confirmed).also {
            it.onboarded = roles.isNotEmpty()
            it.roles += roles
            it.active = roles.firstOrNull()
            users += it
        }

    fun count(name: String) = names().count { it == name }
    fun names() = synchronized(calls) { calls.map { it.name } }
    fun revokeAll() = synchronized(this) { access.clear(); refresh.clear() }
    fun expireAccess() = synchronized(this) { access.clear() }

    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
        val bytes = Buffer().also { request.body?.writeTo(it) }.readByteArray()
        val path = request.url.encodedPath
        val name = path.substringAfterLast('/') + (request.url.queryParameter("grant_type")?.let { ":$it" } ?: "")
        val storage = path.startsWith("/storage/")
        val call = Call(
            name, if (storage) JsonObject(emptyMap()) else Json.parseToJsonElement(bytes.decodeToString()).jsonObject,
            request.header("Authorization")?.removePrefix("Bearer "), request.method, path, bytes.takeIf { storage },
        )
        calls += call
        val (status, body) = before(call) ?: synchronized(this) { answer(call) }
        after(call)
        return Response.Builder().request(request).protocol(Protocol.HTTP_1_1).code(status).message("")
            .body(body.toResponseBody("application/json".toMediaType())).build()
    }

    private fun Call.text(name: String) = body.getValue(name).jsonPrimitive.content

    private fun open(user: User): Pair<Int, String> {
        serial++
        val payload = """{"sub":"${user.id}","email":"${user.email}","n":$serial}"""
        val token = "h.${Base64.getUrlEncoder().withoutPadding().encodeToString(payload.toByteArray())}.s"
        access[token] = user
        refresh["r$serial"] = user
        return 200 to """{"access_token":"$token","refresh_token":"r$serial","expires_in":$tokenSeconds}"""
    }

    private fun refuse(status: Int, code: String) = status to """{"code":$status,"error_code":"$code","msg":"x"}"""
    private fun denied(code: String) =
        200 to """{"ok":false,"code":"$code","message":{"fr":"Refus $code","en":"Refused $code"}}"""

    private fun state(user: User): Pair<Int, String> = 200 to if (!user.onboarded) {
        """{"ok":true,"state":"onboarding","roles":[]}"""
    } else {
        val roles = user.roles.joinToString(",") { "\"$it\"" }
        val active = user.active?.let { "\"$it\"" }
        """{"ok":true,"state":"ready","locale":"fr","roles":[$roles],"active_role":$active,"athlete_id":${user.athlete?.let { "\"$it\"" }},
            "association":null,"contract_accepted":${"photographer" in user.roles}}"""
    }

    private fun answer(call: Call): Pair<Int, String> {
        when (call.name) {
            "signup" -> {
                if (users.none { it.email == call.text("email") }) user(call.text("email"), call.text("password"), false)
                return 200 to "{}"
            }
            "resend", "recover" -> return 200 to "{}"
            "token:password" -> {
                val user = users.firstOrNull { it.email == call.text("email") && it.password == call.text("password") }
                    ?: return refuse(400, "invalid_credentials")
                return if (user.confirmed) open(user) else refuse(400, "email_not_confirmed")
            }
            "token:refresh_token" ->
                return refresh.remove(call.text("refresh_token"))?.let(::open) ?: refuse(400, "refresh_token_not_found")
            "verify" -> {
                val user = users.firstOrNull { it.email == call.text("email") }
                if (user == null || call.text("token") != code) return refuse(403, "otp_expired")
                code = "consommé"
                return open(user)
            }
        }
        val user = call.bearer?.let { access[it] }
        if (call.name == "user") {
            user ?: return refuse(403, "session_not_found")
            if (user.password == call.text("password")) return refuse(422, "same_password")
            user.password = call.text("password")
            return 200 to "{}"
        }
        if (call.name == "logout") return 204 to ""
        if (call.bearer != null && user == null) return 401 to """{"code":"PGRST301"}"""
        if (call.name == "avatar.jpg") {
            val own = user?.athlete?.let { call.path == "/storage/v1/object/bcr-avatars/$it/avatar.jpg" } == true
            return if (own) 200 to "{}" else 400 to "{}"
        }
        clips.reply(call)?.let { return it }
        (FakeEvents.reply(call) ?: FakeSport.reply(call) ?: FakePlayers.reply(call))?.let { return 200 to it }
        if (user == null) return if (call.name == "bcr_me_v1") 200 to """{"ok":true,"state":"guest","roles":[]}""" else 401 to "{}"
        if (user !in users) return denied("session_required")
        wallet.reply(call, user.id)?.let { return 200 to it }
        when (call.name) {
            "bcr_onboard_v1" -> {
                if (user.onboarded) return denied("already_registered")
                val age = call.body.getValue("p_age").jsonPrimitive.int
                if (age < 14) return denied("guardian_required")
                user.adult = age >= 18
                user.onboarded = true
                user.roles += (call.body.getValue("p_roles") as JsonArray).jsonArray.map { it.jsonPrimitive.content }
                user.active = user.roles.firstOrNull()
            }
            "bcr_add_role_v1" -> user.roles += call.text("p_role")
            "bcr_switch_role_v1" -> {
                if (call.text("p_role") !in user.roles) return denied("role_denied")
                user.active = call.text("p_role")
            }
            "bcr_contract_v1" -> return contract?.let { 200 to """{"ok":true,"version":"$it","body":"Texte $it"}""" }
                ?: denied("contract_unavailable")
            "bcr_accept_contract_v1" -> {
                if (!user.adult) return denied("guardian_required")
                if (call.text("p_version") != contract) return denied("contract_changed")
                user.roles += "photographer"
                user.active = user.active ?: "photographer"
            }
            "bcr_claim_profile_v1" -> {
                if (call.text("p_name") != FakeSport.name(7) || call.text("p_member") != "QC00006") return denied("unavailable")
                user.athlete = FakeSport.id(7)
                return 200 to """{"ok":true,"id_bcr":"${user.athlete}","status":"verified"}"""
            }
            "bcr_update_profile_v1" -> {
                if (call.body.getValue("p_revision").jsonPrimitive.int != user.revision) return denied("conflict")
                user.fields = call.body.getValue("p_patch").jsonObject
                return 200 to """{"ok":true,"revision":${++user.revision}}"""
            }
            "bcr_set_avatar_v1" -> {
                user.avatar = if ("p_remove" in call.body) null else "/storage/v1/object/public/bcr-avatars/${user.athlete}/avatar.jpg?v=2"
                return 200 to """{"ok":true,"avatar_url":${user.avatar?.let { "\"$it\"" }}}"""
            }
            "bcr_event_plan_v1" -> return 200 to """{"ok":true,"event":"${call.text("p_event")}","going":${call.text("p_event") in user.plans}}"""
            "bcr_event_plan_set_v1" -> {
                val event = call.text("p_event")
                val going = call.text("p_going").toBoolean()
                user.plans -= event
                if (going) user.plans += event
                return 200 to """{"ok":true,"event":"$event","going":$going}"""
            }
            "bcr_home_events_v1" -> return 200 to FakeEvents.home(user.plans)
            "bcr_account_delete_v1" -> {
                users -= user
                return 200 to """{"ok":true}"""
            }
        }
        return state(user)
    }
}

/** Tout l’étage des données, relié au faux serveur. */
internal class Rig(
    val server: FakeBcr,
    scope: CoroutineScope,
    val secrets: SecretStore = MemoryStore(),
    caches: List<File> = emptyList(),
    now: () -> Long = System::currentTimeMillis,
    clips: (ClipLink) -> ClipStore? = { null },
    device: AlertDevice = AlertDevice.None,
    widgets: WidgetDevice = WidgetDevice.None,
    market: Market? = null,
    footage: FootageSource = FootageSource { throw AnalystFailure(Trouble.Unreadable) },
    example: suspend () -> String = { "" },
) {
    private val http = OkHttpClient.Builder().addInterceptor(server).build()
    private val base = "https://essai.supabase.co/".toHttpUrl()
    val services = Services(
        base, Transport(base, "sb_publishable_essai", http), secrets, caches, scope, now, clips = clips, device = device, widgets = widgets,
        market = market, footage = footage, example = example,
    )
    val auth = services.auth
    val vault = services.vault
    val client = services.client
    val store = services.account
}

/** Téléphone qui retient ce qu’on lui demande d’afficher. */
internal class FakePhone : AlertDevice, WidgetDevice {
    val posted: MutableList<Notice> = Collections.synchronizedList(mutableListOf())
    @Volatile var permitted = true
    @Volatile var scheduled = false
    @Volatile var widget = false
    @Volatile var drawn = 0
    override fun allowed() = permitted
    override fun blocked() = !permitted
    override fun answered() = Unit
    override fun post(notice: Notice) { posted += notice }
    override fun cancel(topic: Topic) = Unit
    override fun schedule(needed: Boolean) { scheduled = needed }
    override fun language() = "fr"
    override fun placed() = widget
    override fun redraw() { drawn++ }
}

internal val lost: (String) -> (FakeBcr.Call) -> Unit = { name ->
    { if (it.name == name) throw IOException("réponse perdue") }
}
