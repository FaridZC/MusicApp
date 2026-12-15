import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart' as yt;

import '../data/music_source.dart';
import 'playback_engine.dart';

/// Motor que usa el reproductor oficial de YouTube (IFrame).
/// Funciona en web, Android e iOS.
class YoutubeEngine implements PlaybackEngine {
  YoutubeEngine()
    : _controller = yt.YoutubePlayerController(
        params: const yt.YoutubePlayerParams(
          showControls: false,
          showFullscreenButton: false,
          enableCaption: false,
          showVideoAnnotations: false,
          strictRelatedVideos: true,
          interfaceLanguage: 'es',
          videoStateUpdateInterval: 250,
          pointerEvents: yt.PointerEvents.none,
        ),
      ) {
    _sub = _controller.stream.listen((v) {
      if (v.hasError) {
        error.value = switch (v.error) {
          yt.YoutubeError.notEmbeddable ||
          yt.YoutubeError.sameAsNotEmbeddable ||
          yt.YoutubeError.sameAsNotEmbeddable2 =>
            'El dueño de este video no permite verlo fuera de YouTube.',
          _ => 'YouTube no pudo mostrar este video (${v.error.name}).',
        };
      }
      final s = switch (v.playerState) {
        yt.PlayerState.playing => EngineStatus.playing,
        yt.PlayerState.paused => EngineStatus.paused,
        yt.PlayerState.buffering => EngineStatus.buffering,
        yt.PlayerState.ended => EngineStatus.ended,
        _ => EngineStatus.idle,
      };
      _status.add(s);
      if (s == EngineStatus.playing) {
        final d = _controller.metadata.duration;
        if (d > Duration.zero) _duration.add(d);
      }
    });
  }

  final yt.YoutubePlayerController _controller;
  late final StreamSubscription<yt.YoutubePlayerValue> _sub;
  final _status = StreamController<EngineStatus>.broadcast();
  final _duration = StreamController<Duration>.broadcast();

  /// Motivo por el que no se puede ver el video (null si va bien).
  final error = ValueNotifier<String?>(null);

  @override
  Stream<EngineStatus> get status => _status.stream;

  @override
  Stream<Duration> get position =>
      _controller.videoStateStream.map((s) => s.position);

  @override
  Stream<Duration> get duration => _duration.stream;

  @override
  Future<void> load(Track track, {bool autoplay = true, Duration? at}) {
    error.value = null;
    final start = (at?.inMilliseconds ?? 0) / 1000;
    return autoplay
        ? _controller.loadVideoById(
            videoId: track.sourceId,
            startSeconds: start,
          )
        : _controller.cueVideoById(
            videoId: track.sourceId,
            startSeconds: start,
          );
  }

  /// Detiene el video (al pasar a modo audio).
  Future<void> stop() => _controller.stopVideo();

  @override
  Future<void> close() => _controller.stopVideo();

  @override
  Future<void> play() => _controller.playVideo();

  @override
  Future<void> pause() => _controller.pauseVideo();

  @override
  Future<void> seek(Duration position) => _controller.seekTo(
    seconds: position.inMilliseconds / 1000,
    allowSeekAhead: true,
  );

  @override
  bool get showsVideo => true;

  @override
  ValueListenable<String?> get problem => error;

  @override
  Widget buildView(BuildContext context) => yt.YoutubePlayer(
    controller: _controller,
    aspectRatio: 16 / 9,
    backgroundColor: Colors.black,
    enableFullScreenOnVerticalDrag: false,
    keepAlive: true,
  );

  @override
  void dispose() {
    _sub.cancel();
    error.dispose();
    _status.close();
    _duration.close();
    _controller.close();
  }
}

/// Motor de reserva para escritorio (Windows/Linux), donde el reproductor de
/// YouTube embebido aún no está disponible.
class UnsupportedEngine implements PlaybackEngine {
  @override
  Stream<EngineStatus> get status => const Stream.empty();
  @override
  Stream<Duration> get position => const Stream.empty();
  @override
  Stream<Duration> get duration => const Stream.empty();
  @override
  Future<void> load(Track track, {bool autoplay = true, Duration? at}) async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> close() async {}
  static final _noProblem = ValueNotifier<String?>(null);
  @override
  bool get showsVideo => true;
  @override
  ValueListenable<String?> get problem => _noProblem;
  @override
  Widget buildView(BuildContext context) => const ColoredBox(
    color: Colors.black,
    child: Center(
      child: Padding(
        padding: EdgeInsets.all(12),
        child: Text(
          'El reproductor aún no está disponible en esta plataforma. '
          'Usa la versión web o Android.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white),
        ),
      ),
    ),
  );
  @override
  void dispose() {}
}
