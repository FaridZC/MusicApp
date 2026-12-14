package com.musicapp.music_app

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.Image
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.channel.ChannelInfoItem
import org.schabi.newpipe.extractor.localization.ContentCountry
import org.schabi.newpipe.extractor.localization.Localization
import org.schabi.newpipe.extractor.playlist.PlaylistInfo
import org.schabi.newpipe.extractor.search.SearchInfo
import org.schabi.newpipe.extractor.services.youtube.YoutubeParsingHelper
import org.schabi.newpipe.extractor.stream.DeliveryMethod
import org.schabi.newpipe.extractor.stream.Stream
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.StreamInfoItem
import java.util.concurrent.Executors

/**
 * Puente con NewPipe Extractor (la librería de la app NewPipe): obtiene los
 * enlaces de audio y video de YouTube, busca en YouTube Music (canciones y
 * artistas) y lee la "radio" de una canción. Se llama desde Dart por el canal
 * "musicapp/newpipe" (ver lib/features/music/data/newpipe_streams.dart).
 */
object NewPipeBridge {
    private const val CHANNEL = "musicapp/newpipe"
    // Hilos con pila grande: el intérprete de JavaScript (Rhino) que descifra
    // los enlaces de YouTube es muy recursivo, y en algunos celulares (p. ej.
    // Huawei) la pila normal se queda corta.
    private val executor = Executors.newFixedThreadPool(2) { task ->
        Thread(null, task, "newpipe", 8L * 1024 * 1024).apply { isDaemon = true }
    }
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var ready = false

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "streams" -> {
                    val id = call.argument<String>("id")
                    if (id == null) {
                        result.error("args", "Falta el id del video", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            val data = streams(id)
                            main.post { result.success(data) }
                        } catch (e: Throwable) {
                            val msg = "${e.javaClass.simpleName}: ${e.message}"
                            main.post { result.error("newpipe", msg, null) }
                        }
                    }
                }
                "musicSearch" -> {
                    val query = call.argument<String>("query")
                    val filter = call.argument<String>("filter") ?: "music_songs"
                    if (query == null) {
                        result.error("args", "Falta la búsqueda", null)
                        return@setMethodCallHandler
                    }
                    run(result) { musicSearch(query, filter) }
                }
                "suggestions" -> {
                    val query = call.argument<String>("query")
                    if (query == null) {
                        result.error("args", "Falta la búsqueda", null)
                        return@setMethodCallHandler
                    }
                    run(result) { suggestions(query) }
                }
                "radio" -> {
                    val id = call.argument<String>("id")
                    if (id == null) {
                        result.error("args", "Falta el id del video", null)
                        return@setMethodCallHandler
                    }
                    run(result) { radio(id) }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Ejecuta [work] fuera del hilo principal y devuelve el resultado a Dart. */
    private fun run(result: MethodChannel.Result, work: () -> Any?) {
        executor.execute {
            try {
                val data = work()
                main.post { result.success(data) }
            } catch (e: Throwable) {
                val msg = "${e.javaClass.simpleName}: ${e.message}"
                main.post { result.error("newpipe", msg, null) }
            }
        }
    }

    /**
     * Busca en YouTube Music. [filter]: "music_songs" (solo canciones, con la
     * portada del álbum) o "music_artists".
     */
    private fun musicSearch(query: String, filter: String): List<Map<String, Any?>> {
        init()
        val service = ServiceList.YouTube
        val handler = service.searchQHFactory.fromQuery(query, listOf(filter), "")
        val info = SearchInfo.getInfo(service, handler)
        return info.relatedItems.mapNotNull { item ->
            when (item) {
                is StreamInfoItem -> song(item)
                is ChannelInfoItem -> mapOf(
                    "type" to "artist",
                    "id" to item.url.substringAfterLast("/"),
                    "name" to item.name,
                    "thumb" to best(item.thumbnails),
                )
                else -> null
            }
        }
    }

    /** Sugerencias de búsqueda de YouTube mientras se escribe. */
    private fun suggestions(query: String): List<String> {
        init()
        return ServiceList.YouTube.suggestionExtractor.suggestionList(query).take(8)
    }

    /** "Radio" de YouTube Music: canciones parecidas a la canción [id]. */
    private fun radio(id: String): List<Map<String, Any?>> {
        init()
        val info = PlaylistInfo.getInfo(
            ServiceList.YouTube,
            "https://www.youtube.com/watch?v=$id&list=RDAMVM$id",
        )
        return info.relatedItems.mapNotNull(::song)
    }

    private fun song(item: StreamInfoItem): Map<String, Any?>? {
        val id = Regex("[?&]v=([\\w-]{11})").find(item.url)?.groupValues?.get(1)
            ?: return null
        return mapOf(
            "type" to "song",
            "id" to id,
            "title" to item.name,
            "artist" to item.uploaderName,
            "duration" to item.duration,
            "thumb" to best(item.thumbnails),
        )
    }

    private fun best(images: List<Image>): String? =
        images.maxByOrNull { it.height }?.url

    @Synchronized
    private fun init() {
        if (ready) return
        NewPipe.init(SimpleDownloader, Localization("es", "PE"), ContentCountry("PE"))
        ready = true
    }

    private fun streams(id: String): Map<String, Any?> {
        init()
        val info = StreamInfo.getInfo(
            ServiceList.YouTube,
            "https://www.youtube.com/watch?v=$id",
        )
        val audio = info.audioStreams
            .filter(::playable)
            .sortedByDescending { it.averageBitrate }
            .map {
                mapOf(
                    "url" to it.content,
                    "mime" to it.format?.mimeType,
                    "bitrate" to it.averageBitrate,
                    "headers" to headersFor(it.content),
                )
            }
        // Video con sonido incluido (lo que NewPipe llama "video streams").
        val video = info.videoStreams
            .filter { playable(it) && !it.isVideoOnly }
            .sortedByDescending { it.height }
            .map {
                mapOf(
                    "url" to it.content,
                    "mime" to it.format?.mimeType,
                    "height" to it.height,
                    "headers" to headersFor(it.content),
                )
            }
        return mapOf(
            "audio" to audio,
            "video" to video,
            "duration" to info.duration,
        )
    }

    private fun playable(s: Stream) =
        s.isUrl && s.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP

    /** Algunos enlaces solo funcionan con el mismo "navegador" que los pidió. */
    private fun headersFor(url: String): Map<String, String> {
        val ua = if (YoutubeParsingHelper.isVisionOsStreamingUrl(url)) {
            YoutubeParsingHelper.getVisionOsUserAgent(null)
        } else {
            SimpleDownloader.USER_AGENT
        }
        return mapOf("User-Agent" to ua)
    }
}
