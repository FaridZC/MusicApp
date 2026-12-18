import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config.dart';
import '../../../core/messenger.dart';
import '../../../shared/app_shell.dart';
import '../../social/data/social_providers.dart';
import '../../social/presentation/social_widgets.dart' show friendlyError;
import '../data/artwork.dart';
import '../data/download_repository.dart';
import '../data/library_repository.dart';
import '../data/music_providers.dart';
import '../data/music_source.dart';
import '../player/player_controller.dart';
import 'album_screens.dart';
import 'music_widgets.dart';
import '../../../shared/glass.dart';

const _bottomSpace = EdgeInsets.only(bottom: 180);
const favoritesId = 'favoritos';
const downloadsId = 'descargas';

String _greeting() {
  final h = DateTime.now().hour;
  if (h < 12) return 'Buenos días';
  if (h < 19) return 'Buenas tardes';
  return 'Buenas noches';
}

class MusicHomeScreen extends ConsumerWidget {
  const MusicHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
    final recent = ref.watch(recentlyPlayedProvider).value ?? const <Track>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Inicio'),
        actions: const [TopActions(inMusic: true)],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(topTracksProvider)
            ..invalidate(recommendationsProvider)
            ..invalidate(recentlyPlayedProvider)
            ..invalidate(favoritesProvider)
            ..invalidate(playlistsProvider);
        },
        child: ListView(
          padding: _bottomSpace,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(_greeting()),
            ),
            const SizedBox(height: 16),
            _LibraryShortcuts(playlists: playlists),
            if (recent.isNotEmpty) ...[
              const SectionTitle('Escuchado recientemente'),
              _TrackCarousel(tracks: recent),
              // Se oculta si todavía no hay nada que recomendar.
              if (ref.watch(recommendationsProvider).value?.isEmpty !=
                  true) ...[
                const SectionTitle('Elegido para ti'),
                _TrackList(
                  provider: recommendationsProvider,
                  limit: 8,
                  numbered: true,
                ),
              ],
            ],
            SectionTitle(
              'Top canciones · ${AppConfig.defaultRegion}',
              trailing: TextButton(
                onPressed: () => context.go('/musica/rankings'),
                child: const Text('Ver todo'),
              ),
            ),
            _TrackList(provider: topTracksProvider, limit: 5),
          ],
        ),
      ),
    );
  }
}

