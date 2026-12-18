import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config.dart';
import '../../../core/messenger.dart';
import '../../auth/auth_providers.dart';
import '../karaoke/karaoke_controller.dart';
import '../player/audio_engine.dart';
import '../player/playback_engine.dart';
import '../player/player_controller.dart';
import '../player/youtube_engine.dart';
import 'artwork.dart';
import 'download_repository.dart';
import 'library_repository.dart';
import 'music_source.dart';
import 'newpipe_streams.dart';
import 'youtube_music_client.dart';
import 'youtube_direct_source.dart';
import 'youtube_music_source.dart';

/// Servicio de audio en segundo plano. Solo existe en Android; `main()` lo
/// crea y lo pasa con `overrideWithValue`.
final backgroundAudioProvider = Provider<BackgroundAudio?>((ref) => null);

/// Fuente de música activa. Para cambiar de fuente basta con devolver otra
/// implementación de [MusicSource] aquí.
///
/// En el celular (y escritorio) se usa el "modo personal": YouTube leído
/// directamente, sin cuota. En la web el navegador no lo permite, así que
/// allí se usa la API oficial.
final musicSourceProvider = Provider<MusicSource>((ref) {
  final api = YoutubeMusicSource(apiKey: AppConfig.youtubeApiKey);
  if (kIsWeb) return api;
  final direct = YoutubeDirectSource(
    charts: AppConfig.hasYoutube ? api : null,
    newPipe: NewPipeStreams.supported ? NewPipeStreams() : null,
    // YouTube Music leído desde Dart: catálogo en iPhone y computadora; en
    // Android, solo para artistas (búsqueda y álbumes), con NewPipe de
    // reserva.
    catalog: YoutubeMusicClient(),
  );
  ref.onDispose(direct.close);
  return direct;
});

final topTracksProvider = FutureProvider<List<Track>>((ref) {
  return ref
      .watch(musicSourceProvider)
      .topTracks(region: AppConfig.defaultRegion);
});

final searchQueryProvider = NotifierProvider<SearchQuery, String>(
  SearchQuery.new,
);

class SearchQuery extends Notifier<String> {
  @override
  String build() => '';
  void set(String value) => state = value;
}

final searchResultsProvider = FutureProvider<List<Track>>((ref) {
  final query = ref.watch(searchQueryProvider);
  return ref.watch(musicSourceProvider).search(query);
});

/// Sugerencias de búsqueda (como en YouTube) para lo que se va escribiendo.
/// Vacío si la fuente no las tiene (la API oficial en la web).
final searchSuggestionsProvider = FutureProvider.autoDispose
    .family<List<String>, String>((ref, query) async {
      final source = ref.watch(musicSourceProvider);
      if (query.trim().isEmpty || source is! YoutubeDirectSource) {
        return const [];
      }
      try {
        return await source.suggestions(query);
      } catch (_) {
        return const [];
      }
    });

/// Búsquedas recientes (guardadas en el celular), la más nueva primero.
final recentSearchesProvider = NotifierProvider<RecentSearches, List<String>>(
  RecentSearches.new,
);

class RecentSearches extends Notifier<List<String>> {
  static const _key = 'recent_searches';
  static const _max = 12;

  @override
  List<String> build() {
    _load();
    return const [];
  }

  Future<void> _load() async {
    final saved = (await SharedPreferences.getInstance()).getStringList(_key);
    if (saved != null && state.isEmpty) state = saved;
  }

  Future<void> add(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    state = [
      q,
      ...state.where((s) => s.toLowerCase() != q.toLowerCase()),
    ].take(_max).toList();
    await (await SharedPreferences.getInstance()).setStringList(_key, state);
  }

  Future<void> remove(String query) async {
    state = state.where((s) => s != query).toList();
    await (await SharedPreferences.getInstance()).setStringList(_key, state);
  }
}

