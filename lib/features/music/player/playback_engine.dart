import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../data/music_source.dart';

enum EngineStatus { idle, buffering, playing, paused, ended }

/// Lo que reproduce el audio/video de una fuente concreta.
///
/// El [PlayerController] (cola, aleatorio, repetir, temporizador) solo habla
/// con esta interfaz, así que al cambiar de fuente solo se cambia el motor.
abstract class PlaybackEngine {
  Stream<EngineStatus> get status;
  Stream<Duration> get position;

  /// Duración que informa el motor, por si la canción no la traía.
  Stream<Duration> get duration;

  Future<void> load(Track track, {bool autoplay = true});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);

  /// Vista del reproductor. Algunas fuentes (YouTube) exigen que se vea.
  Widget buildView(BuildContext context);

  void dispose();
}

/// Motores que reciben "siguiente/anterior" desde fuera de la app
/// (notificación, pantalla de bloqueo, audífonos Bluetooth).
abstract interface class RemoteControls {
  /// +1 = siguiente, -1 = anterior.
  Stream<int> get remoteSkips;
}

/// Cómo se reproduce una canción: solo sonido o con video.
enum MediaMode { audio, video }

/// Motores que pueden alternar entre audio y video ([HybridEngine]).
abstract interface class MediaModeSwitch {
  /// Modo actual.
  ValueListenable<MediaMode> get mode;

  /// Qué modos funcionan para la canción actual. Si uno no funciona, su
  /// botón se ve opaco y no hace nada.
  ValueListenable<({bool audio, bool video})> get available;

  /// Motivo si la canción no se puede reproducir de ninguna forma.
  ValueListenable<String?> get problem;

  Future<void> setMode(MediaMode mode);
}
