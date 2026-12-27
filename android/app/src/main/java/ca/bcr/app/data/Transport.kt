package ca.bcr.app.data

import java.io.IOException
import java.net.ConnectException
import java.net.NoRouteToHostException
import java.net.UnknownHostException
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLHandshakeException
import javax.net.ssl.SSLPeerUnverifiedException
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import okhttp3.Call
import okhttp3.Callback
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response

internal val BcrJson = Json { ignoreUnknownKeys = true }

internal class Reply(val status: Int, val body: String) {
    val ok: Boolean get() = status in 200..299
}

/**
 * Seule porte de sortie vers le serveur. L’hôte est fixé à la construction, les redirections
 * sont refusées et rien n’est relancé en silence : une demande peut modifier des données.
 */
internal class Transport(
    private val base: HttpUrl,
    private val key: String,
    private val http: OkHttpClient = client(),
) {
    suspend fun send(
        path: String,
        body: JsonObject,
        method: String = "POST",
        query: Pair<String, String>? = null,
        bearer: String? = null,
    ): Reply {
        val url = base.newBuilder().addPathSegments(path).apply {
            query?.let { (name, value) -> addQueryParameter(name, value) }
        }.build()
        val request = Request.Builder().url(url)
            .method(method, body.toString().toRequestBody(jsonType))
            .header("apikey", key)
            .header("Accept", "application/json")
            .apply { if (bearer != null) header("Authorization", "Bearer $bearer") }
            .build()
        return http.newCall(request).await()
    }

    /** Dépose un fichier du titulaire, ou l’efface si [jpeg] est nul. */
    suspend fun file(path: String, jpeg: ByteArray?, bearer: String): Reply {
        val request = Request.Builder().url(base.newBuilder().addPathSegments(path).build())
            .header("apikey", key).header("Authorization", "Bearer $bearer")
            .apply {
                if (jpeg == null) delete()
                else header("x-upsert", "true").header("Cache-Control", "max-age=3600").post(jpeg.toRequestBody(jpegType))
            }.build()
        return http.newBuilder().callTimeout(30, TimeUnit.SECONDS).build().newCall(request).await()
    }

    private suspend fun Call.await(): Reply = suspendCancellableCoroutine { waiting ->
        waiting.invokeOnCancellation { cancel() }
        enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) {
                if (waiting.isActive) waiting.resumeWithException(Failure.Offline(!e.beforeSending))
            }

            override fun onResponse(call: Call, response: Response) {
                val result = runCatching {
                    response.use {
                        val source = it.body.source()
                        if (source.request(MaxBytes + 1)) throw Failure.Format()
                        Reply(it.code, source.readUtf8())
                    }
                }
                if (!waiting.isActive) return
                result.fold({ waiting.resume(it) }) {
                    waiting.resumeWithException(it as? Failure ?: Failure.Offline(true))
                }
            }
        })
    }

    companion object {
        private val jsonType = "application/json".toMediaType()
        private val jpegType = "image/jpeg".toMediaType()
        private const val MaxBytes = 4L * 1024 * 1024

        fun client(timeoutMillis: Long = 15_000): OkHttpClient = OkHttpClient.Builder()
            .callTimeout(timeoutMillis, TimeUnit.MILLISECONDS)
            .retryOnConnectionFailure(false)
            .followRedirects(false)
            .followSslRedirects(false)
            .build()

        /** La connexion n’a jamais été établie : le serveur n’a rien reçu. */
        private val IOException.beforeSending: Boolean
            get() = this is UnknownHostException || this is ConnectException ||
                this is NoRouteToHostException || this is SSLHandshakeException ||
                this is SSLPeerUnverifiedException
    }
}