/// Artistas (canales) que coinciden con la búsqueda. Vacío si la fuente no
/// sabe buscar artistas (la API oficial en la web).
final artistResultsProvider = FutureProvider<List<Artist>>((ref) async {
  final query = ref.watch(searchQueryProvider);
  final source = ref.watch(musicSourceProvider);
  if (source is! ArtistCatalog || query.trim().isEmpty) return const [];
  try {
    return await (source as ArtistCatalog).searchArtists(query);
  } catch (_) {
    return const []; // Sin artistas, la búsqueda de canciones sigue igual.
  }
});

/// Artistas de estilo parecido al primero que coincide con la búsqueda.
final relatedArtistsProvider = FutureProvider<List<Artist>>((ref) async {
  final query = ref.watch(searchQueryProvider);
  final source = ref.watch(musicSourceProvider);
  if (source is! YoutubeDirectSource || query.trim().isEmpty) return const [];
  final artists = await ref.watch(artistResultsProvider.future);
  final seed = artists.isEmpty ? query : artists.first.name;
  try {
    final shown = {for (final a in artists) a.name.toLowerCase()};
    return (await source.relatedArtists(seed))
        .where((a) => !shown.contains(a.name.toLowerCase()))
        .toList();
  } catch (_) {
    return const [];
  }
});

/// "Elegido para ti": la radio de lo último que escuchaste y de tus
/// favoritos, mezclada y sin repetir lo que acabas de oír.
final recommendationsProvider = FutureProvider<List<Track>>((ref) async {
  final source = ref.watch(musicSourceProvider);
  final repo = ref.watch(libraryRepositoryProvider);
  final hidden = (await ref.watch(notInterestedProvider.future)).toSet();
  final recent = [
    for (final t in await repo.recentlyPlayed(limit: 10))
      if (!hidden.contains(t)) t,
  ];
  final favs = await repo.favorites();
  final seeds = <Track>{
    ...recent.take(3),
    ...favs.where((t) => !hidden.contains(t)).take(2),
  }.toList();
  if (seeds.isEmpty) return const [];
  final lists = await Future.wait([
    for (final s in seeds)
      source.related(s, limit: 12).catchError((Object _) => <Track>[]),
  ]);
  // Ni lo que acabas de oír ni lo que marcaste "No me interesa".
  final skip = {...recent.take(10), ...hidden};
  final out = <Track>[];
  // Intercala: 1.ª de cada radio, luego 2.ª de cada una, etc.
  for (var i = 0; out.length < 25; i++) {
    var any = false;
    for (final l in lists) {
      if (i < l.length) {
        any = true;
        if (skip.add(l[i])) out.add(l[i]);
      }
    }
    if (!any) break;
  }
  return out;
});

/// Canciones de un artista: (id del canal, nombre).
final artistTracksProvider =
    FutureProvider.family<List<Track>, (String, String)>((ref, artist) {
      final source = ref.watch(musicSourceProvider);
      if (source is! ArtistCatalog) return const <Track>[];
      return (source as ArtistCatalog).artistTracks(artist.$1, name: artist.$2);
    });

/// Fuente de álbumes, si la de ahora los tiene en este dispositivo.
AlbumCatalog? _albumCatalog(Ref ref) {
  final source = ref.watch(musicSourceProvider);
  if (source is! AlbumCatalog) return null;
  final catalog = source as AlbumCatalog;
  return catalog.supportsAlbums ? catalog : null;
}

/// Si hay álbumes (en Android): muestra "Ir al álbum" y las secciones.
final albumsSupportedProvider = Provider<bool>(
  (ref) => _albumCatalog(ref) != null,
);

/// Álbumes que coinciden con lo que se busca (sección "Álbumes").
final albumResultsProvider = FutureProvider<List<Album>>((ref) async {
  final query = ref.watch(searchQueryProvider);
  final catalog = _albumCatalog(ref);
  if (catalog == null || query.trim().isEmpty) return const [];
  try {
    return await catalog.searchAlbums(query);
  } catch (_) {
    return const [];
  }
});

/// Álbumes de un artista (fila en su perfil).
final artistAlbumsProvider = FutureProvider.family<List<Album>, String>((
  ref,
  artistId,
) async {
  final catalog = _albumCatalog(ref);
  if (catalog == null) return const [];
  try {
    return await catalog.artistAlbums(artistId);
  } catch (_) {
    return const [];
  }
});

