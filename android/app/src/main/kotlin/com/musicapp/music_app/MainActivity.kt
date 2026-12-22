package com.musicapp.music_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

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

    /// Atrás en la pantalla principal: la app pasa a segundo plano (como
    /// Spotify) en vez de cerrarse. Así, cuando la pantalla se destruye, es
    /// porque se cerró la app desde recientes.
    override fun popSystemNavigator(): Boolean {
        moveTaskToBack(true)
        return true
    }

    /// Cerrar la app desde recientes: algunas capas (EMUI de Huawei, "Cerrar
    /// todas") no avisan al servicio de audio (onTaskRemoved) y la música
    /// seguía. Aquí se le pide a Dart que la detenga.
    override fun onDestroy() {
        if (!isChangingConfigurations) {
            flutterEngine?.dartExecutor?.binaryMessenger?.let {
                MethodChannel(it, "musicapp/app").invokeMethod("closed", null)
            }
            // Ícono elegido en Ajustes que quedó pendiente.
            AppIconBridge.applyPending(this)
        }
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NewPipeBridge.register(this, flutterEngine.dartExecutor.binaryMessenger)
        KaraokeBridge.register(flutterEngine.dartExecutor.binaryMessenger)
        CrashLog.register(this, flutterEngine.dartExecutor.binaryMessenger)
        AppIconBridge.register(this, flutterEngine.dartExecutor.binaryMessenger)
        // ¿Es una TV? (Android TV / Google TV). Ver lib/core/tv.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "musicapp/app")
            .setMethodCallHandler { call, result ->
                if (call.method == "isTv") {
                    result.success(packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK))
                } else {
                    result.notImplemented()
                }
            }
    }
}
