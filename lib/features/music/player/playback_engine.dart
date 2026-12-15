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

  Future<void> load(Track track, {bool autoplay = true, Duration? at});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);

  /// Detiene todo y quita la notificación (al cerrar el mini reproductor).
  Future<void> close();

  /// Vista del reproductor. Algunas fuentes (YouTube) exigen que se vea.
  Widget buildView(BuildContext context);

  /// True si el motor muestra video (reproductor de YouTube en la web). Si
  /// es false, el reproductor dibuja solo la portada cuadrada del álbum.
  bool get showsVideo;

  /// Motivo por el que no suena la canción actual (null si suena bien).
  ValueListenable<String?> get problem;

  void dispose();
}

/// Motores que reciben "siguiente/anterior" desde fuera de la app
/// (notificación, pantalla de bloqueo, audífonos Bluetooth).
abstract interface class RemoteControls {
  /// +1 = siguiente, -1 = anterior.
  Stream<int> get remoteSkips;

  /// Toques en el corazón (Favoritos) de la notificación.
  Stream<void> get remoteFavorite;

  /// Muestra el corazón de la notificación lleno (true) o vacío.
  void showFavorite(bool value);
}