final albumTracksProvider = FutureProvider.family<List<Track>, Album>((
  ref,
  album,
) {
  final catalog = _albumCatalog(ref);
  if (catalog == null) return const <Track>[];
  return catalog.albumTracks(album);
});

/// El álbum de una canción ("Ir al álbum").
final albumOfProvider = FutureProvider.family<Album?, Track>((ref, track) {
  final catalog = _albumCatalog(ref);
  if (catalog == null) return null;
  return catalog.albumOf(track);
});

final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  if (!AppConfig.hasSupabase) return LocalLibraryRepository();
  ref.watch(currentUserProvider); // nuevo repositorio al cambiar de cuenta
  return SupabaseLibraryRepository(ref.watch(supabaseProvider));
});

final playbackEngineProvider = Provider<PlaybackEngine>((ref) {
  final background = ref.watch(backgroundAudioProvider);
  final source = ref.watch(musicSourceProvider);
  if (background != null && source is YoutubeDirectSource) {
    // La app es para escuchar: solo audio, con la portada del álbum.
    final engine = AudioEngine(
      background,
      source.audioLinks,
      // Karaoke encendido: suena la mezcla con la voz más baja.
      localFile: (t) =>
          ref.read(karaokeProvider.notifier).fileFor(t) ??
          ref.read(downloadsProvider.notifier).localAudio(t),
      artworkFor: (t) => ref.read(trackArtworkProvider(t)),
    );
    ref.onDispose(engine.dispose);
    return engine;
  }
  final desktop =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);
  final engine = desktop ? UnsupportedEngine() : YoutubeEngine();
  ref.onDispose(engine.dispose);
  return engine;
});

/// Dependencias del reproductor; se inyectan para poder probarlo.
class PlayerDeps {
  const PlayerDeps({
    required this.engine,
    required this.source,
    this.onTrackStarted,
    this.random,
    this.isFavorite,
    this.toggleFavorite,
  });
  final PlaybackEngine engine;
  final MusicSource source;
  final void Function(Track track)? onTrackStarted;
  final Random? random;

  /// Para el corazón de la notificación.
  final Future<bool> Function(Track track)? isFavorite;
  final Future<void> Function(Track track)? toggleFavorite;
}

/// Conecta el reproductor con la fuente, el motor y el historial.
final playerDepsProvider = Provider<PlayerDeps>((ref) {
  final engine = ref.watch(playbackEngineProvider);
  return PlayerDeps(
    engine: engine,
    source: ref.watch(musicSourceProvider),
    onTrackStarted: (track) async {
      unawaited(_findBetterArtwork(ref, engine, track));
      try {
        await ref.read(libraryRepositoryProvider).recordPlay(track);
        ref.invalidate(recentlyPlayedProvider);
      } catch (_) {
        // El historial no debe interrumpir la música.
      }
    },
    isFavorite: (t) async =>
        (await ref.read(favoritesProvider.future)).contains(t),
    toggleFavorite: (t) => ref.read(libraryActionsProvider).toggleFavorite(t),
  );
});

/// Al sonar una canción, busca la portada del álbum en alta calidad
/// (Deezer o Apple) una sola vez y la recuerda. Así también se actualizan
/// las canciones viejas guardadas con la miniatura del video.
Future<void> _findBetterArtwork(
  Ref ref,
  PlaybackEngine engine,
  Track track,
) async {
  if (kIsWeb) return; // Esas fuentes no permiten pedirlas desde el navegador.
  final overrides = ref.read(artworkOverridesProvider.notifier);
  if (!overrides.known(track)) {
    try {
      await overrides.set(
        track,
        await ref.read(coverArtServiceProvider).find(track),
      );
    } catch (_) {
      return;
    }
  }
  final best = ref.read(trackArtworkProvider(track));
  if (best != null && best != track.artworkUrl && engine is AudioEngine) {
    engine.updateArtwork(track, best);
  }
}

