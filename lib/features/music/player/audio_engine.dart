import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../data/music_source.dart';
import '../data/newpipe_streams.dart';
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

  /// Sin proxy: las cabeceras (User-Agent) van directo a ExoPlayer, como
  /// hace NewPipe. YouTube las exige para algunos enlaces.
  final player = AudioPlayer(useProxyForRequestHeaders: false);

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
  AudioEngine(this._bg, this._links) {
    _subs.add(_player.playerStateStream.listen(_onState));
    _subs.add(_player.errorStream.listen((_) => _recover()));
  }

  final BackgroundAudio _bg;

  /// Enlaces posibles del audio de un video, del mejor al de reserva.
  final Stream<MediaLink> Function(
    String videoId, {
    List<String>? errors,
    bool fresh,
  })
  _links;

  final _status = StreamController<EngineStatus>.broadcast();
  final _subs = <StreamSubscription<dynamic>>[];
  final _artwork = ValueNotifier<String?>(null);

  /// Motivo por el que no suena la canción actual (null si suena bien).
  final error = ValueNotifier<String?>(null);

  Track? _current;
  int _loadId = 0;
  bool _retried = false;
  bool _opening = false;

  /// Si es false, este motor no manda estados (lo usa [HybridEngine] cuando
  /// está en modo video).
  bool active = true;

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

  Duration get currentPosition => _player.position;

  @override
  Future<void> load(Track track, {bool autoplay = true, Duration? at}) async {
    final id = ++_loadId;
    _current = track;
    _retried = false;
    _artwork.value = track.artworkUrl;
    error.value = null;
    _emit(EngineStatus.buffering);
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
    if (await _open(id, track, at: at) && autoplay && id == _loadId) {
      unawaited(_player.play());
    }
  }

  /// Detiene el audio sin olvidar la canción (al pasar a modo video).
  Future<void> stop() async {
    _loadId++;
    await _player.pause();
  }

  /// Prueba los enlaces del audio uno por uno hasta que uno abra.
  /// Si ninguno abre, se queda en pausa y guarda el motivo en [error] (no
  /// salta a la siguiente canción, para no recorrer la cola sin sonar nada).
  Future<bool> _open(
    int id,
    Track track, {
    Duration? at,
    bool fresh = false,
  }) async {
    final errors = <String>[];
    _opening = true;
    try {
      await for (final link in _links(
        track.sourceId,
        errors: errors,
        fresh: fresh,
      )) {
        if (id != _loadId) return false; // Ya se eligió otra canción.
        try {
          await _player
              .setAudioSource(
                AudioSource.uri(link.url, headers: link.headers),
                initialPosition: at,
              )
              .timeout(const Duration(seconds: 25));
          return id == _loadId;
        } catch (e) {
          errors.add('${link.label}: ${_short(e)}');
        }
      }
    } catch (e) {
      errors.add(_short(e));
    } finally {
      if (id == _loadId) _opening = false;
    }
    if (id != _loadId) return false;
    error.value = errors.isEmpty
        ? 'YouTube no devolvió audio para esta canción.'
        : 'No se pudo reproducir el audio. ${errors.take(4).join(' · ')}';
    _emit(EngineStatus.paused);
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
    if (track == null || _retried || _opening || !active) return;
    _retried = true;
    if (await _open(_loadId, track, at: _player.position, fresh: true)) {
      unawaited(_player.play());
    }
  }

  void _emit(EngineStatus s) {
    if (active && !_status.isClosed) _status.add(s);
  }

  void _onState(PlayerState s) {
    if (_current == null) return;
    _emit(switch (s.processingState) {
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
    error.dispose();
    _player.pause();
  }
}
