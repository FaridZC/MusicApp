package com.musicapp.music_app

import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import java.net.HttpURLConnection
import java.net.URL

/** Cliente HTTP mínimo que NewPipe Extractor usa para hablar con YouTube. */
object SimpleDownloader : Downloader() {
    // El mismo "navegador" que usa la app NewPipe.
    const val USER_AGENT =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"

    override fun execute(request: Request): Response {
        val url = request.url()
        val conn = URL(url).openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = 20_000
            conn.readTimeout = 30_000
            conn.requestMethod = request.httpMethod()
            conn.setRequestProperty("User-Agent", USER_AGENT)
            for ((name, values) in request.headers()) {
                if (values.isEmpty()) continue
                conn.setRequestProperty(name, values.first())
                for (v in values.drop(1)) conn.addRequestProperty(name, v)
            }
            val body = request.dataToSend()
            if (body != null) {
                conn.doOutput = true
                conn.setFixedLengthStreamingMode(body.size)
                conn.outputStream.use { it.write(body) }
            }
            val code = conn.responseCode
            if (code == 429) throw ReCaptchaException("reCaptcha Challenge requested", url)
            val stream = if (code >= 400) conn.errorStream else conn.inputStream
            val text = stream?.use { it.readBytes().toString(Charsets.UTF_8) }
            val headers = conn.headerFields.filterKeys { it != null }
            return Response(code, conn.responseMessage, headers, text, conn.url.toString())
        } finally {
            conn.disconnect()
        }
    }
}