final favoritesProvider = FutureProvider<List<Track>>(
  (ref) => ref.watch(libraryRepositoryProvider).favorites(),
);

final isFavoriteProvider = FutureProvider.family<bool, Track>(
  (ref, track) async =>
      (await ref.watch(favoritesProvider.future)).contains(track),
);

final playlistsProvider = FutureProvider<List<Playlist>>(
  (ref) => ref.watch(libraryRepositoryProvider).playlists(),
);

final playlistTracksProvider = FutureProvider.family<List<Track>, String>(
  (ref, id) => ref.watch(libraryRepositoryProvider).playlistTracks(id),
);

final recentlyPlayedProvider = FutureProvider<List<Track>>(
  (ref) => ref.watch(libraryRepositoryProvider).recentlyPlayed(),
);

/// Canciones marcadas "No me interesa" (no se usan para recomendar).
final notInterestedProvider = FutureProvider<List<Track>>((ref) async {
  try {
    return await ref.watch(libraryRepositoryProvider).notInterested();
  } catch (_) {
    return const [];
  }
});

/// Acciones de biblioteca que además refrescan las pantallas afectadas.
/// Si algo falla, se avisa en pantalla (antes fallaba sin decir nada).
class LibraryActions {
  LibraryActions(this._ref);
  final Ref _ref;
  LibraryRepository get _repo => _ref.read(libraryRepositoryProvider);

  Future<T> _guard<T>(String what, Future<T> Function() action) async {
    try {
      return await action();
    } catch (e) {
      showAppMessage('No se pudo $what: $e');
      rethrow;
    }
  }

  Future<void> toggleFavorite(Track track) =>
      _guard('guardar en Favoritos', () async {
        final fav = await _ref.read(isFavoriteProvider(track).future);
        await _repo.setFavorite(track, !fav);
        _ref.invalidate(favoritesProvider);
        showAppMessage(fav ? 'Quitada de Favoritos' : 'Agregada a Favoritos');
        // Actualiza el corazón de la notificación.
        unawaited(_ref.read(playerProvider.notifier).syncFavorite());
      });

  Future<Playlist> createPlaylist(String name) =>
      _guard('crear la lista', () async {
        final p = await _repo.createPlaylist(name);
        _ref.invalidate(playlistsProvider);
        return p;
      });

  Future<void> renamePlaylist(String id, String name) =>
      _guard('cambiar el nombre', () async {
        await _repo.renamePlaylist(id, name);
        _ref.invalidate(playlistsProvider);
      });

  Future<void> deletePlaylist(String id) =>
      _guard('eliminar la lista', () async {
        await _repo.deletePlaylist(id);
        _ref.invalidate(playlistsProvider);
      });

  Future<void> addToPlaylist(String id, Track track) =>
      _guard('agregar a la lista', () async {
        await _repo.addToPlaylist(id, track);
        _ref
          ..invalidate(playlistsProvider)
          ..invalidate(playlistTracksProvider(id));
      });

  Future<void> removeFromPlaylist(String id, Track track) =>
      _guard('quitar de la lista', () async {
        await _repo.removeFromPlaylist(id, track);
        _ref
          ..invalidate(playlistsProvider)
          ..invalidate(playlistTracksProvider(id));
      });

  /// "No me interesa": sale de lo escuchado y de las recomendaciones, con
  /// opción de deshacer.
  Future<void> notInterested(Track track) =>
      _guard('marcar "No me interesa"', () async {
        final undo = await _repo.markNotInterested(track);
        _refreshHistory();
        showAppMessage(
          'No te la volveremos a recomendar',
          actionLabel: 'Deshacer',
          onAction: () => _guard('deshacer', () async {
            await _repo.undoNotInterested(undo);
            _refreshHistory();
          }),
        );
      });

  void _refreshHistory() => _ref
    ..invalidate(recentlyPlayedProvider)
    ..invalidate(notInterestedProvider)
    ..invalidate(recommendationsProvider);
}

final libraryActionsProvider = Provider<LibraryActions>(LibraryActions.new);
