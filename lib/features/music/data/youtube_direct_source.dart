import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt;

import 'music_source.dart';
import 'newpipe_streams.dart';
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
  YoutubeDirectSource({yt.YoutubeExplode? client, this.charts, this.newPipe})
    : _yt = client ?? yt.YoutubeExplode();

  /// Extractor de NewPipe (solo Android). Es la vía principal para el audio.
  final NewPipeStreams? newPipe;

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
  Future<List<Track>> artistTracks(
    String artistId, {
    String? name,
    int limit = 40,
  }) {
    return _cached('artist:$artistId:$limit', () async {
      // La página del canal de YouTube cambió y ya no trae títulos ni
      // duraciones; buscamos por el nombre del artista y dejamos primero
      // lo subido por su canal.
      final videos = <yt.Video>[];
      if (name != null && name.isNotEmpty) {
        videos.addAll(await _searchVideos(name, limit * 2));
      }
      final own = videos.where((v) => v.channelId.value == artistId).toList();
      final picked = own.length >= 8
          ? own
          : [...own, ...videos.where((v) => !own.contains(v))];
      if (picked.isEmpty) {
        final uploads = await _yt.channels
            .getUploads(artistId)
            .take(limit)
            .toList();
        picked.addAll(uploads.where((v) => v.title.isNotEmpty));
      }
      return picked.map(_toTrack).take(limit).toList();
    });
  }

  static String _https(String url) => url.startsWith('//') ? 'https:$url' : url;

  /// Lo que hay disponible para un video según NewPipe (audio y video).
  /// Null si NewPipe no está (web/escritorio) o falló.
  Future<StreamSet?> availableStreams(String videoId) async {
    final np = newPipe;
    if (np == null) return null;
    try {
      return await np.fetch(videoId);
    } catch (_) {
      return null;
    }
  }

  /// Enlaces posibles del audio de un video, del mejor al de reserva.
  ///
  /// Primero NewPipe Extractor (lo que usa la app NewPipe). Si falla, la
  /// librería en Dart con varios "clientes" de YouTube. Como último recurso,
  /// video+audio en 360p (solo se escucha el sonido). El reproductor usa el
  /// primero que abra; los errores de cada intento se anotan en [errors].
  Stream<MediaLink> audioLinks(
    String videoId, {
    List<String>? errors,
    bool fresh = false,
  }) async* {
    final seen = <Uri>{};
    final muxed = <MediaLink>[];
    final np = newPipe;
    if (np != null) {
      if (fresh) np.forget(videoId);
      try {
        final set = await np.fetch(videoId);
        for (final l in set.audio.take(3)) {
          if (seen.add(l.url)) yield l;
        }
        // De menor a mayor calidad: gasta menos datos.
        muxed.addAll(set.video.reversed);
      } catch (e) {
        errors?.add('NewPipe: ${'$e'.split('\n').first}');
      }
    }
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
        if (seen.add(best)) yield MediaLink(best, label: name);
      }
      muxed.addAll(manifest.muxed.map((s) => MediaLink(s.url, label: name)));
    }
    for (final l in muxed) {
      if (seen.add(l.url)) yield l;
    }
  }

  /// Clientes de youtube_explode_dart que se prueban si NewPipe falla.
  static final _streamClients = <(String, List<yt.YoutubeApiClient>?)>[
    ('auto', null),
    ('androidVr', [yt.YoutubeApiClient.androidVr]),
  ];

  void close() => _yt.close();

  Future<List<Track>> _search(String q, int limit) async =>
      (await _searchVideos(q, limit)).map(_toTrack).toList();

  Future<List<yt.Video>> _searchVideos(String q, int limit) async {
    try {
      final videos = <yt.Video>[];
      yt.VideoSearchList? page = await _yt.search.search(q);
      while (page != null && videos.length < limit) {
        videos.addAll(page.where((v) => !v.isLive && v.duration != null));
        if (videos.length >= limit || page.isEmpty) break;
        page = await page.nextPage();
      }
      return videos.take(limit).toList();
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
