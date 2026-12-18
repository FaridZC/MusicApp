import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt;

import '../../../core/config.dart';
import 'artwork.dart';
import 'music_source.dart';
import 'newpipe_streams.dart';
import 'youtube_music_client.dart';
import 'youtube_music_source.dart';

/// "Modo personal": lee YouTube directamente, como hace NewPipe, sin la
/// YouTube Data API ni cuota.
///
/// En Android busca en **YouTube Music con el filtro "Canciones"** (vía
/// NewPipe): cada resultado es el audio oficial del disco con la portada
/// del álbum, no el videoclip. Las recomendaciones salen de la "radio" de
/// YouTube Music. En escritorio, sin NewPipe, se usa la búsqueda de videos.
///
/// Usa la librería `youtube_explode_dart`. Si YouTube cambia algo y deja de
/// funcionar, casi siempre basta con subir la versión de esa librería
/// (Dependabot abre el PR solo; ver `.github/dependabot.yml`).
///
/// No funciona en la web (el navegador bloquea estas peticiones), por eso
/// allí se sigue usando [YoutubeMusicSource].
class YoutubeDirectSource implements MusicSource, ArtistCatalog, AlbumCatalog {
  YoutubeDirectSource({
    yt.YoutubeExplode? client,
    this.charts,
    this.newPipe,
    this.catalog,
    http.Client? httpClient,
  }) : _yt = client ?? yt.YoutubeExplode(),
       _http = httpClient ?? http.Client();

  final http.Client _http;

  /// Extractor de NewPipe (solo Android). Es la vía principal para el audio.
  final NewPipeStreams? newPipe;

  /// Catálogo de YouTube Music cuando no hay NewPipe (iPhone, computadora):
  /// [YoutubeMusicClient], escrito en Dart.
  final MusicCatalog? catalog;

  /// Búsqueda, radio, sugerencias y álbumes: NewPipe en Android; si no,
  /// [catalog].
  MusicCatalog? get _catalog => newPipe ?? catalog;

