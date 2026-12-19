import 'dart:async';

import 'package:just_audio/just_audio.dart';

/// Voz del karaoke en vivo: la música suena en el reproductor de siempre y
/// la voz en un segundo reproductor que lo sigue (play, pausa, saltos).
/// Así el volumen de la voz cambia al instante ([setVolume]), sin volver a
/// mezclar archivos ni recargar la canción.
///
/// El segundo reproductor no pide el foco de audio ni maneja
/// interrupciones: solo copia lo que hace el principal.
class LiveVoice {
  LiveVoice(this._main);

  final AudioPlayer _main;
  AudioPlayer? _voice;
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _drift;

  /// Diferencia máxima tolerada entre voz y música antes de corregir.
  static const maxDrift = Duration(milliseconds: 80);

  bool get running => _voice != null;

  /// Abre la voz ([path]) a [volume] (0-1) y empieza a seguir al principal.
  Future<void> start(String path, double volume) async {
    await stop();
    final v = AudioPlayer(
      handleInterruptions: false,
      handleAudioSessionActivation: false,
      androidApplyAudioAttributes: false,
    );
    try {
      await v.setFilePath(path, initialPosition: _main.position);
      await v.setVolume(volume);
    } catch (_) {
      await v.dispose();
      rethrow;
    }
    _voice = v;
    _subs
      ..add(_main.playerStateStream.listen(_follow))
      ..add(_main.positionDiscontinuityStream.listen((_) => _resync()));
    _drift = Timer.periodic(const Duration(seconds: 2), (_) => _checkDrift());
    _follow(_main.playerState);
  }

  /// Cambia el volumen de la voz: se oye enseguida.
  Future<void> setVolume(double volume) async {
    await _voice?.setVolume(volume.clamp(0.0, 1.0));
  }

  void _follow(PlayerState s) {
    final v = _voice;
    if (v == null) return;
    final run = s.playing && s.processingState == ProcessingState.ready;
    if (run && !v.playing) {
      unawaited(v.seek(_main.position));
      unawaited(v.play());
    } else if (!run && v.playing) {
      unawaited(v.pause());
    }
  }

  void _resync() {
    final v = _voice;
    if (v != null) unawaited(v.seek(_main.position));
  }

  void _checkDrift() {
    final v = _voice;
    if (v == null || !v.playing || !_main.playing) return;
    if ((v.position - _main.position).abs() > maxDrift) _resync();
  }

  /// Deja de sonar la voz y suelta el reproductor.
  Future<void> stop() async {
    _drift?.cancel();
    _drift = null;
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    final v = _voice;
    _voice = null;
    await v?.dispose();
  }
}
