package com.musicapp.music_app

// "Código anti-bots" (PO token) de YouTube. Sin él, YouTube corta el audio a
// los pocos segundos o lo rechaza. Se genera igual que en la app NewPipe
// (app/src/main/java/org/schabi/newpipe/util/potoken, licencia GPLv3): un
// WebView invisible corre BotGuard (el script de YouTube) y entrega el código,
// que NewPipe Extractor agrega solo a los enlaces del audio.

import android.annotation.SuppressLint
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.util.Log
import android.webkit.ConsoleMessage
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebView
import org.json.JSONArray
import org.json.JSONObject
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.services.youtube.InnertubeClientRequestInfo
import org.schabi.newpipe.extractor.services.youtube.PoTokenProvider
import org.schabi.newpipe.extractor.services.youtube.PoTokenResult
import org.schabi.newpipe.extractor.services.youtube.YoutubeParsingHelper
import java.time.Instant
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit

class PoTokenException(message: String) : Exception(message)

/** El WebView del sistema es muy viejo o está roto: no sirve para esto. */
class BadWebViewException(message: String) : Exception(message)

/** Entrega los códigos a NewPipe Extractor (ver [NewPipeBridge]). */
object PoTokenProviderImpl : PoTokenProvider {
    private const val TAG = "PoToken"
    lateinit var context: Context
    private var webViewBroken = false

    /** Cómo le fue la última vez (se muestra en el diagnóstico del reproductor). */
    @Volatile var status = "todavía no se pidió"

    private val lock = Any()
    private var visitorData: String? = null
    private var streamingPot: String? = null
    private var generator: PoTokenWebView? = null

    override fun getWebClientPoToken(videoId: String): PoTokenResult? {
        if (webViewBroken) return null
        if (!::context.isInitialized) {
            status = "sin contexto de Android"
            return null
        }
        return try {
            webClientPoToken(videoId, forceRecreate = false).also {
                status = "ok (player ${it.playerRequestPoToken.length} car., " +
                    "streaming ${it.streamingDataPoToken?.length ?: 0} car.)"
            }
        } catch (e: BadWebViewException) {
            Log.e(TAG, "WebView roto, sin código anti-bots", e)
            status = "WebView roto: ${e.message}"
            webViewBroken = true
            null
        } catch (e: Exception) {
            // Sin código igual se intenta: mejor un enlace que falle que ninguno.
            Log.e(TAG, "No se pudo generar el código anti-bots", e)
            status = "error: ${e.javaClass.simpleName}: ${e.message}"
            null
        }
    }

    private fun webClientPoToken(videoId: String, forceRecreate: Boolean): PoTokenResult {
        val (gen, visitor, streaming, recreated) = synchronized(lock) {
            val recreate = generator == null || forceRecreate || generator!!.isExpired()
            if (recreate) {
                val info = InnertubeClientRequestInfo.ofWebClient()
                info.clientInfo.clientVersion = YoutubeParsingHelper.getClientVersion()
                visitorData = YoutubeParsingHelper.getVisitorDataFromInnertube(
                    info,
                    NewPipe.getPreferredLocalization(),
                    NewPipe.getPreferredContentCountry(),
                    YoutubeParsingHelper.getYouTubeHeaders(),
                    YoutubeParsingHelper.YOUTUBEI_V1_URL,
                    null,
                    false
                )
                generator?.let { old -> Handler(Looper.getMainLooper()).post { old.close() } }
                generator = PoTokenWebView.create(context)
                // El código del "streaming" se genera una sola vez y antes que los demás.
                streamingPot = generator!!.generatePoToken(visitorData!!)
            }
            Quad(generator!!, visitorData!!, streamingPot!!, recreate)
        }
        val playerPot = try {
            gen.generatePoToken(videoId)
        } catch (e: Exception) {
            if (recreated || e is BadWebViewException) throw e
            // Se perdió el WebView (p. ej. la app estuvo en segundo plano): de nuevo.
            Log.e(TAG, "Falló el código anti-bots, reintentando", e)
            return webClientPoToken(videoId, forceRecreate = true)
        }
        return PoTokenResult(visitor, playerPot, streaming)
    }

    private data class Quad<A, B, C, D>(val a: A, val b: B, val c: C, val d: D)
}

/** WebView invisible que corre BotGuard. Se usa siempre desde hilos de fondo. */
@SuppressLint("SetJavaScriptEnabled")
class PoTokenWebView private constructor(context: Context) {
    private val webView = WebView(context)
    private val ready = CompletableFuture<Unit>()
    private val pending = mutableMapOf<String, CompletableFuture<String>>()
    private var expiration: Instant = Instant.MIN