/// Favoritos (tarjeta ancha con reproducir) y "Tus listas" (fila que se
/// desliza, con "+ Nueva lista" al final). Ocupa siempre el mismo alto,
/// tengas 1 lista o 50.
class _LibraryShortcuts extends ConsumerWidget {
  const _LibraryShortcuts({required this.playlists});
  final List<Playlist> playlists;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favs = ref.watch(favoritesProvider).value;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            key: const ValueKey('inicio-favoritos'),
            onTap: () => context.go('/musica/biblioteca/lista/$favoritesId'),
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color.lerp(scheme.primary, Colors.white, 0.25)!,
                        scheme.primary,
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: scheme.primary.withValues(alpha: 0.30),
                        blurRadius: 14,
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.favorite_rounded,
                    color: scheme.onPrimary,
                    size: 30,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Favoritos',
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (favs != null)
                        Text(
                          favs.length == 1
                              ? '1 canción'
                              : '${favs.length} canciones',
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (favs != null && favs.isNotEmpty)
                  GlassIconButton(
                    tonal: true,
                    tooltip: 'Reproducir Favoritos',
                    icon: const Icon(Icons.play_arrow_rounded),
                    onPressed: () =>
                        ref.read(playerProvider.notifier).playTracks(favs),
                  ),
              ],
            ),
          ),
        ),
        SectionTitle(
          'Tus listas',
          trailing: TextButton(
            onPressed: () => context.go('/musica/biblioteca'),
            child: const Text('Ver todas'),
          ),
        ),
        SizedBox(
          height: 186,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: playlists.length + 1,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              if (i == playlists.length) {
                return _ListTile(
                  key: const ValueKey('inicio-nueva-lista'),
                  cover: AppCard(
                    radius: 16,
                    child: SizedBox.square(
                      dimension: 128,
                      child: Icon(
                        Icons.add_rounded,
                        size: 44,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  title: 'Nueva lista',
                  onTap: () async {
                    final name = await askPlaylistName(context);
                    if (name != null) {
                      await ref
                          .read(libraryActionsProvider)
                          .createPlaylist(name);
                    }
                  },
                );
              }
              final p = playlists[i];
              return _ListTile(
                cover: PlaylistCover(covers: p.covers, size: 128),
                title: p.name,
                subtitle: p.trackCount == 1
                    ? '1 canción'
                    : '${p.trackCount} canciones',
                onTap: () => context.go('/musica/biblioteca/lista/${p.id}'),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Una lista en la fila "Tus listas": portada, nombre y canciones.
class _ListTile extends StatelessWidget {
  const _ListTile({
    super.key,
    required this.cover,
    required this.title,
    required this.onTap,
    this.subtitle,
  });
  final Widget cover;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: SizedBox(
        width: 128,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IgnorePointer(child: cover),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }
}

class _TrackCarousel extends ConsumerWidget {
  const _TrackCarousel({required this.tracks});
  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      height: 210,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: tracks.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final t = tracks[i];
          return InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => ref
                .read(playerProvider.notifier)
                .playTracks(tracks, startIndex: i),
            onLongPress: () => showTrackMenu(context, ref, t),
            child: SizedBox(
              width: 150,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Artwork(
                    ref.watch(trackArtworkProvider(t)),
                    size: 150,
                    radius: 14,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class RankingsScreen extends ConsumerWidget {
  const RankingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rankings'),
        actions: const [TopActions(inMusic: true)],
      ),
      body: ListView(
        padding: _bottomSpace,
        children: [
          SectionTitle('Top ${AppConfig.defaultRegion}'),
          _TrackList(provider: topTracksProvider, numbered: true),
        ],
      ),
    );
  }
}

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider);
    final favCount = ref.watch(favoritesProvider).value?.length;
    final downloads = ref.watch(downloadsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Biblioteca'),
        actions: [
          GlassIconButton(
            tonal: true,
            tooltip: 'Nueva lista',
            icon: const Icon(Icons.add),
            onPressed: () async {
              final name = await askPlaylistName(context);
              if (name != null) {
                await ref.read(libraryActionsProvider).createPlaylist(name);
              }
            },
          ),
          const SizedBox(width: 8),
          const TopActions(inMusic: true),
        ],
      ),
      body: ListView(
        padding: _bottomSpace,
        children: [
          const SectionTitle('Tus listas'),
          ListTile(
            leading: const PlaylistCover(covers: [], icon: Icons.favorite),
            title: const Text('Favoritos'),
            subtitle: Text(
              favCount == null ? 'Lista' : 'Lista · $favCount canciones',
            ),
            onTap: () => context.go('/musica/biblioteca/lista/$favoritesId'),
          ),
          if (ref.watch(downloadsSupportedProvider))
            ListTile(
              leading: const PlaylistCover(
                covers: [],
                icon: Icons.download_done_rounded,
              ),
              title: const Text('Descargas'),
              subtitle: Text(
                'Sin internet · ${downloads.items.length} canciones'
                '${downloads.items.isEmpty ? '' : ' · ${formatBytes(downloads.totalBytes)}'}',
              ),
              onTap: () => context.go('/musica/biblioteca/lista/$downloadsId'),
            ),
          ...switch (playlists) {
            AsyncData(:final value) => [
              for (final p in value)
                ListTile(
                  leading: PlaylistCover(covers: p.covers),
                  title: Text(p.name),
                  subtitle: Text('Lista · ${p.trackCount} canciones'),
                  onTap: () => context.go('/musica/biblioteca/lista/${p.id}'),
                ),
            ],
            AsyncError(:final error) => [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('No se pudieron cargar tus listas: $error'),
              ),
            ],
            _ => [const Center(child: CircularProgressIndicator())],
          },
        ],
      ),
    );
  }
}