  /// Para artistas (búsqueda y álbumes) se prefiere YouTube Music leído
  /// desde Dart también en Android: NewPipe busca los álbumes en la pestaña
  /// "Lanzamientos" del canal, que muchos artistas no tienen, y su foto a
  /// veces es una miniatura de video. NewPipe queda de reserva.
  List<MusicCatalog> get _artistCatalogs => [?catalog, ?newPipe];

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
    return _cached('search:$q:$limit', () async {
      final np = _catalog;
      if (np == null) return _search(q, limit);
      try {
        return (await np.musicSearch(q))
            .map(_songTrack)
            .nonNulls
            .take(limit)
            .toList();
      } catch (e) {
        // iPhone: si YouTube Music falla, se buscan videos de YouTube.
        if (newPipe == null) return _search(q, limit);
        throw MusicSourceException(
          'No se pudo buscar en YouTube Music. Revisa tu conexión. ($e)',
        );
      }
    });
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
      final q = 'top canciones $country ${DateTime.now().year}';
      final np = _catalog;
      if (np != null) {
        try {
          final songs = (await np.musicSearch(q)).map(_songTrack).nonNulls;
          if (songs.isNotEmpty) return songs.take(limit).toList();
        } catch (_) {
          // Seguimos con la búsqueda de videos.
        }
      }
      return _search(q, limit);
    });
  }

  @override
  Future<List<Track>> related(Track track, {int limit = 20}) {
    return _cached('related:${track.key}:$limit', () async {
      final np = _catalog;
      if (np != null) {
        try {
          final radio = (await np.radio(track.sourceId))
              .map(_songTrack)
              .nonNulls
              .where((t) => t != track)
              .take(limit)
              .toList();
          if (radio.isNotEmpty) return radio;
        } catch (_) {
          // Sin radio, probamos con los videos relacionados.
        }
      }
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

  /// Sugerencias de búsqueda (como en YouTube) para lo que se va escribiendo.
  Future<List<String>> suggestions(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final np = _catalog;
    List<String> list;
    try {
      list = np != null
          ? await np.suggestions(q)
          : await _yt.search.getQuerySuggestions(q);
    } catch (_) {
      if (np == null || newPipe != null) rethrow;
      list = await _yt.search.getQuerySuggestions(q);
    }
    return list.take(8).toList();
  }

  @override
  Future<List<Artist>> searchArtists(String query, {int limit = 6}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final hit = _artistCache[q];
    if (hit != null && DateTime.now().difference(hit.$1) < _cacheTtl) {
      return hit.$2;
    }
    for (final np in _artistCatalogs) {
      try {
        final found = [
          for (final m in await np.musicSearch(q, filter: 'music_artists'))
            if (m['id'] case final String id when id.startsWith('UC'))
              Artist(
                id: id,
                name: cleanArtist(m['name'] as String? ?? ''),
                imageUrl: _artistPhoto(m['thumb'] as String?),
              ),
        ].take(limit).toList();
        if (found.isNotEmpty) {
          _artistCache[q] = (DateTime.now(), found);
          return found;
        }
      } catch (_) {
        // Probamos con el siguiente; al final, la búsqueda de canales.
      }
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
      final np = _catalog;
      if (np != null && name != null && name.isNotEmpty) {
        try {
          final songs = (await np.musicSearch(name)).map(_songTrack).nonNulls;
          final key = normalizeName(name);
          final own = songs
              .where((t) => normalizeName(t.artist).contains(key))
              .toList();
          final picked = own.length >= 5 ? own : songs.toList();
          if (picked.isNotEmpty) return picked.take(limit).toList();
        } catch (_) {
          // Seguimos con la búsqueda de videos.
        }
      }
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

  /// Artistas de estilo parecido (lo que en otras apps sale como "Los fans
  /// también escuchan"). Usa Deezer, que no pide clave. Sus ids empiezan con
  /// `deezer:`; al abrirlos se buscan sus canciones por el nombre.
  Future<List<Artist>> relatedArtists(String name, {int limit = 10}) async {
    final q = name.trim();
    if (q.isEmpty) return const [];
    Future<Map<String, dynamic>> get(String path, Map<String, String> p) async {
      final res = await _http
          .get(Uri.https('api.deezer.com', path, p))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      return jsonDecode(res.body) as Map<String, dynamic>;
    }

    final found = await get('/search/artist', {'q': q, 'limit': '1'});
    final first = (found['data'] as List?)?.cast<Map>().firstOrNull;
    if (first == null) return const [];
    final related = await get('/artist/${first['id']}/related', {
      'limit': '$limit',
    });
    return [
      for (final a in (related['data'] as List? ?? const []).cast<Map>())
        Artist(
          id: 'deezer:${a['id']}',
          name: a['name'] as String? ?? '',
          imageUrl:
              a['picture_big'] as String? ?? a['picture_medium'] as String?,
        ),
    ].where((a) => a.name.isNotEmpty).toList();
  }

  // ───────── Álbumes (NewPipe en Android, YouTube Music en Dart en iPhone) ─────────

  @override
  bool get supportsAlbums => _catalog != null;

  final _albumCache = <String, (DateTime, List<Album>)>{};

  Future<List<Album>> _albums(
    String key,
    Future<List<Map<String, dynamic>>> Function() load,
  ) async {
    final hit = _albumCache[key];
    if (hit != null && DateTime.now().difference(hit.$1) < _cacheTtl) {
      return hit.$2;
    }
    final albums = [for (final m in await load()) ?albumFromMap(m)];
    _albumCache[key] = (DateTime.now(), albums);
    return albums;
  }

  @override
  Future<List<Album>> searchAlbums(String query, {int limit = 8}) async {
    final np = _catalog;
    final q = query.trim();
    if (np == null || q.isEmpty) return const [];
    final list = await _albums(
      'search:$q',
      () => np.musicSearch(q, filter: 'music_albums'),
    );
    return list.take(limit).toList();
  }

  @override
  Future<List<Album>> artistAlbums(String artistId) async {
    if (!artistId.startsWith('UC')) return const [];
    return _albums('artist:$artistId', () async {
      Object? error;
      for (final np in _artistCatalogs) {
        try {
          final list = await np.artistAlbums(artistId);
          if (list.isNotEmpty) return list;
        } catch (e) {
          error = e;
        }
      }
      if (error != null) throw error;
      return const [];
    });
  }

  @override
  Future<List<Track>> albumTracks(Album album) {
    final np = _catalog;
    if (np == null) return Future.value(const []);
    return _cached('album:${album.id}', () async {
      return [
        for (final m in await np.albumTracks(album.id))
          if (_songTrack(m) case final t?)
            // Todas con la portada del álbum (la de cada video es un
            // fotograma) y el artista del álbum si el video no lo trae.
            Track(
              source: t.source,
              sourceId: t.sourceId,
              title: t.title,
              artist: t.artist.isEmpty ? album.artist : t.artist,
              artworkUrl: album.artworkUrl ?? t.artworkUrl,
              duration: t.duration,
            ),
      ];
    });
  }

  @override
  Future<Album?> albumOf(Track track) async {
    if (_catalog == null) return null;
    // 1) Deezer dice cómo se llama el álbum de la canción.
    String? name;
    try {
      final res = await _http
          .get(
            Uri.https('api.deezer.com', '/search', {
              'q': '${track.artist} ${normalizeName(track.title)}',
              'limit': '5',
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        for (final r in (data['data'] as List? ?? const []).cast<Map>()) {
          final title = r['title'] as String? ?? '';
          final artist = (r['artist'] as Map?)?['name'] as String? ?? '';
          if (sameSong(track.title, track.artist, title, artist)) {
            name = (r['album'] as Map?)?['title'] as String?;
            break;
          }
        }
      }
    } catch (_) {
      // Sin Deezer: se busca con el nombre de la canción.
    }
    // 2) Se busca ese álbum en YouTube Music.
    final albums = await searchAlbums(
      '${name ?? track.title} ${track.artist}',
      limit: 10,
    );
    final artist = normalizeName(track.artist);
    bool sameArtist(Album a) {
      final other = normalizeName(a.artist);
      return other.contains(artist) || artist.contains(other);
    }

    if (name != null) {
      final wanted = normalizeName(name);
      for (final a in albums) {
        if (normalizeName(a.title) == wanted && sameArtist(a)) return a;
      }
    }
    // Sin nombre exacto: el primer álbum del mismo artista que tenga la
    // canción.
    for (final a in albums.where(sameArtist).take(3)) {
      final tracks = await albumTracks(a);
      if (tracks.any(
        (t) => sameSong(track.title, track.artist, t.title, t.artist),
      )) {
        return a;
      }
    }
    return null;
  }

  /// Convierte un resultado de YouTube Music (ver [NewPipeStreams]) en
  /// [Track], con la portada cuadrada del álbum.
  Track? _songTrack(Map<String, dynamic> m) {
    final vid = m['id'] as String?;
    final title = m['title'] as String?;
    if (vid == null || title == null) return null;
    final thumb = m['thumb'] as String?;
    final secs = (m['duration'] as num?)?.toInt() ?? -1;
    return Track(
      source: id,
      sourceId: vid,
      title: cleanTitle(title),
      artist: cleanArtist(m['artist'] as String? ?? ''),
      artworkUrl: thumb == null || thumb.contains('ytimg.com')
          ? youtubeSongArt(vid)
          : sizedArtwork(_https(thumb), 544),
      duration: secs > 0 ? Duration(seconds: secs) : null,
    );
  }

  static String? _artistPhoto(String? url) =>
      url == null ? null : sizedArtwork(_https(url), 544);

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
    // Cliente "visionOS" (el que usa NewPipe): sus enlaces suenan completos
    // sin el código anti-bots. Es la vía principal en iPhone (sin NewPipe).
    for (final l in await _visionOsLinks(videoId, errors)) {
      if (seen.add(l.url)) yield l;
    }
    // Cliente "iOS" de YouTube: de reserva (sin el código anti-bots YouTube
    // corta su audio a los ~39 s).
    for (final l in await _iosClientLinks(videoId, errors)) {
      if (seen.add(l.url)) yield l;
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

  // Cliente visionOS de YouTube, copiado de NewPipe Extractor v0.27.1
  // (ClientsConstants e InnertubeClientRequestInfo.ofVisionOsClient).
  // Si deja de funcionar, revisar esos archivos en una versión nueva.
  static const _visionOsVersion = '1.04';
  static const _visionOsModel = 'RealityDevice17,1';
  static const _visionOsOs = '26.6.0.23O770';
  static const _visionOsAgent =
      'com.google.visionos.youtube/$_visionOsVersion($_visionOsModel; U; '
      'CPU visionOS 26_6_0 like Mac OS X; US)';
  String? _visionOsVisitor;

  Map<String, dynamic> _visionOsContext() => {
    'context': {
      'client': {
        'clientName': 'VISIONOS',
        'clientVersion': _visionOsVersion,
        'clientScreen': 'WATCH',
        'platform': 'MOBILE',
        if (_visionOsVisitor != null) 'visitorData': _visionOsVisitor,
        'deviceMake': 'Apple',
        'deviceModel': _visionOsModel,
        'osName': 'visionOS',
        'osVersion': _visionOsOs,
        'hl': 'es',
        'gl': AppConfig.defaultRegion,
        'utcOffsetMinutes': 0,
      },
    },
  };

  static String _randomId(int length) {
    const abc =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
    final r = Random();
    return List.generate(length, (_) => abc[r.nextInt(abc.length)]).join();
  }

  /// Audio AAC (m4a) del cliente visionOS, pedido igual que NewPipe
  /// (POST por pedazos). Sirve en iPhone y de reserva en Android.
  Future<List<MediaLink>> _visionOsLinks(
    String videoId,
    List<String>? errors,
  ) async {
    const headers = {
      'User-Agent': _visionOsAgent,
      'X-Goog-Api-Format-Version': '2',
      'Content-Type': 'application/json',
    };
    try {
      if (_visionOsVisitor == null) {
        try {
          final res = await _http
              .post(
                Uri.parse(
                  'https://youtubei.googleapis.com/youtubei/v1/visitor_id'
                  '?prettyPrint=false',
                ),
                headers: headers,
                body: jsonEncode(_visionOsContext()),
              )
              .timeout(const Duration(seconds: 10));
          final json = jsonDecode(res.body) as Map<String, dynamic>;
          _visionOsVisitor =
              (json['responseContext'] as Map?)?['visitorData'] as String?;
        } catch (_) {
          // Sin visitorData también suele responder.
        }
      }
      final res = await _http
          .post(
            Uri.parse(
              'https://youtubei.googleapis.com/youtubei/v1/player'
              '?prettyPrint=false&t=${_randomId(12)}&id=$videoId',
            ),
            headers: headers,
            body: jsonEncode({
              ..._visionOsContext(),
              'videoId': videoId,
              'cpn': _randomId(16),
              'contentCheckOk': true,
              'racyCheckOk': true,
            }),
          )
          .timeout(const Duration(seconds: 15));
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final status = json['playabilityStatus'] as Map<String, dynamic>?;
      final data = json['streamingData'] as Map<String, dynamic>?;
      if (data == null) {
        throw Exception(
          status?['reason'] ?? status?['status'] ?? res.statusCode,
        );
      }
      final formats =
          (data['adaptiveFormats'] as List? ?? const [])
              .whereType<Map<String, dynamic>>()
              .where(
                (f) =>
                    f['url'] is String &&
                    '${f['mimeType']}'.startsWith('audio/mp4'),
              )
              .toList()
            ..sort(
              (a, b) => ((b['bitrate'] as num?) ?? 0).compareTo(
                (a['bitrate'] as num?) ?? 0,
              ),
            );
      return [
        for (final f in formats.take(1))
          MediaLink(
            Uri.parse(f['url'] as String),
            headers: const {'User-Agent': _visionOsAgent},
            label: 'visionOS',
            postRequests: true,
          ),
      ];
    } catch (e) {
      errors?.add('visionOS: ${'$e'.split('\n').first}');
      return const [];
    }
  }

  /// Enlaces del cliente iOS de YouTube: primero la lista HLS de solo audio
  /// y, de reserva, el audio AAC (m4a) directo.
  Future<List<MediaLink>> _iosClientLinks(
    String videoId,
    List<String>? errors,
  ) async {
    final client = yt.YoutubeApiClient.ios;
    final info = (client.payload['context'] as Map)['client'] as Map;
    final userAgent = info['userAgent'] as String;
    final headers = {'User-Agent': userAgent};
    try {
      final res = await _http
          .post(
            Uri.parse(client.apiUrl),
            headers: {
              ...headers,
              'Content-Type': 'application/json',
              'X-Youtube-Client-Name': '5',
              'X-Youtube-Client-Version': '${info['clientVersion']}',
              'Origin': 'https://www.youtube.com',
            },
            body: jsonEncode({...client.payload, 'videoId': videoId}),
          )
          .timeout(const Duration(seconds: 15));
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final status = json['playabilityStatus'] as Map<String, dynamic>?;
      final data = json['streamingData'] as Map<String, dynamic>?;
      if (data == null) {
        throw Exception(
          status?['reason'] ?? status?['status'] ?? res.statusCode,
        );
      }
      final links = <MediaLink>[];
      // Primero HLS: el m4a directo de este cliente se corta (403) pasado el
      // primer MB sin el código anti-bots de YouTube (la canción se detenía
      // a los ~39 s y no volvía a sonar tras pausar). HLS no lo pide.
      final hls = data['hlsManifestUrl'] as String?;
      if (hls != null) {
        final audio = await _hlsAudioPlaylist(Uri.parse(hls), headers);
        links.add(MediaLink(audio ?? Uri.parse(hls), label: 'ios-hls'));
      }
      final formats =
          (data['adaptiveFormats'] as List? ?? const [])
              .whereType<Map<String, dynamic>>()
              .where(
                (f) =>
                    f['url'] is String &&
                    '${f['mimeType']}'.startsWith('audio/mp4'),
              )
              .toList()
            ..sort(
              (a, b) => ((b['bitrate'] as num?) ?? 0).compareTo(
                (a['bitrate'] as num?) ?? 0,
              ),
            );
      for (final f in formats.take(1)) {
        links.add(
          MediaLink(
            Uri.parse(f['url'] as String),
            headers: headers,
            label: 'ios',
          ),
        );
      }
      return links;
    } catch (e) {
      errors?.add('ios: ${'$e'.split('\n').first}');
      return const [];
    }
  }

  /// De la lista HLS maestra, la de solo audio de mejor calidad (AAC 128k,
  /// grupo 234; si no, la que haya). Así no se baja video.
  Future<Uri?> _hlsAudioPlaylist(
    Uri master,
    Map<String, String> headers,
  ) async {
    try {
      final res = await _http
          .get(master, headers: headers)
          .timeout(const Duration(seconds: 10));
      return hlsAudioPlaylist(res.body);
    } catch (_) {
      return null;
    }
  }

  /// Clientes de youtube_explode_dart que se prueban si NewPipe falla.
  static final _streamClients = <(String, List<yt.YoutubeApiClient>?)>[
    ('auto', null),
    ('androidVr', [yt.YoutubeApiClient.androidVr]),
  ];

  void close() {
    _yt.close();
    _http.close();
  }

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

/// Convierte un resultado de álbum de NewPipe en [Album].
Album? albumFromMap(Map<String, dynamic> m) {
  final id = m['id'] as String?;
  final title = m['title'] as String?;
  if (id == null || title == null || title.isEmpty) return null;
  final thumb = m['thumb'] as String?;
  final count = (m['count'] as num?)?.toInt();
  return Album(
    id: id,
    title: title,
    artist: cleanArtist(m['artist'] as String? ?? ''),
    artworkUrl: thumb == null
        ? null
        : sizedArtwork(thumb.startsWith('//') ? 'https:$thumb' : thumb, 544),
    trackCount: count == null || count <= 0 ? null : count,
  );
}

/// Lee una lista HLS maestra de YouTube y devuelve la lista de solo audio de
/// mejor calidad (grupo 234 = AAC 128k, 233 = AAC 48k), o null si no hay.
Uri? hlsAudioPlaylist(String master) {
  final audio = RegExp(r'^#EXT-X-MEDIA:(.*TYPE=AUDIO.*)$', multiLine: true);
  final found = <String, Uri>{};
  for (final m in audio.allMatches(master)) {
    final attrs = m.group(1)!;
    final uri = RegExp(r'URI="([^"]+)"').firstMatch(attrs)?.group(1);
    final group = RegExp(r'GROUP-ID="([^"]+)"').firstMatch(attrs)?.group(1);
    if (uri != null) found[group ?? ''] = Uri.parse(uri);
  }
  return found['234'] ?? found['233'] ?? found.values.firstOrNull;
}