    init {
        val settings = webView.settings
        settings.javaScriptEnabled = true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) settings.safeBrowsingEnabled = false
        settings.userAgentString = USER_AGENT
        settings.blockNetworkLoads = true // el WebView no necesita internet
        webView.addJavascriptInterface(this, JS_INTERFACE)
        webView.webChromeClient = object : WebChromeClient() {
            override fun onConsoleMessage(m: ConsoleMessage): Boolean {
                if (m.message().contains("Uncaught")) {
                    val e = BadWebViewException("${m.message()} (${m.lineNumber()})")
                    fail(e)
                    failAll(e)
                }
                return super.onConsoleMessage(m)
            }
        }
    }

    private fun load(context: Context) {
        val html = context.assets.open("po_token.html").bufferedReader().use { it.readText() }
        webView.loadDataWithBaseURL(
            "https://www.youtube.com",
            html.replaceFirst("</script>", "\n$JS_INTERFACE.downloadAndRunBotguard()</script>"),
            "text/html",
            "utf-8",
            null
        )
    }

    @JavascriptInterface
    fun downloadAndRunBotguard() {
        request("https://www.youtube.com/api/jnn/v1/Create", "[ \"$REQUEST_KEY\" ]") { body ->
            val data = parseChallengeData(body)
            webView.evaluateJavascript(
                """try {
                    data = $data
                    runBotGuard(data).then(function (result) {
                        this.webPoSignalOutput = result.webPoSignalOutput
                        $JS_INTERFACE.onRunBotguardResult(result.botguardResponse)
                    }, function (error) {
                        $JS_INTERFACE.onJsInitializationError(error + "\n" + error.stack)
                    })
                } catch (error) {
                    $JS_INTERFACE.onJsInitializationError(error + "\n" + error.stack)
                }""",
                null
            )
        }
    }

    @JavascriptInterface
    fun onJsInitializationError(error: String) = fail(jsError(error))

    @JavascriptInterface
    fun onRunBotguardResult(botguardResponse: String) {
        request(
            "https://www.youtube.com/api/jnn/v1/GenerateIT",
            "[ \"$REQUEST_KEY\", \"$botguardResponse\" ]"
        ) { body ->
            val json = JSONArray(body)
            val token = base64ToU8(json.getString(0))
            // 10 minutos de margen antes de que venza.
            expiration = Instant.now().plusSeconds(json.getLong(1) - 600)
            webView.evaluateJavascript("this.integrityToken = $token") { ready.complete(Unit) }
        }
    }

    /** Código para [identifier] (id del video o visitorData). Bloquea hasta 20 s. */
    fun generatePoToken(identifier: String): String {
        val future = CompletableFuture<String>()
        synchronized(pending) { pending[identifier] = future }
        onMain {
            webView.evaluateJavascript(
                """try {
                    identifier = "$identifier"
                    u8Identifier = ${newUint8Array(identifier.toByteArray())}
                    poTokenU8 = obtainPoToken(webPoSignalOutput, integrityToken, u8Identifier)
                    poTokenU8String = ""
                    for (i = 0; i < poTokenU8.length; i++) {
                        if (i != 0) poTokenU8String += ","
                        poTokenU8String += poTokenU8[i]
                    }
                    $JS_INTERFACE.onObtainPoTokenResult(identifier, poTokenU8String)
                } catch (error) {
                    $JS_INTERFACE.onObtainPoTokenError(identifier, error + "\n" + error.stack)
                }""",
                null
            )
        }
        return unwrap { future.get(20, TimeUnit.SECONDS) }
    }

    @JavascriptInterface
    fun onObtainPoTokenError(identifier: String, error: String) {
        take(identifier)?.completeExceptionally(jsError(error))
    }

    @JavascriptInterface
    fun onObtainPoTokenResult(identifier: String, poTokenU8: String) {
        val future = take(identifier) ?: return
        try {
            val bytes = poTokenU8.split(",").map { it.trim().toInt().toByte() }.toByteArray()
            val b64 = Base64.encodeToString(bytes, Base64.NO_WRAP)
                .replace("+", "-")
                .replace("/", "_")
            future.complete(b64)
        } catch (t: Throwable) {
            future.completeExceptionally(t)
        }
    }

    fun isExpired(): Boolean = Instant.now().isAfter(expiration)

    fun close() {
        webView.clearHistory()
        webView.clearCache(true)
        webView.loadUrl("about:blank")
        webView.onPause()
        webView.removeAllViews()
        webView.destroy()
    }

    private fun take(identifier: String) = synchronized(pending) { pending.remove(identifier) }

    private fun failAll(e: Exception) {
        val all = synchronized(pending) { pending.values.toList().also { pending.clear() } }
        all.forEach { it.completeExceptionally(e) }
    }

    private fun fail(e: Throwable) {
        if (ready.completeExceptionally(e)) onMain { close() }
    }

    /** POST a los servicios de BotGuard en un hilo de fondo; [handle] corre en el principal. */
    private fun request(url: String, data: String, handle: (String) -> Unit) {
        Thread {
            try {
                val response = SimpleDownloader.post(
                    url,
                    mapOf(
                        "User-Agent" to listOf(USER_AGENT),
                        "Accept" to listOf("application/json"),
                        "Content-Type" to listOf("application/json+protobuf"),
                        "x-goog-api-key" to listOf(GOOGLE_API_KEY),
                        "x-user-agent" to listOf("grpc-web-javascript/0.1")
                    ),
                    data.toByteArray()
                )
                if (response.responseCode() != 200) {
                    fail(PoTokenException("BotGuard respondió ${response.responseCode()}"))
                    return@Thread
                }
                val body = response.responseBody()
                onMain {
                    try {
                        handle(body)
                    } catch (e: Exception) {
                        fail(e)
                    }
                }
            } catch (e: Exception) {
                fail(e)
            }
        }.start()
    }

    companion object {
        // Claves públicas de BotGuard (las mismas que usa NewPipe).
        private const val GOOGLE_API_KEY = "AIzaSyDyT5W0Jh49F30Pqqtyfdf7pDLFKLJoAnw" // NOSONAR
        private const val REQUEST_KEY = "O43z0dpjhgX20SCx4KAo"
        private const val USER_AGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) " +
            "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.3"
        private const val JS_INTERFACE = "PoTokenWebView"

        /** Crea el WebView, corre BotGuard y espera el integrityToken (hasta 30 s). */
        fun create(context: Context): PoTokenWebView {
            val created = CompletableFuture<PoTokenWebView>()
            onMain {
                try {
                    val wv = PoTokenWebView(context.applicationContext)
                    created.complete(wv)
                    wv.load(context.applicationContext)
                } catch (e: Throwable) {
                    created.completeExceptionally(e)
                }
            }
            val wv = unwrap { created.get(10, TimeUnit.SECONDS) }
            unwrap { wv.ready.get(30, TimeUnit.SECONDS) }
            return wv
        }

        private fun onMain(block: () -> Unit) {
            Handler(Looper.getMainLooper()).post(block)
        }

        private fun <T> unwrap(block: () -> T): T = try {
            block()
        } catch (e: java.util.concurrent.ExecutionException) {
            throw (e.cause as? Exception) ?: e
        }

        private fun jsError(error: String): Exception =
            if (error.contains("SyntaxError")) BadWebViewException(error) else PoTokenException(error)

        /** Datos del reto de BotGuard (respuesta de Create) como objeto de JavaScript. */
        fun parseChallengeData(raw: String): String {
            val scrambled = JSONArray(raw)
            val challenge = if (scrambled.length() > 1 && scrambled.opt(1) is String) {
                val bytes = base64ToBytes(scrambled.getString(1)).map { (it + 97).toByte() }
                JSONArray(bytes.toByteArray().decodeToString())
            } else {
                scrambled.getJSONArray(0)
            }
            fun firstString(index: Int): Any {
                val arr = challenge.optJSONArray(index) ?: return JSONObject.NULL
                for (i in 0 until arr.length()) if (arr.opt(i) is String) return arr.getString(i)
                return JSONObject.NULL
            }
            return JSONObject()
                .put("messageId", challenge.getString(0))
                .put(
                    "interpreterJavascript",
                    JSONObject()
                        .put("privateDoNotAccessOrElseSafeScriptWrappedValue", firstString(1))
                        .put("privateDoNotAccessOrElseTrustedResourceUrlWrappedValue", firstString(2))
                )
                .put("interpreterHash", challenge.getString(3))
                .put("program", challenge.getString(4))
                .put("globalName", challenge.getString(5))
                .put("clientExperimentsStateBlob", challenge.getString(7))
                .toString()
        }

        private fun base64ToU8(base64: String) = newUint8Array(base64ToBytes(base64))

        private fun newUint8Array(contents: ByteArray) =
            "new Uint8Array([" + contents.joinToString(",") { (it.toInt() and 0xff).toString() } + "])"

        private fun base64ToBytes(base64: String): ByteArray = try {
            Base64.decode(
                base64.replace('-', '+').replace('_', '/').replace('.', '='),
                Base64.DEFAULT
            )
        } catch (e: IllegalArgumentException) {
            throw PoTokenException("No se pudo leer el base64")
        }
    }
}