class PlaylistScreen extends ConsumerWidget {
  const PlaylistScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFavorites = id == favoritesId;
    final isDownloads = id == downloadsId;
    final downloads = ref.watch(downloadsProvider);
    final canDownload = ref.watch(downloadsSupportedProvider);
    final tracksAsync = isDownloads
        ? AsyncValue.data(downloads.tracks)
        : isFavorites
        ? ref.watch(favoritesProvider)
        : ref.watch(playlistTracksProvider(id));
    final playlist = isFavorites || isDownloads
        ? null
        : ref
              .watch(playlistsProvider)
              .value
              ?.where((p) => p.id == id)
              .firstOrNull;
    final name = isDownloads
        ? 'Descargas'
        : isFavorites
        ? 'Favoritos'
        : playlist?.name ?? '';
    final tracks = tracksAsync.value ?? const <Track>[];
    final player = ref.read(playerProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        titleTextStyle: Theme.of(context).textTheme.titleLarge,
        actions: [
          if (!isFavorites && !isDownloads)
            PopupMenuButton<String>(
              tooltip: 'Opciones de la lista',
              onSelected: (v) async {
                final actions = ref.read(libraryActionsProvider);
                if (v == 'rename') {
                  final n = await askPlaylistName(context, initial: name);
                  if (n != null) await actions.renamePlaylist(id, n);
                } else if (v == 'delete') {
                  await actions.deletePlaylist(id);
                  if (context.mounted) context.go('/musica/biblioteca');
                } else if (v == 'share') {
                  try {
                    await ref.read(socialActionsProvider).sharePlaylist(id);
                    showAppMessage('Lista publicada en Social');
                  } catch (e) {
                    showAppMessage('No se pudo publicar: ${friendlyError(e)}');
                  }
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'rename',
                  child: Text('Cambiar nombre'),
                ),
                if (ref.read(socialRepositoryProvider) != null)
                  const PopupMenuItem(
                    value: 'share',
                    child: Text('Compartir en Social'),
                  ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Text('Eliminar lista'),
                ),
              ],
            ),
        ],
      ),
      body: ListView(
        padding: _bottomSpace,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                PlaylistCover(
                  covers:
                      playlist?.covers ??
                      [
                        for (final t in tracks.take(4))
                          if (t.artworkUrl case final String u) u,
                      ],
                  size: 120,
                  icon: isDownloads
                      ? Icons.download_done_rounded
                      : isFavorites
                      ? Icons.favorite
                      : null,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        isDownloads
                            ? '${tracks.length} canciones · ${formatBytes(downloads.totalBytes)}'
                            : '${tracks.length} canciones',
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          FilledButton.icon(
                            onPressed: tracks.isEmpty
                                ? null
                                : () {
                                    if (ref.read(playerProvider).shuffle) {
                                      player.toggleShuffle();
                                    }
                                    player.playTracks(tracks);
                                  },
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('Reproducir'),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            tooltip: 'Aleatorio',
                            onPressed: tracks.isEmpty
                                ? null
                                : () {
                                    if (!ref.read(playerProvider).shuffle) {
                                      player.toggleShuffle();
                                    }
                                    player.playTracks(
                                      tracks,
                                      startIndex:
                                          DateTime.now().millisecond %
                                          tracks.length,
                                    );
                                  },
                            icon: const Icon(Icons.shuffle_rounded),
                          ),
                          if (canDownload && !isDownloads) ...[
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              tooltip: 'Descargar toda la lista',
                              onPressed:
                                  tracks.isEmpty || tracks.every(downloads.has)
                                  ? null
                                  : () => ref
                                        .read(downloadsProvider.notifier)
                                        .downloadAll(tracks, name: name),
                              icon: Icon(
                                tracks.isNotEmpty && tracks.every(downloads.has)
                                    ? Icons.download_done_rounded
                                    : Icons.download_rounded,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (isDownloads)
            switch (ref.watch(missingDownloadsProvider).value) {
              final missing? when missing.isNotEmpty => Card(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: ListTile(
                  leading: const Icon(Icons.devices_rounded),
                  title: Text(
                    '${missing.length} canciones descargadas en otro celular',
                  ),
                  subtitle: const Text('Bájalas también aquí'),
                  trailing: IconButton.filledTonal(
                    tooltip: 'Descargar',
                    icon: const Icon(Icons.download_rounded),
                    onPressed: () => ref
                        .read(downloadsProvider.notifier)
                        .downloadAll(missing),
                  ),
                ),
              ),
              _ => const SizedBox.shrink(),
            },
          if (tracksAsync.isLoading && tracks.isEmpty)
            const Center(child: CircularProgressIndicator())
          else if (tracks.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                isDownloads
                    ? 'Aún no hay descargas. Usa "Descargar" en el reproductor o en el menú de una canción.'
                    : 'Aún no hay canciones. Usa el menú ⋯ de cualquier canción para agregarla.',
                textAlign: TextAlign.center,
              ),
            ),
          for (var i = 0; i < tracks.length; i++)
            TrackTile(
              track: tracks[i],
              playlistId: isFavorites ? null : id,
              onTap: () => player.playTracks(tracks, startIndex: i),
            ),
        ],
      ),
    );
  }
}

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

