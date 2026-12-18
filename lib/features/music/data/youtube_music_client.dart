import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/config.dart';

/// Catálogo de YouTube Music: búsqueda, sugerencias, radio y álbumes.
///
/// En Android lo da NewPipe ([NewPipeStreams]); en iPhone (y donde NewPipe
/// no está) lo da [YoutubeMusicClient], escrito en Dart. Los dos devuelven
/// los mismos mapas, así [YoutubeDirectSource] no nota la diferencia:
/// - canción: `type` 'song', `id`, `title`, `artist`, `duration` (s), `thumb`
/// - artista: `type` 'artist', `id` (UC…), `name`, `thumb`
/// - álbum: `type` 'album', `id`, `title`, `artist`, `thumb`
abstract class MusicCatalog {
  /// [filter]: `music_songs`, `music_artists` o `music_albums`.
  Future<List<Map<String, dynamic>>> musicSearch(
    String query, {
    String filter = 'music_songs',
  });
  Future<List<String>> suggestions(String query);
  Future<List<Map<String, dynamic>>> radio(String videoId);
  Future<List<Map<String, dynamic>>> albumTracks(String albumId);
  Future<List<Map<String, dynamic>>> artistAlbums(String channelId);
}

/// Cliente propio de YouTube Music (la API interna "InnerTube" que usa la
/// web music.youtube.com, cliente WEB_REMIX). No pide clave ni cuota.
class YoutubeMusicClient implements MusicCatalog {
  YoutubeMusicClient({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;

  static const _host = 'youtubei.googleapis.com';
  static const _clientVersion = '1.20251210.01.00';

  /// Filtros de búsqueda (los mismos que usa la web de YouTube Music).
  static const _filters = {
    'music_songs': 'EgWKAQIIAWoMEA4QChADEAQQCRAF',
    'music_artists': 'EgWKAQIgAWoMEA4QChADEAQQCRAF',
    'music_albums': 'EgWKAQIYAWoMEA4QChADEAQQCRAF',
  };

  Future<Map<String, dynamic>> _call(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    final res = await _http
        .post(
          Uri.https(_host, '/youtubei/v1/$endpoint', {'prettyPrint': 'false'}),
          headers: {
            'Content-Type': 'application/json',
            'Origin': 'https://music.youtube.com',
            'Referer': 'https://music.youtube.com/',
            'X-YouTube-Client-Name': '67',
            'X-YouTube-Client-Version': _clientVersion,
          },
          body: jsonEncode({
            'context': {
              'client': {
                'clientName': 'WEB_REMIX',
                'clientVersion': _clientVersion,
                'hl': 'es',
                'gl': AppConfig.defaultRegion,
              },
            },
            ...body,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('YouTube Music respondió ${res.statusCode}');
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  @override
  Future<List<Map<String, dynamic>>> musicSearch(
    String query, {
    String filter = 'music_songs',
  }) async {
    final data = await _call('search', {
      'query': query,
      'params': _filters[filter] ?? _filters['music_songs'],
    });
    return parseSearch(data, filter);
  }

  @override
  Future<List<String>> suggestions(String query) async => parseSuggestions(
    await _call('music/get_search_suggestions', {'input': query}),
  );

  @override
  Future<List<Map<String, dynamic>>> radio(String videoId) async => parseRadio(
    await _call('next', {
      'videoId': videoId,
      'playlistId': 'RDAMVM$videoId',
      'isAudioOnly': true,
    }),
  );

  @override
  Future<List<Map<String, dynamic>>> albumTracks(String albumId) async {
    // Álbumes de YouTube Music ("MPREb_…") o su lista ("OLAK5uy_…", la que
    // usa NewPipe en Android).
    final id = albumId.startsWith('MPREb_') ? albumId : 'VL$albumId';
    return parseAlbumTracks(await _call('browse', {'browseId': id}));
  }

  @override
  Future<List<Map<String, dynamic>>> artistAlbums(String channelId) async =>
      parseArtistAlbums(await _call('browse', {'browseId': channelId}));

  // ───────── Lectura de las respuestas (públicas para las pruebas) ─────────

  static List<Map<String, dynamic>> parseSearch(
    Map<String, dynamic> data,
    String filter,
  ) {
    final out = <Map<String, dynamic>>[];
    for (final shelf in _find(data, 'musicShelfRenderer')) {
      for (final item in (shelf['contents'] as List? ?? const [])) {
        final r = (item as Map)['musicResponsiveListItemRenderer'];
        if (r is! Map) continue;
        final m = switch (filter) {
          'music_artists' => _artistItem(r),
          'music_albums' => _albumItem(r),
          _ => _songItem(r),
        };
        if (m != null) out.add(m);
      }
    }
    return out;
  }

  static List<String> parseSuggestions(Map<String, dynamic> data) => [
    for (final s in _find(data, 'searchSuggestionRenderer'))
      if (_runs(s['suggestion']) case final t when t.isNotEmpty) t,
  ];

  static List<Map<String, dynamic>> parseRadio(Map<String, dynamic> data) {
    final out = <Map<String, dynamic>>[];
    for (final v in _find(data, 'playlistPanelVideoRenderer')) {
      final id = v['videoId'] as String?;
      final title = _runs(v['title']);
      if (id == null || title.isEmpty) continue;
      final parts = _runs(v['longBylineText']).split(' • ');
      out.add({
        'type': 'song',
        'id': id,
        'title': title,
        'artist': parts.first,
        'duration': _seconds(_runs(v['lengthText'])),
        'thumb': _thumb(v['thumbnail']),
      });
    }
    return out;
  }

  static List<Map<String, dynamic>> parseAlbumTracks(
    Map<String, dynamic> data,
  ) {
    final header = _find(data, 'musicResponsiveHeaderRenderer').firstOrNull;
    final albumArtist = header == null ? '' : _runs(header['straplineTextOne']);
    final albumThumb = header == null
        ? null
        : _thumb((header['thumbnail'] as Map?)?['musicThumbnailRenderer']);
    final out = <Map<String, dynamic>>[];
    for (final shelf in [
      ..._find(data, 'musicShelfRenderer'),
      ..._find(data, 'musicPlaylistShelfRenderer'),
    ]) {
      for (final item in (shelf['contents'] as List? ?? const [])) {
        final r = (item as Map)['musicResponsiveListItemRenderer'];
        if (r is! Map) continue;
        final id = (r['playlistItemData'] as Map?)?['videoId'] as String?;
        final cols = _flex(r);
        if (id == null || cols.isEmpty || cols.first.isEmpty) continue;
        final artist = cols.length > 1 ? cols[1].split(' • ').first : '';
        out.add({
          'type': 'song',
          'id': id,
          'title': cols.first,
          'artist': artist.isEmpty ? albumArtist : artist,
          'duration': _seconds(_fixed(r)),
          'thumb':
              _thumb(r['thumbnail']?['musicThumbnailRenderer']) ?? albumThumb,
        });
      }
    }
    return out;
  }

  /// Álbumes, sencillos y EP de la página del artista.
  static List<Map<String, dynamic>> parseArtistAlbums(
    Map<String, dynamic> data,
  ) {
    final header =
        _find(data, 'musicImmersiveHeaderRenderer').firstOrNull ??
        _find(data, 'musicVisualHeaderRenderer').firstOrNull;
    final artist = header == null ? '' : _runs(header['title']);
    final out = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final shelf in _find(data, 'musicCarouselShelfRenderer')) {
      for (final item in (shelf['contents'] as List? ?? const [])) {
        final r = (item as Map)['musicTwoRowItemRenderer'];
        if (r is! Map) continue;
        final id = _browseId(r['navigationEndpoint']);
        if (id == null || !id.startsWith('MPREb_') || !seen.add(id)) continue;
        out.add({
          'type': 'album',
          'id': id,
          'title': _runs(r['title']),
          'artist': artist,
          'thumb': _thumb(
            (r['thumbnailRenderer'] as Map?)?['musicThumbnailRenderer'],
          ),
        });
      }
    }
    return out;
  }

  static Map<String, dynamic>? _songItem(Map r) {
    final id = (r['playlistItemData'] as Map?)?['videoId'] as String?;
    final cols = _flex(r);
    if (id == null || cols.isEmpty || cols.first.isEmpty) return null;
    final parts = cols.length > 1 ? cols[1].split(' • ') : const <String>[];
    final last = parts.isEmpty ? '' : parts.last;
    return {
      'type': 'song',
      'id': id,
      'title': cols.first,
      'artist': parts.isEmpty ? '' : parts.first,
      'duration': _seconds(last),
      'thumb': _thumb(r['thumbnail']?['musicThumbnailRenderer']),
    };
  }

  static Map<String, dynamic>? _artistItem(Map r) {
    final id = _browseId(r['navigationEndpoint']);
    final cols = _flex(r);
    if (id == null || !id.startsWith('UC') || cols.isEmpty) return null;
    return {
      'type': 'artist',
      'id': id,
      'name': cols.first,
      'thumb': _thumb(r['thumbnail']?['musicThumbnailRenderer']),
    };
  }

  static Map<String, dynamic>? _albumItem(Map r) {
    final id = _browseId(r['navigationEndpoint']);
    final cols = _flex(r);
    if (id == null || !id.startsWith('MPREb_') || cols.isEmpty) return null;
    // "Álbum • Bad Bunny • 2022": el tipo, el artista y el año.
    final parts = cols.length > 1 ? cols[1].split(' • ') : const <String>[];
    return {
      'type': 'album',
      'id': id,
      'title': cols.first,
      'artist': parts.length > 1 ? parts[1] : '',
      'thumb': _thumb(r['thumbnail']?['musicThumbnailRenderer']),
    };
  }

  /// Todos los objetos guardados bajo [key], a cualquier profundidad.
  static List<Map> _find(Object? node, String key) {
    final out = <Map>[];
    void walk(Object? n) {
      if (n is Map) {
        for (final e in n.entries) {
          if (e.key == key && e.value is Map) {
            out.add(e.value as Map);
          } else {
            walk(e.value);
          }
        }
      } else if (n is List) {
        n.forEach(walk);
      }
    }

    walk(node);
    return out;
  }

  static String _runs(Object? text) {
    if (text is! Map) return '';
    final runs = text['runs'];
    if (runs is List) {
      return runs.map((r) => (r as Map)['text'] ?? '').join().trim();
    }
    return (text['simpleText'] as String? ?? '').trim();
  }

  static List<String> _flex(Map r) => [
    for (final c in (r['flexColumns'] as List? ?? const []))
      _runs((c as Map)['musicResponsiveListItemFlexColumnRenderer']?['text']),
  ];

  static String _fixed(Map r) => [
    for (final c in (r['fixedColumns'] as List? ?? const []))
      _runs((c as Map)['musicResponsiveListItemFixedColumnRenderer']?['text']),
  ].join(' ');

  static String? _browseId(Object? endpoint) =>
      (endpoint as Map?)?['browseEndpoint']?['browseId'] as String?;

  /// La miniatura más grande (la app luego pide el tamaño que necesita).
  static String? _thumb(Object? node) {
    if (node is! Map) return null;
    final list =
        (node['thumbnail'] as Map?)?['thumbnails'] ?? node['thumbnails'];
    if (list is! List || list.isEmpty) return null;
    return (list.last as Map)['url'] as String?;
  }

  /// "4:18" o "1:02:03" → segundos (-1 si no se entiende).
  static int _seconds(String text) {
    final t = text.trim();
    if (!RegExp(r'^\d+(:\d{1,2}){1,2}$').hasMatch(t)) return -1;
    return t.split(':').fold(0, (acc, p) => acc * 60 + int.parse(p));
  }
}
