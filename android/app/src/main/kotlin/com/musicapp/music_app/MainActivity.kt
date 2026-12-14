package com.musicapp.music_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

// AudioServiceActivity permite que la música siga sonando en segundo plano.
class MainActivity : AudioServiceActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        CrashLog.install(this)
        super.onCreate(savedInstanceState)
        createPushChannels()
    }

    /// Canales de los avisos push (el usuario puede apagar cada uno en los
    /// ajustes de Android). Los ids coinciden con supabase/functions/send-push.
    private fun createPushChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannel(
            NotificationChannel("mensajes", "Mensajes", NotificationManager.IMPORTANCE_HIGH),
        )
        manager.createNotificationChannel(
            NotificationChannel(
                "actividad",
                "Seguidores, me gusta y comentarios",
                NotificationManager.IMPORTANCE_DEFAULT,
            ),
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NewPipeBridge.register(flutterEngine.dartExecutor.binaryMessenger)
        CrashLog.register(this, flutterEngine.dartExecutor.binaryMessenger)
    }
}