/// Búsqueda en vivo: mientras escribes salen sugerencias (como en YouTube)
/// y, al dejar de escribir un momento, los resultados se actualizan solos.
class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final _controller = TextEditingController(
    text: ref.read(searchQueryProvider),
  );
  final _focus = FocusNode();
  Timer? _debounce;
  String _typed = '';

  static const _liveDelay = Duration(milliseconds: 450);

  @override
  void initState() {
    super.initState();
    _typed = _controller.text;
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    setState(() => _typed = v);
    _debounce?.cancel();
    _debounce = Timer(_liveDelay, () {
      if (mounted) ref.read(searchQueryProvider.notifier).set(v.trim());
    });
  }

  /// Busca ya (Enter, sugerencia o búsqueda reciente) y la guarda.
  void _searchNow(String v) {
    _debounce?.cancel();
    _controller
      ..text = v
      ..selection = TextSelection.collapsed(offset: v.length);
    setState(() => _typed = v);
    ref.read(searchQueryProvider.notifier).set(v.trim());
    ref.read(recentSearchesProvider.notifier).add(v);
    _focus.unfocus();
  }

  /// Pega la sugerencia en el buscador para seguir escribiendo.
  void _fill(String v) {
    final text = '$v ';
    _controller
      ..text = text
      ..selection = TextSelection.collapsed(offset: text.length);
    _onChanged(text);
  }

  void _clear() {
    _debounce?.cancel();
    _controller.clear();
    setState(() => _typed = '');
    ref.read(searchQueryProvider.notifier).set('');
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(searchQueryProvider);
    final typed = _typed.trim();
    final suggestions = typed.isEmpty || !_focus.hasFocus
        ? const <String>[]
        : (ref.watch(searchSuggestionsProvider(typed)).value ??
                  const <String>[])
              .take(6)
              .toList();
    final recent = typed.isEmpty ? ref.watch(recentSearchesProvider) : const [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Buscar'),
        actions: const [TopActions(inMusic: true)],
      ),
      body: ListView(
        padding: _bottomSpace,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _controller,
              focusNode: _focus,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Canciones o artistas',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _typed.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Borrar',
                        icon: const Icon(Icons.close),
                        onPressed: _clear,
                      ),
              ),
              onChanged: _onChanged,
              onSubmitted: _searchNow,
            ),
          ),
          for (final s in suggestions)
            ListTile(
              dense: true,
              leading: const Icon(Icons.search),
              title: Text(s, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: 'Completar',
                icon: const Icon(Icons.north_west, size: 20),
                onPressed: () => _fill(s),
              ),
              onTap: () => _searchNow(s),
            ),
          if (recent.isNotEmpty) ...[
            const SectionTitle('Búsquedas recientes'),
            for (final r in recent)
              ListTile(
                dense: true,
                leading: const Icon(Icons.history),
                title: Text(r, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                  tooltip: 'Quitar',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () =>
                      ref.read(recentSearchesProvider.notifier).remove(r),
                ),
                onTap: () => _searchNow(r),
              ),
          ],
          if (query.isNotEmpty && typed.isNotEmpty) ...[
            if (suggestions.isNotEmpty) const Divider(height: 24),
            const SectionTitle('Canciones'),
            _TrackList(provider: searchResultsProvider, single: true),
            const _ArtistRow(),
            const AlbumRow(),
            const _ArtistRow(related: true),
          ],
        ],
      ),
    );
  }
}

