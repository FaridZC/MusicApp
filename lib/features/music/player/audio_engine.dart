import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../data/music_source.dart';
import 'playback_engine.dart';

/// Servicio de Android que mantiene la música sonando en segundo plano y con
/// la pantalla apagada, y muestra la notificación con los controles.
/// Se crea una sola vez en `main()` con [BackgroundAudio.start].
class BackgroundAudio extends BaseAudioHandler with SeekHandler {
  BackgroundAudio._() {
    player.playbackEventStream.listen(
      (_) => _broadcast(),
      onError: (Object _, StackTrace _) => _broadcast(),
    );
    player.playingStream.listen((_) => _broadcast());
  }

  static Future<BackgroundAudio> start() async {
    final session = await AudioSession.instance;
    // Pausa en llamadas y baja el volumen con otras notificaciones.
    await session.configure(const AudioSessionConfiguration.music());
    return AudioService.init(
      builder: BackgroundAudio._,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.musicapp.music_app.audio',
        androidNotificationChannelName: 'Música',
        // La notificación sigue al pausar, así el sistema (EMUI de Huawei,
        // por ejemplo) no cierra la app mientras está en pausa.
        androidStopForegroundOnPause: false,
      ),
    );
  }

  final player = AudioPlayer();

  final _skips = StreamController<int>.broadcast();

  /// +1 = siguiente, -1 = anterior (botones de la notificación, audífonos).
  Stream<int> get skips => _skips.stream;

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> stop() => player.pause();

  @override
  Future<void> skipToNext() async => _skips.add(1);

  @override
  Future<void> skipToPrevious() async => _skips.add(-1);

  void _broadcast() {
    final playing = player.playing;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (player.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: playing,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
      ),
    );
  }
}

/// Motor de solo audio para el "modo personal": reproduce el audio de
/// YouTube directamente (sin el reproductor de video), así que sigue sonando
/// con la pantalla apagada o en otra app.
class AudioEngine implements PlaybackEngine, RemoteControls {
  AudioEngine(this._bg, this._resolveUrl) {
    _subs.add(_player.playerStateStream.listen(_onState));
    _subs.add(_player.errorStream.listen((_) => _recover()));
  }

  final BackgroundAudio _bg;

  /// Convierte el id del video en el enlace del audio.
  final Future<Uri> Function(String videoId) _resolveUrl;

  final _status = StreamController<EngineStatus>.broadcast();
  final _subs = <StreamSubscription<dynamic>>[];
  final _artwork = ValueNotifier<String?>(null);
  Track? _current;
  int _loadId = 0;
  bool _retried = false;

  AudioPlayer get _player => _bg.player;

  @override
  Stream<EngineStatus> get status => _status.stream;

  @override
  Stream<Duration> get position => _player.positionStream;

  @override
  Stream<Duration> get duration =>
      _player.durationStream.where((d) => d != null).cast<Duration>();

  @override
  Stream<int> get remoteSkips => _bg.skips;

  @override
  Future<void> load(Track track, {bool autoplay = true}) async {
    final id = ++_loadId;
    _current = track;
    _retried = false;
    _artwork.value = track.artworkUrl;
    _status.add(EngineStatus.buffering);
    _bg.mediaItem.add(
      MediaItem(
        id: track.key,
        title: track.title,
        artist: track.artist,
        duration: track.duration,
        artUri: track.artworkUrl == null ? null : Uri.parse(track.artworkUrl!),
      ),
    );
    await _player.pause();
    try {
      final url = await _resolveUrl(track.sourceId);
      if (id != _loadId) return; // Ya se eligió otra canción.
      await _player.setAudioSource(AudioSource.uri(url));
      if (id != _loadId) return;
      if (autoplay) unawaited(_player.play());
    } catch (_) {
      if (id != _loadId) return;
      // No se pudo abrir esta canción: pasamos a la siguiente.
      _status.add(EngineStatus.ended);
    }
  }

  /// Los enlaces de YouTube caducan a las pocas horas. Si falla a mitad de
  /// una canción, pedimos un enlace nuevo y seguimos donde iba.
  Future<void> _recover() async {
    final track = _current;
    if (track == null || _retried) return;
    _retried = true;
    final at = _player.position;
    final id = _loadId;
    try {
      final url = await _resolveUrl(track.sourceId);
      if (id != _loadId) return;
      await _player.setAudioSource(AudioSource.uri(url), initialPosition: at);
      unawaited(_player.play());
    } catch (_) {
      if (id == _loadId) _status.add(EngineStatus.ended);
    }
  }

  void _onState(PlayerState s) {
    if (_current == null) return;
    _status.add(switch (s.processingState) {
      ProcessingState.completed => EngineStatus.ended,
      ProcessingState.loading ||
      ProcessingState.buffering => EngineStatus.buffering,
      ProcessingState.ready =>
        s.playing ? EngineStatus.playing : EngineStatus.paused,
      ProcessingState.idle => EngineStatus.idle,
    });
  }

  @override
  Future<void> play() => _bg.play();

  @override
  Future<void> pause() => _bg.pause();

  @override
  Future<void> seek(Duration position) => _bg.seek(position);

  /// No hay video: se muestra la carátula en su lugar.
  @override
  Widget buildView(BuildContext context) => ValueListenableBuilder(
    valueListenable: _artwork,
    builder: (context, url, _) => ColoredBox(
      color: Colors.black,
      child: url == null
          ? const Center(
              child: Icon(Icons.music_note, color: Colors.white54, size: 32),
            )
          : Image.network(
              url,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
    ),
  );

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _status.close();
    _artwork.dispose();
    _player.pause();
  }
}
