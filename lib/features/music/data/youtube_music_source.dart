import 'dart:convert';

import 'package:http/http.dart' as http;

import 'music_source.dart';

/// Fuente de música basada en la YouTube Data API v3.
///
/// Costos de cuota (10,000 unidades/día gratis): search = 100, videos = 1.
/// Por eso los resultados se guardan en memoria unos minutos.
class YoutubeMusicSource implements MusicSource {
  YoutubeMusicSource({required this.apiKey, http.Client? client})
    : _client = client ?? http.Client();

  final String apiKey;
  final http.Client _client;
  final _cache = <String, (DateTime, List<Track>)>{};
  static const _cacheTtl = Duration(minutes: 30);
  static const _musicCategoryId = '10';

  @override
  String get id => 'youtube';

  @override
  MusicSourceCapabilities get capabilities => const MusicSourceCapabilities(
    backgroundPlayback: false,
    offlineDownloads: false,
    requiresVisiblePlayer: true,
  );

  @override
  Future<List<Track>> search(String query, {int limit = 20}) {
    final q = query.trim();
    if (q.isEmpty) return Future.value(const []);
    return _cached('search:$q:$limit', () async {
      final ids = await _searchIds({'q': q, 'maxResults': '$limit'});
      return _videos(ids);
    });
  }

  @override
  Future<List<Track>> topTracks({required String region, int limit = 25}) {
    return _cached('top:$region:$limit', () async {
      final json = await _get('videos', {
        'part': 'snippet,contentDetails',
        'chart': 'mostPopular',
        'regionCode': region,
        'videoCategoryId': _musicCategoryId,
        'maxResults': '$limit',
      });
      return _parseVideos(json);
    });
  }

  @override
  Future<List<Track>> related(Track track, {int limit = 20}) {
    // YouTube retiró la búsqueda de "videos relacionados"; buscamos por artista.
    return _cached('related:${track.key}:$limit', () async {
      final ids = await _searchIds({
        'q': track.artist,
        'maxResults': '${limit + 1}',
      });
      final tracks = await _videos(ids);
      return tracks.where((t) => t != track).take(limit).toList();
    });
  }

  Future<List<String>> _searchIds(Map<String, String> params) async {
    final json = await _get('search', {
      'part': 'id',
      'type': 'video',
      'videoCategoryId': _musicCategoryId,
      'videoEmbeddable': 'true',
      ...params,
    });
    final items = (json['items'] as List).cast<Map<String, dynamic>>();
    return [for (final i in items) (i['id'] as Map)['videoId'] as String];
  }

  Future<List<Track>> _videos(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final json = await _get('videos', {
      'part': 'snippet,contentDetails',
      'id': ids.join(','),
    });
    return _parseVideos(json);
  }

  List<Track> _parseVideos(Map<String, dynamic> json) {
    final items = (json['items'] as List).cast<Map<String, dynamic>>();
    return [
      for (final v in items)
        Track(
          source: id,
          sourceId: v['id'] as String,
          title: cleanTitle(v['snippet']['title'] as String),
          artist: cleanArtist(v['snippet']['channelTitle'] as String),
          artworkUrl: _bestThumbnail(v['snippet']['thumbnails'] as Map),
          duration: parseIsoDuration(
            v['contentDetails']?['duration'] as String?,
          ),
        ),
    ];
  }

  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, String> params,
  ) async {
    final uri = Uri.https('www.googleapis.com', '/youtube/v3/$path', {
      ...params,
      'key': apiKey,
    });
    final res = await _client.get(uri);
    if (res.statusCode != 200) {
      throw MusicSourceException(
        'YouTube respondió ${res.statusCode}: ${res.body}',
      );
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<List<Track>> _cached(
    String key,
    Future<List<Track>> Function() load,
  ) async {
    final hit = _cache[key];
    if (hit != null && DateTime.now().difference(hit.$1) < _cacheTtl) {
      return hit.$2;
    }
    final value = await load();
    _cache[key] = (DateTime.now(), value);
    return value;
  }

  static String? _bestThumbnail(Map thumbs) {
    for (final size in ['maxres', 'standard', 'high', 'medium', 'default']) {
      final t = thumbs[size];
      if (t is Map && t['url'] is String) return t['url'] as String;
    }
    return null;
  }
}

/// Quita " - Topic" y "VEVO" del nombre del canal.
String cleanArtist(String channel) =>
    channel.replaceAll(RegExp(r'\s*(- Topic|VEVO)$'), '').trim();

/// Quita "(Official Video)", "[Letra]", etc. del título.
String cleanTitle(String title) => title
    .replaceAll(
      RegExp(
        r'\s*[\(\[](official|oficial|video|audio|lyric|letra)[^\)\]]*[\)\]]',
        caseSensitive: false,
      ),
      '',
    )
    .trim();

/// Convierte duraciones ISO 8601 de YouTube (p. ej. "PT3M45S").
Duration? parseIsoDuration(String? iso) {
  if (iso == null) return null;
  final m = RegExp(r'^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$').firstMatch(iso);
  if (m == null) return null;
  int part(int i) => int.tryParse(m.group(i) ?? '') ?? 0;
  return Duration(hours: part(1), minutes: part(2), seconds: part(3));
}

class MusicSourceException implements Exception {
  MusicSourceException(this.message);
  final String message;
  @override
  String toString() => message;
}