/// Fila de artistas que coinciden con la búsqueda o, con [related], de
/// artistas de estilo parecido.
class _ArtistRow extends ConsumerWidget {
  const _ArtistRow({this.related = false});
  final bool related;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists =
        ref
            .watch(related ? relatedArtistsProvider : artistResultsProvider)
            .value ??
        const [];
    if (artists.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(related ? 'Artistas relacionados' : 'Artistas'),
        SizedBox(
          height: 132,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: artists.length,
            separatorBuilder: (_, _) => const SizedBox(width: 16),
            itemBuilder: (context, i) {
              final a = artists[i];
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => context.push(
                  Uri(
                    path: '/musica/buscar/artista/${a.id}',
                    queryParameters: {
                      'nombre': a.name,
                      if (a.imageUrl != null) 'foto': a.imageUrl!,
                    },
                  ).toString(),
                ),
                child: SizedBox(
                  width: 88,
                  child: Column(
                    children: [
                      Artwork(a.imageUrl, size: 88, radius: 44),
                      const SizedBox(height: 8),
                      Text(
                        a.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Canciones más populares de un artista.
class ArtistScreen extends ConsumerWidget {
  const ArtistScreen({
    super.key,
    required this.id,
    required this.name,
    this.imageUrl,
  });
  final String id;
  final String name;
  final String? imageUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks =
        ref.watch(artistTracksProvider((id, name))).value ?? const <Track>[];
    final player = ref.read(playerProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: ListView(
        padding: _bottomSpace,
        children: [
          const SizedBox(height: 8),
          Center(child: Artwork(imageUrl, size: 140, radius: 70)),
          const SizedBox(height: 16),
          Center(
            child: FilledButton.icon(
              onPressed: tracks.isEmpty
                  ? null
                  : () => player.playTracks(tracks),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Reproducir'),
            ),
          ),
          AlbumRow(artistId: id),
          const SectionTitle('Canciones'),
          _TrackList(provider: artistTracksProvider((id, name))),
        ],
      ),
    );
  }
}

/// Lista de canciones de un proveedor. Con [single], tocar una canción la
/// reproduce sola y llena la cola con parecidas; si no, reproduce la lista.
class _TrackList extends ConsumerWidget {
  const _TrackList({
    required this.provider,
    this.limit,
    this.numbered = false,
    this.single = false,
  });

  final FutureProvider<List<Track>> provider;
  final int? limit;
  final bool numbered;
  final bool single;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Solo la API oficial (web) necesita clave; el modo personal no.
    if (kIsWeb && !AppConfig.hasYoutube) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          'Falta la clave de YouTube (YOUTUBE_API_KEY). Mira el README.',
        ),
      );
    }
    return ref
        .watch(provider)
        .when(
          loading: () => const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.all(16),
            child: Text('No se pudo cargar: $e'),
          ),
          data: (tracks) {
            final shown = limit == null ? tracks : tracks.take(limit!).toList();
            final player = ref.read(playerProvider.notifier);
            return Column(
              children: [
                for (var i = 0; i < shown.length; i++)
                  TrackTile(
                    track: shown[i],
                    number: numbered ? i + 1 : null,
                    onTap: () => single
                        ? player.playTrack(shown[i])
                        : player.playTracks(tracks, startIndex: i),
                  ),
              ],
            );
          },
        );
  }
}

/// "Tus listas" en la barra lateral de la tablet: Favoritos, tus listas y
/// "Nueva lista".
class SidebarPlaylists extends ConsumerWidget {
  const SidebarPlaylists({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
    final scheme = Theme.of(context).colorScheme;
    Widget row(Widget cover, String name, VoidCallback onTap) => InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            cover,
            const SizedBox(width: 12),
            Expanded(
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.only(top: 4),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Text(
            'TUS LISTAS',
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 1,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        row(
          const PlaylistCover(covers: [], size: 32, icon: Icons.favorite),
          'Favoritos',
          () => context.go('/musica/biblioteca/lista/$favoritesId'),
        ),
        for (final p in playlists)
          row(
            PlaylistCover(covers: p.covers, size: 32),
            p.name,
            () => context.go('/musica/biblioteca/lista/${p.id}'),
          ),
        row(
          SizedBox.square(
            dimension: 32,
            child: Icon(Icons.add_rounded, color: scheme.primary),
          ),
          'Nueva lista',
          () async {
            final name = await askPlaylistName(context);
            if (name != null) {
              await ref.read(libraryActionsProvider).createPlaylist(name);
            }
          },
        ),
      ],
    );
  }
}
