import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'youtube_music_client.dart';

/// Un enlace de audio o video listo para reproducir, con las cabeceras
/// HTTP que YouTube exige para ese enlace.
class MediaLink {
  const MediaLink(
    this.url, {
    this.headers,
    this.label = '',
    this.postRequests = false,
  });
  final Uri url;
  final Map<String, String>? headers;

  /// Pedir el audio como la app NewPipe: POST con cuerpo `x\0` y `&rn=N`.
  /// Los enlaces de NewPipe Extractor (cliente WEB con código anti-bots) no
  /// responden a un GET normal.
  final bool postRequests;

  /// De dónde salió (para mostrar el motivo si falla).
  final String label;
}

/// Audio y video (con sonido) disponibles para un video de YouTube.
class StreamSet {
  const StreamSet({required this.audio, required this.video});
  final List<MediaLink> audio;
  final List<MediaLink> video;
}

/// Enlaces de YouTube obtenidos con **NewPipe Extractor**, la librería de la
/// app NewPipe (código nativo de Android, ver `NewPipeBridge.kt`).
/// Se actualiza a menudo cuando YouTube cambia algo.
class NewPipeStreams implements MusicCatalog {
  NewPipeStreams({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('musicapp/newpipe');

  final MethodChannel _channel;
  final _cache = <String, (DateTime, StreamSet)>{};

  /// Los enlaces de YouTube caducan a las ~6 horas.
  static const _ttl = Duration(hours: 1);

  /// Solo existe en Android.
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Estado del "código anti-bots" (PO token) y versión del WebView, para
  /// el diagnóstico cuando una canción no suena.
  static Future<String?> poTokenStatus() async {
    if (!supported) return null;
    try {
      return await const MethodChannel('musicapp/newpipe')
          .invokeMethod<String>('poTokenStatus');
    } catch (e) {
      return '$e';
    }
  }

  Future<StreamSet> fetch(String videoId) async {
    final hit = _cache[videoId];
    if (hit != null && DateTime.now().difference(hit.$1) < _ttl) return hit.$2;
    final raw = await _channel.invokeMapMethod<String, dynamic>('streams', {
      'id': videoId,
    });
    if (raw == null) throw PlatformException(code: 'newpipe');
    final set = StreamSet(
      audio: _links(raw['audio'], 'NewPipe audio'),
      video: _links(raw['video'], 'NewPipe video'),
    );
    _cache[videoId] = (DateTime.now(), set);
    return set;
  }

  /// Busca en YouTube Music. [filter]: `music_songs`, `music_artists` o
  /// `music_albums` (álbumes: `type` 'album', `title`, `artist`, `count`).
  /// Cada resultado trae `type` ('song' o 'artist'), `id`, `thumb` y, según
  /// el tipo, `title`, `artist`, `duration` (segundos) o `name`.
  @override
  Future<List<Map<String, dynamic>>> musicSearch(
    String query, {
    String filter = 'music_songs',
  }) async {
    final raw = await _channel.invokeListMethod<Map>('musicSearch', {
      'query': query,
      'filter': filter,
    });
    return [for (final m in raw ?? const <Map>[]) m.cast<String, dynamic>()];
  }

  /// Sugerencias de búsqueda de YouTube para lo que se va escribiendo.
  @override
  Future<List<String>> suggestions(String query) async {
    final raw = await _channel.invokeListMethod<String>('suggestions', {
      'query': query,
    });
    return raw ?? const [];
  }

  /// "Radio" de YouTube Music: canciones parecidas a [videoId].
  @override
  Future<List<Map<String, dynamic>>> radio(String videoId) async {
    final raw = await _channel.invokeListMethod<Map>('radio', {'id': videoId});
    return [for (final m in raw ?? const <Map>[]) m.cast<String, dynamic>()];
  }

  /// Canciones de un álbum ([albumId] = id de la lista "OLAK5uy_…").
  @override
  Future<List<Map<String, dynamic>>> albumTracks(String albumId) async {
    final raw = await _channel.invokeListMethod<Map>('albumTracks', {
      'id': albumId,
    });
    return [for (final m in raw ?? const <Map>[]) m.cast<String, dynamic>()];
  }

  /// Álbumes, EP y sencillos de un artista (canal "UC…").
  @override
  Future<List<Map<String, dynamic>>> artistAlbums(String channelId) async {
    final raw = await _channel.invokeListMethod<Map>('artistAlbums', {
      'id': channelId,
    });
    return [for (final m in raw ?? const <Map>[]) m.cast<String, dynamic>()];
  }

  /// Olvida los enlaces guardados (por ejemplo, si caducaron).
  void forget(String videoId) => _cache.remove(videoId);

  static List<MediaLink> _links(Object? list, String label) => [
    for (final m in (list as List? ?? const []).cast<Map>())
      if (m['url'] case final String url)
        MediaLink(
          Uri.parse(url),
          headers: (m['headers'] as Map?)?.cast<String, String>(),
          label: label,
          postRequests: true,
        ),
  ];
}
