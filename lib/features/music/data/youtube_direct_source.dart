import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt;

import 'music_source.dart';
import 'youtube_music_source.dart';

/// "Modo personal": lee YouTube directamente, como hace NewPipe, sin la
/// YouTube Data API. No tiene cuota y los resultados son los mismos que en
/// la búsqueda de YouTube.
///
/// Usa la librería `youtube_explode_dart`. Si YouTube cambia algo y deja de
/// funcionar, casi siempre basta con subir la versión de esa librería
/// (Dependabot abre el PR solo; ver `.github/dependabot.yml`).
///
/// No funciona en la web (el navegador bloquea estas peticiones), por eso
/// allí se sigue usando [YoutubeMusicSource].
class YoutubeDirectSource implements MusicSource {
  YoutubeDirectSource({yt.YoutubeExplode? client, this.charts})
    : _yt = client ?? yt.YoutubeExplode();

  final yt.YoutubeExplode _yt;

  /// Fuente con la API oficial, solo para los rankings por país (cuestan 1
  /// unidad de cuota, no 100 como una búsqueda). Si es null, los rankings se
  /// arman con una búsqueda.
  final MusicSource? charts;

  final _cache = <String, (DateTime, List<Track>)>{};
  static const _cacheTtl = Duration(minutes: 30);

  /// Se guarda como 'youtube' para que favoritos, listas y canciones
  /// compartidas sigan funcionando igual que con la API.
  @override
  String get id => 'youtube';

  @override
  MusicSourceCapabilities get capabilities => const MusicSourceCapabilities(
    backgroundPlayback: true,
    offlineDownloads: false,
    requiresVisiblePlayer: false,
  );

  @override
  Future<List<Track>> search(String query, {int limit = 20}) {
    final q = query.trim();
    if (q.isEmpty) return Future.value(const []);
    return _cached('search:$q:$limit', () => _search(q, limit));
  }

  @override
  Future<List<Track>> topTracks({required String region, int limit = 25}) {
    return _cached('top:$region:$limit', () async {
      final api = charts;
      if (api != null) {
        try {
          return await api.topTracks(region: region, limit: limit);
        } catch (_) {
          // Sin cuota o sin clave: seguimos con la búsqueda.
        }
      }
      final country = _countryNames[region] ?? region;
      return _search('top canciones $country ${DateTime.now().year}', limit);
    });
  }

  @override
  Future<List<Track>> related(Track track, {int limit = 20}) {
    return _cached('related:${track.key}:$limit', () async {
      try {
        final video = await _yt.videos.get(track.sourceId);
        final list = await _yt.videos.getRelatedVideos(video);
        if (list != null && list.isNotEmpty) {
          return list
              .where((v) => !v.isLive && v.duration != null)
              .map(_toTrack)
              .where((t) => t != track)
              .take(limit)
              .toList();
        }
      } catch (_) {
        // Si falla, buscamos por artista como hacía la versión con API.
      }
      final byArtist = await _search(track.artist, limit + 1);
      return byArtist.where((t) => t != track).take(limit).toList();
    });
  }

  /// Enlace directo al audio de un video (dura unas horas).
  Future<Uri> audioUrl(String videoId) async {
    final manifest = await _yt.videos.streams.getManifest(videoId);
    final audio = manifest.audioOnly;
    if (audio.isEmpty) {
      throw MusicSourceException('Este video no tiene audio disponible.');
    }
    // AAC (mp4) es el formato que mejor reproducen los Android antiguos.
    final mp4 = audio.where((s) => s.container == yt.StreamContainer.mp4);
    return (mp4.isNotEmpty ? mp4 : audio).withHighestBitrate().url;
  }

  void close() => _yt.close();

  Future<List<Track>> _search(String q, int limit) async {
    try {
      final tracks = <Track>[];
      yt.VideoSearchList? page = await _yt.search.search(q);
      while (page != null && tracks.length < limit) {
        tracks.addAll(
          page.where((v) => !v.isLive && v.duration != null).map(_toTrack),
        );
        if (tracks.length >= limit || page.isEmpty) break;
        page = await page.nextPage();
      }
      return tracks.take(limit).toList();
    } catch (e) {
      throw MusicSourceException('No se pudo buscar en YouTube: $e');
    }
  }

  Track _toTrack(yt.Video v) => Track(
    source: id,
    sourceId: v.id.value,
    title: cleanTitle(v.title),
    artist: cleanArtist(v.author),
    artworkUrl: v.thumbnails.highResUrl,
    duration: v.duration,
  );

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

  static const _countryNames = {
    'PE': 'Perú',
    'MX': 'México',
    'AR': 'Argentina',
    'CL': 'Chile',
    'CO': 'Colombia',
    'EC': 'Ecuador',
    'BO': 'Bolivia',
    'VE': 'Venezuela',
    'ES': 'España',
    'US': 'Estados Unidos',
  };
}
