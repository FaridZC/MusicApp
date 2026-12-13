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
class YoutubeDirectSource implements MusicSource, ArtistCatalog {
  YoutubeDirectSource({yt.YoutubeExplode? client, this.charts})
    : _yt = client ?? yt.YoutubeExplode();

  final yt.YoutubeExplode _yt;

  /// Fuente con la API oficial, solo para los rankings por país (cuestan 1
  /// unidad de cuota, no 100 como una búsqueda). Si es null, los rankings se
  /// arman con una búsqueda.
  final MusicSource? charts;

  final _cache = <String, (DateTime, List<Track>)>{};
  final _artistCache = <String, (DateTime, List<Artist>)>{};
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

  @override
  Future<List<Artist>> searchArtists(String query, {int limit = 6}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final hit = _artistCache[q];
    if (hit != null && DateTime.now().difference(hit.$1) < _cacheTtl) {
      return hit.$2;
    }
    final list = await _yt.search.searchContent(
      q,
      filter: yt.TypeFilters.channel,
    );
    final artists = list
        .whereType<yt.SearchChannel>()
        .map(
          (c) => Artist(
            id: c.id.value,
            name: cleanArtist(c.name),
            imageUrl: c.thumbnails.isEmpty
                ? null
                : _https(c.thumbnails.last.url.toString()),
          ),
        )
        .take(limit)
        .toList();
    _artistCache[q] = (DateTime.now(), artists);
    return artists;
  }

  @override
  Future<List<Track>> artistTracks(String artistId, {int limit = 40}) {
    return _cached('artist:$artistId:$limit', () async {
      List<yt.Video> videos;
      try {
        final page = await _yt.channels.getUploadsFromPage(
          artistId,
          videoSorting: yt.VideoSorting.popularity,
        );
        videos = page.toList();
      } catch (_) {
        // Si la página del canal cambia, usamos sus últimas subidas.
        videos = await _yt.channels.getUploads(artistId).take(limit).toList();
      }
      return videos.where((v) => !v.isLive).map(_toTrack).take(limit).toList();
    });
  }

  static String _https(String url) => url.startsWith('//') ? 'https:$url' : url;

  /// Enlaces posibles del audio de un video, del mejor al de reserva.
  ///
  /// YouTube a veces rechaza (error 403) los enlaces que da a ciertos
  /// "clientes", así que se prueban varios: el reproductor usa el primero
  /// que abra. Los errores de cada intento se anotan en [errors].
  /// Los enlaces duran unas horas.
  Stream<Uri> audioUrls(String videoId, {List<String>? errors}) async* {
    final seen = <Uri>{};
    final muxed = <Uri>[];
    for (final (name, clients) in _streamClients) {
      final yt.StreamManifest manifest;
      try {
        manifest = await _yt.videos.streams.getManifest(
          videoId,
          ytClients: clients,
        );
      } catch (e) {
        errors?.add('$name: ${'$e'.split('\n').first}');
        continue;
      }
      final audio = manifest.audioOnly;
      if (audio.isNotEmpty) {
        // AAC (mp4) es el formato que mejor reproducen los Android antiguos.
        final mp4 = audio.where((s) => s.container == yt.StreamContainer.mp4);
        final best = (mp4.isNotEmpty ? mp4 : audio).withHighestBitrate().url;
        if (seen.add(best)) yield best;
      } else {
        errors?.add('$name: sin audio');
      }
      // Video+audio en 360p: más pesado, pero YouTube casi nunca lo bloquea.
      muxed.addAll(manifest.muxed.map((s) => s.url));
    }
    for (final url in muxed) {
      if (seen.add(url)) yield url;
    }
  }

  /// Clientes de YouTube que se prueban, en orden. `null` deja que la
  /// librería elija (lo que sus autores recomiendan en cada versión).
  static final _streamClients = <(String, List<yt.YoutubeApiClient>?)>[
    ('androidVr', [yt.YoutubeApiClient.androidVr]),
    ('auto', null),
    ('ios', [yt.YoutubeApiClient.ios]),
    ('tv', [yt.YoutubeApiClient.tv]),
  ];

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
