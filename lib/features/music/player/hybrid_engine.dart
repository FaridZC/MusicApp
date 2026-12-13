import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../data/music_source.dart';
import 'audio_engine.dart';
import 'playback_engine.dart';
import 'youtube_engine.dart';

/// Motor del celular que alterna entre **audio** (sigue con la pantalla
/// apagada) y **video** (reproductor de YouTube, sin cuota).
///
/// Si el audio de una canción no se puede abrir, pasa solo a video para que
/// la música no se corte; y si el video no se puede ver, pasa a audio.
class HybridEngine implements PlaybackEngine, RemoteControls, MediaModeSwitch {
  HybridEngine({required this.audio, required this.video}) {
    _subs
      ..add(audio.status.listen((s) => _forward(MediaMode.audio, _status, s)))
      ..add(video.status.listen((s) => _forward(MediaMode.video, _status, s)))
      ..add(audio.position.listen((p) => _onPosition(MediaMode.audio, p)))
      ..add(video.position.listen((p) => _onPosition(MediaMode.video, p)))
      ..add(
        audio.duration.listen((d) => _forward(MediaMode.audio, _duration, d)),
      )
      ..add(
        video.duration.listen((d) => _forward(MediaMode.video, _duration, d)),
      );
    video.error.addListener(_onVideoError);
  }

  final AudioEngine audio;
  final YoutubeEngine video;

  final _status = StreamController<EngineStatus>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _subs = <StreamSubscription<dynamic>>[];

  final _mode = ValueNotifier(MediaMode.audio);
  final _available = ValueNotifier((audio: true, video: true));
  final _problem = ValueNotifier<String?>(null);

  /// Lo que eligió la persona; se mantiene para las siguientes canciones.
  MediaMode _preferred = MediaMode.audio;
  Track? _track;
  int _loadId = 0;
  Duration _lastPosition = Duration.zero;

  @override
  ValueListenable<MediaMode> get mode => _mode;
  @override
  ValueListenable<({bool audio, bool video})> get available => _available;
  @override
  ValueListenable<String?> get problem => _problem;

  @override
  Stream<EngineStatus> get status => _status.stream;
  @override
  Stream<Duration> get position => _position.stream;
  @override
  Stream<Duration> get duration => _duration.stream;
  @override
  Stream<int> get remoteSkips => audio.remoteSkips;

  void _forward<T>(MediaMode from, StreamController<T> to, T value) {
    if (_mode.value == from && !to.isClosed) to.add(value);
  }

  void _onPosition(MediaMode from, Duration p) {
    if (_mode.value != from) return;
    _lastPosition = p;
    if (!_position.isClosed) _position.add(p);
  }

  @override
  Future<void> load(Track track, {bool autoplay = true}) async {
    final id = ++_loadId;
    _track = track;
    _lastPosition = Duration.zero;
    _available.value = (audio: true, video: true);
    _problem.value = null;
    await _start(id, _preferred, autoplay: autoplay);
  }

  Future<void> _start(
    int id,
    MediaMode mode, {
    bool autoplay = true,
    Duration? at,
  }) async {
    final track = _track;
    if (track == null) return;
    _mode.value = mode;
    audio.active = mode == MediaMode.audio;
    if (mode == MediaMode.audio) {
      await video.stop();
      await audio.load(track, autoplay: autoplay, at: at);
      if (id != _loadId || audio.error.value == null) return;
      // El audio no abrió: probamos con el video.
      _available.value = (audio: false, video: _available.value.video);
      if (_available.value.video) {
        await _start(id, MediaMode.video, autoplay: autoplay, at: at);
      } else {
        _giveUp();
      }
    } else {
      await audio.stop();
      await video.load(track, autoplay: autoplay, at: at);
    }
  }

  void _onVideoError() {
    if (video.error.value == null) return;
    _available.value = (audio: _available.value.audio, video: false);
    if (_mode.value != MediaMode.video) return;
    if (_available.value.audio) {
      _start(_loadId, MediaMode.audio, at: _lastPosition);
    } else {
      _giveUp();
    }
  }

  void _giveUp() {
    _problem.value = [
      audio.error.value,
      video.error.value,
    ].whereType<String>().join('\n');
    if (!_status.isClosed) _status.add(EngineStatus.paused);
  }

  @override
  Future<void> setMode(MediaMode mode) async {
    final ok = mode == MediaMode.audio
        ? _available.value.audio
        : _available.value.video;
    if (!ok || mode == _mode.value) return;
    _preferred = mode;
    await _start(_loadId, mode, at: _lastPosition);
  }

  PlaybackEngine get _active => _mode.value == MediaMode.audio ? audio : video;

  @override
  Future<void> play() => _active.play();

  @override
  Future<void> pause() => _active.pause();

  @override
  Future<void> seek(Duration position) => _active.seek(position);

  @override
  Widget buildView(BuildContext context) {
    // Las dos vistas se quedan montadas (el reproductor de YouTube no debe
    // destruirse al cambiar de modo); solo se muestra la del modo actual.
    final audioView = audio.buildView(context);
    final videoView = video.buildView(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ValueListenableBuilder(
          valueListenable: _mode,
          builder: (_, mode, _) => IndexedStack(
            index: mode == MediaMode.audio ? 0 : 1,
            sizing: StackFit.expand,
            children: [audioView, videoView],
          ),
        ),
        ValueListenableBuilder(
          valueListenable: _problem,
          builder: (_, problem, _) => problem == null
              ? const SizedBox.shrink()
              : ColoredBox(
                  color: Colors.black87,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        problem,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.fade,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    video.error.removeListener(_onVideoError);
    for (final s in _subs) {
      s.cancel();
    }
    _status.close();
    _position.close();
    _duration.close();
    _mode.dispose();
    _available.dispose();
    _problem.dispose();
    audio.dispose();
    video.dispose();
  }
}
