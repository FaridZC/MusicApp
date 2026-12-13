package com.musicapp.music_app

import android.content.Context
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter

/**
 * Guarda el error si la app se cierra de golpe (por ejemplo, en un celular
 * que rechaza la notificación de música) para mostrarlo al volver a abrirla.
 * Así se puede copiar y enviar sin conectar el celular a una computadora.
 * Dart lo lee por el canal "musicapp/crash" (lib/core/crash_report.dart).
 */
object CrashLog {
    private const val CHANNEL = "musicapp/crash"
    private const val FILE = "ultimo_cierre.txt"
    @Volatile private var installed = false

    fun install(context: Context) {
        if (installed) return
        installed = true
        val file = File(context.applicationContext.filesDir, FILE)
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                val trace = StringWriter().also { error.printStackTrace(PrintWriter(it)) }
                file.writeText(
                    "${Build.MANUFACTURER} ${Build.MODEL} · Android ${Build.VERSION.RELEASE} " +
                        "(API ${Build.VERSION.SDK_INT})\nHilo: ${thread.name}\n\n" +
                        trace.toString().take(12000)
                )
            } catch (_: Throwable) {
            }
            previous?.uncaughtException(thread, error)
        }
    }

    fun register(context: Context, messenger: BinaryMessenger) {
        val file = File(context.applicationContext.filesDir, FILE)
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "last" -> result.success(
                    if (file.exists()) file.readText().also { file.delete() } else null
                )
                else -> result.notImplemented()
            }
        }
    }
}
