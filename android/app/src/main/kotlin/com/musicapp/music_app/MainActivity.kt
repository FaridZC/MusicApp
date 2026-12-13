package com.musicapp.music_app

import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

// AudioServiceActivity permite que la música siga sonando en segundo plano.
class MainActivity : AudioServiceActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        CrashLog.install(this)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NewPipeBridge.register(flutterEngine.dartExecutor.binaryMessenger)
        CrashLog.register(this, flutterEngine.dartExecutor.binaryMessenger)
    }
}
