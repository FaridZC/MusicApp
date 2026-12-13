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
  AudioEngine(this._bg, this._resolveUrls) {
    _subs.add(_player.playerStateStream.listen(_onState));
    _subs.add(_player.errorStream.listen((_) => _recover()));
  }

  final BackgroundAudio _bg;

  /// Enlaces posibles del audio de un video, del mejor al de reserva.
  final Stream<Uri> Function(String videoId, {List<String>? errors})
  _resolveUrls;

  final _status = StreamController<EngineStatus>.broadcast();
  final _subs = <StreamSubscription<dynamic>>[];
  final _artwork = ValueNotifier<String?>(null);

  /// Motivo por el que no suena la canción actual (se muestra en pantalla).
  final _error = ValueNotifier<String?>(null);
  Track? _current;
  int _loadId = 0;
  bool _retried = false;
  bool _opening = false;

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
    _error.value = null;
    await _player.pause();
    if (await _open(id, track) && autoplay && id == _loadId) {
      unawaited(_player.play());
    }
  }

  /// Prueba los enlaces del audio uno por uno hasta que uno abra.
  /// Si ninguno abre, se queda en pausa y muestra el motivo (no salta a la
  /// siguiente canción, para no recorrer toda la cola sin sonar nada).
  Future<bool> _open(int id, Track track, {Duration? at}) async {
    final errors = <String>[];
    _opening = true;
    try {
      await for (final url in _resolveUrls(track.sourceId, errors: errors)) {
        if (id != _loadId) return false; // Ya se eligió otra canción.
        try {
          await _player
              .setAudioSource(AudioSource.uri(url), initialPosition: at)
              .timeout(const Duration(seconds: 25));
          return id == _loadId;
        } catch (e) {
          errors.add(_short(e));
        }
      }
    } catch (e) {
      errors.add(_short(e));
    } finally {
      _opening = false;
    }
    if (id != _loadId) return false;
    _error.value = errors.isEmpty
        ? 'YouTube no devolvió audio para esta canción.'
        : 'No se pudo reproducir. ${errors.take(4).join(' · ')}';
    _status.add(EngineStatus.paused);
    return false;
  }

  static String _short(Object e) {
    final text = '$e'.split('\n').first;
    return text.length > 80 ? '${text.substring(0, 80)}…' : text;
  }

  /// Los enlaces de YouTube caducan a las pocas horas. Si falla a mitad de
  /// una canción, pedimos un enlace nuevo y seguimos donde iba.
  Future<void> _recover() async {
    final track = _current;
    if (track == null || _retried || _opening) return;
    _retried = true;
    if (await _open(_loadId, track, at: _player.position)) {
      unawaited(_player.play());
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
  Widget buildView(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ValueListenableBuilder(
        valueListenable: _artwork,
        builder: (context, url, _) => ColoredBox(
          color: Colors.black,
          child: url == null
              ? const Center(
                  child: Icon(
                    Icons.music_note,
                    color: Colors.white54,
                    size: 32,
                  ),
                )
              : Image.network(
                  url,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
        ),
      ),
      ValueListenableBuilder(
        valueListenable: _error,
        builder: (context, error, _) => error == null
            ? const SizedBox.shrink()
            : ColoredBox(
                color: Colors.black87,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      error,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.fade,
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                ),
              ),
      ),
    ],
  );

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _status.close();
    _artwork.dispose();
    _error.dispose();
    _player.pause();
  }
}
