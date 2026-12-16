import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/music_source.dart';
import '../data/newpipe_streams.dart';
import 'playback_engine.dart';
import 'youtube_stream_source.dart';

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
    // Aviso de MainActivity al cerrar la app desde recientes (para capas
    // como EMUI que no llaman a onTaskRemoved).
    const MethodChannel('musicapp/app').setMethodCallHandler((call) async {
      if (call.method == 'closed') await close();
    });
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
        // Ícono propio (nota musical) en vez del logo de Flutter.
        androidNotificationIcon: 'drawable/ic_stat_music',
        // Portada reducida: algunas capas de Android (EMUI de Huawei) cierran
        // la app si la notificación lleva una imagen muy grande (1000 px).
        artDownscaleWidth: 400,
        artDownscaleHeight: 400,
      ),
    );
  }

  /// Sin proxy: las cabeceras (User-Agent) van directo a ExoPlayer, como
  /// hace NewPipe. YouTube las exige para algunos enlaces.
  final player = AudioPlayer(useProxyForRequestHeaders: false);

  final _skips = StreamController<int>.broadcast();
  final _favoriteTaps = StreamController<void>.broadcast();
  bool _favorite = false;

  /// +1 = siguiente, -1 = anterior (botones de la notificación, audífonos).
  Stream<int> get skips => _skips.stream;

  /// Toques en el corazón de la notificación.
  Stream<void> get favoriteTaps => _favoriteTaps.stream;

  /// Pinta el corazón de la notificación lleno o vacío.
  void setFavorite(bool value) {
    if (_favorite == value) return;
    _favorite = value;
    _broadcast();
  }

  static const _favoriteAction = 'favorito';

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> stop() => player.pause();

  /// Detiene el audio y quita la notificación (cerrar el reproductor).
  Future<void> close() async {
    await player.stop();
    await super.stop();
  }

  /// La app se cerró por completo (deslizada desde recientes): se detiene la
  /// música y se quita la notificación, en vez de seguir sonando sin app.
  @override
  Future<void> onTaskRemoved() => close();

  @override
  Future<void> skipToNext() async => _skips.add(1);

  @override
  Future<void> skipToPrevious() async => _skips.add(-1);

  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    if (name == _favoriteAction) _favoriteTaps.add(null);
  }

  void _broadcast() {
    final playing = player.playing;
    playbackState.add(
      playbackState.value.copyWith(
        // Anterior · play/pausa · siguiente · corazón. En la vista pequeña
        // se ven los tres primeros. Los índices de la vista pequeña deben
        // ser 0, 1 y 2: EMUI de Huawei (Android 9) arma esa vista con solo
        // tres botones y con [1, 2, 3] cerraba la app al sonar
        // ("Couldn't inflate contentViews: Index: 3, Size: 3").
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.custom(
            androidIcon: _favorite
                ? 'drawable/ic_notif_favorite'
                : 'drawable/ic_notif_favorite_border',
            label: _favorite ? 'Quitar de Favoritos' : 'Agregar a Favoritos',
            name: _favoriteAction,
          ),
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
/// con la pantalla apagada o en otra app. Si la canción está descargada,
/// suena el archivo del celular (sin internet).
class AudioEngine implements PlaybackEngine, RemoteControls {
  AudioEngine(this._bg, this._links, {this.localFile, this.artworkFor}) {
    _subs.add(_player.playerStateStream.listen(_onState));
    _subs.add(_player.errorStream.listen((_) => _recover()));
    // Al fallar, just_audio puede volver la posición a 0: guardamos la última
    // buena para seguir donde iba (si no, la canción vuelve a empezar).
    _subs.add(
      _player.positionStream.listen((p) {
        if (p > Duration.zero) _lastPosition = p;
        _checkEnd(p);
      }),
    );
    _subs.add(
      _player.durationStream.listen((d) {
        // La barra de la notificación necesita la duración real.
        final item = _bg.mediaItem.value;
        if (d != null && item != null && item.duration == null) {
          _bg.mediaItem.add(item.copyWith(duration: d));
        }
      }),
    );
  }

  /// Archivo descargado de la canción, si lo hay.
  final String? Function(Track track)? localFile;

  /// Mejor portada conocida (p. ej. la del álbum en alta calidad).
  final String? Function(Track track)? artworkFor;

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
  Duration _lastPosition = Duration.zero;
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

  @override
  Stream<void> get remoteFavorite => _bg.favoriteTaps;

  @override
  void showFavorite(bool value) => _bg.setFavorite(value);

  @override
  bool get showsVideo => false;

  @override
  ValueListenable<String?> get problem => error;

  /// Cambia la portada de la notificación si se encontró una mejor.
  void updateArtwork(Track track, String url) {
    if (_current != track) return;
    _artwork.value = url;
    final item = _bg.mediaItem.value;
    if (item != null && item.id == track.key) {
      _bg.mediaItem.add(item.copyWith(artUri: Uri.tryParse(url)));
    }
  }

  Duration get currentPosition => _player.position;

  @override
  Future<void> load(Track track, {bool autoplay = true, Duration? at}) async {
    final id = ++_loadId;
    _current = track;
    _lastPosition = at ?? Duration.zero;
    _retried = false;
    final art = artworkFor?.call(track) ?? track.artworkUrl;
    _artwork.value = art;
    error.value = null;
    _emit(EngineStatus.buffering);
    _bg.mediaItem.add(
      MediaItem(
        id: track.key,
        title: track.title,
        artist: track.artist,
        duration: track.duration,
        artUri: art == null
            ? null
            : art.startsWith('/')
            ? Uri.file(art)
            : Uri.tryParse(art),
      ),
    );
    await _player.pause();
    if (await _open(id, track, at: at) && autoplay && id == _loadId) {
      unawaited(_player.play());
    }
  }

  @override
  Future<void> close() async {
    _loadId++;
    _current = null;
    error.value = null;
    await _bg.close();
    _emit(EngineStatus.idle);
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
    final failed = <MediaLink>[];
    _opening = true;
    final local = localFile?.call(track);
    if (local != null && !fresh) {
      try {
        await _player.setFilePath(local, initialPosition: at);
        if (id == _loadId) _opening = false;
        return id == _loadId;
      } catch (e) {
        errors.add('Descarga: ${_short(e)}');
      }
    }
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
                youtubeAudioSource(
                  link.url,
                  headers: link.headers,
                  postRequests: link.postRequests,
                ),
                initialPosition: at,
              )
              .timeout(const Duration(seconds: 25));
          return id == _loadId;
        } catch (e) {
          errors.add('${link.label}: ${_short(e)}');
          failed.add(link);
        }
      }
    } catch (e) {
      errors.add(_short(e));
    } finally {
      if (id == _loadId) _opening = false;
    }
    if (id != _loadId) return false;
    // iPhone: si el reproductor de Apple no abre el enlace, se baja el audio
    // completo (como una descarga, que sí funciona) y se toca el archivo.
    if (_isIos && failed.isNotEmpty) {
      _opening = true;
      try {
        final file = await _iosCacheFile(id, track, failed, errors);
        if (file != null && id == _loadId) {
          await _player.setFilePath(file, initialPosition: at);
          if (id == _loadId) error.value = null;
          return id == _loadId;
        }
      } catch (e) {
        errors.add('Archivo: ${_short(e)}');
      } finally {
        if (id == _loadId) _opening = false;
      }
      if (id != _loadId) return false;
    }
    error.value = errors.isEmpty
        ? 'YouTube no devolvió audio para esta canción.'
        : 'No se pudo reproducir el audio. ${errors.join(' · ')}';
    _emit(EngineStatus.paused);
    // Diagnóstico (se ve al tocar el aviso): qué responde YouTube a cada
    // enlace y si se generó el código anti-bots.
    final report = await diagnose(failed);
    if (id == _loadId && error.value != null) {
      error.value = '${error.value}\n\n$report';
    }
    return false;
  }

  static bool get _isIos =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Baja la canción a la carpeta temporal (`reproduciendo/`). Deja solo
  /// la canción actual: las anteriores se borran.
  Future<String?> _iosCacheFile(
    int id,
    Track track,
    List<MediaLink> links,
    List<String> errors,
  ) async {
    final dir = Directory(
      '${(await getTemporaryDirectory()).path}/reproduciendo',
    );
    if (!dir.existsSync()) await dir.create(recursive: true);
    final name = track.sourceId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final target = File('${dir.path}/$name.m4a');
    for (final old in dir.listSync().whereType<File>()) {
      if (old.path != target.path) {
        try {
          old.deleteSync();
        } catch (_) {}
      }
    }
    if (target.existsSync() && target.lengthSync() > 0) return target.path;
    final client = http.Client();
    try {
      // El iPhone no toca webm: solo m4a (AAC).
      for (final link in links) {
        if (link.url.query.contains('webm')) continue;
        if (link.url.path.endsWith('.m3u8')) continue;
        if (id != _loadId) return null;
        final part = File('${target.path}.part');
        try {
          await fetchYoutubeAudio(
            client,
            link.url,
            part,
            headers: link.headers,
          );
          await part.rename(target.path);
          return target.path;
        } catch (e) {
          errors.add('Archivo ${link.label}: ${_short(e)}');
          if (part.existsSync()) await part.delete();
        }
      }
    } finally {
      client.close();
    }
    return null;
  }

  /// Pide el primer KB de cada enlace que falló y anota la respuesta.
  static Future<String> diagnose(List<MediaLink> links) async {
    final lines = <String>['Diagnóstico:'];
    final po = await NewPipeStreams.poTokenStatus();
    if (po != null) lines.add('Código anti-bots: $po');
    final client = http.Client();
    try {
      for (final link in links.take(6)) {
        final q = link.url.queryParameters;
        final info = [
          link.url.host,
          if (q['c'] != null) 'c=${q['c']}',
          if (q['itag'] != null) 'itag=${q['itag']}',
          q.containsKey('pot') ? 'con pot' : 'sin pot',
          q.containsKey('n') ? 'n=${q['n']!.length} car.' : 'sin n',
        ].join(', ');
        // Se prueba de las dos formas (GET y POST como NewPipe).
        final answers = <String>[];
        for (final post in [null, false, true]) {
          String answer;
          try {
            final req = youtubeRangeRequest(
              link.url,
              from: 0,
              to: 1023,
              // null = GET sin cabeceras (como lo pide el iPhone).
              headers: post == null ? null : link.headers,
              post: post ?? false,
            );
            final res = await client
                .send(req)
                .timeout(const Duration(seconds: 10));
            final body = await res.stream.toBytes();
            answer = 'HTTP ${res.statusCode}, ${body.length} bytes';
            if (res.statusCode >= 400 && body.isNotEmpty) {
              final text = String.fromCharCodes(body.take(60));
              answer += ' "${text.replaceAll('\n', ' ')}"';
            }
          } catch (e) {
            answer = _short(e);
          }
          answers.add(
            '${post == null
                ? 'GET sin cabeceras'
                : post
                ? 'POST'
                : 'GET'} $answer',
          );
        }
        final answer = answers.join(' / ');
        lines.add('${link.label} ($info): $answer');
      }
    } finally {
      client.close();
    }
    return lines.join('\n');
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
    final at = _player.position > Duration.zero
        ? _player.position
        : _lastPosition;
    if (await _open(_loadId, track, at: at, fresh: true)) {
      unawaited(_player.play());
    }
  }

  void _emit(EngineStatus s) {
    if (active && !_status.isClosed) _status.add(s);
  }

  /// just_audio repite el estado "completed" (p. ej. al cambiar `playing`):
  /// solo avisamos la primera vez, si no la cola avanzaba dos canciones.
  bool _completed = false;

  /// En iPhone, con el enlace directo de YouTube, el reproductor de Apple a
  /// veces no avisa que la canción terminó: el contador sigue avanzando (cree
  /// que dura más) y la siguiente no empieza. Se usa la duración que ve la
  /// persona (la de la canción, no la que reporta el reproductor): al pasarla,
  /// la canción se da por terminada.
  void _checkEnd(Duration position, {bool stopped = false}) {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    final track = _current;
    if (track == null || _completed || !active || _opening) return;
    final known = track.duration;
    final total = (known != null && known > Duration.zero)
        ? known
        : _player.duration;
    if (total == null || total < const Duration(seconds: 5)) return;
    // Sonando: un segundo de margen. Detenido por el sistema: ya llegó.
    final margin = stopped
        ? const Duration(seconds: -1)
        : const Duration(milliseconds: 600);
    if (position < total + margin) return;
    if (!stopped && !_player.playing) return;
    _completed = true;
    _endedEarly = true;
    unawaited(_player.pause());
    _emit(EngineStatus.ended);
  }

  /// [_checkEnd] dio la canción por terminada (y la pausó): esa pausa no se
  /// anuncia, para no tapar el "terminó".
  bool _endedEarly = false;
  bool _wasPlaying = false;

  void _onState(PlayerState s) {
    if (_current == null) return;
    if (_endedEarly) {
      if (s.processingState == ProcessingState.ready && !s.playing) return;
      _endedEarly = false;
    }
    // AVPlayer se detuvo solo al final sin decir "completed".
    if (s.processingState == ProcessingState.ready &&
        !s.playing &&
        _player.playing == false &&
        _wasPlaying) {
      _checkEnd(_player.position, stopped: true);
      if (_endedEarly) return;
    }
    _wasPlaying = s.playing;
    final completed = s.processingState == ProcessingState.completed;
    if (completed && _completed) return;
    _completed = completed;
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
