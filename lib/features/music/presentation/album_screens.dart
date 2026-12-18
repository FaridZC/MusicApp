import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/messenger.dart';
import '../data/download_repository.dart';
import '../data/music_providers.dart';
import '../data/music_source.dart';
import '../player/player_controller.dart';
import 'music_widgets.dart';

/// Ruta de la pantalla de un álbum (los datos van en la dirección para que
/// el encabezado se vea al instante, antes de cargar las canciones).
String albumLocation(Album a) => Uri(
  path: '/musica/buscar/album/${a.id}',
  queryParameters: {
    'titulo': a.title,
    'artista': a.artist,
    if (a.artworkUrl != null) 'foto': a.artworkUrl!,
  },
).toString();

/// Abre la pantalla de un álbum.
void openAlbum(BuildContext context, Album album) =>
    GoRouter.of(context).push(albumLocation(album));

/// "Ir al álbum": busca el álbum de [track] y lo abre (cerrando el
/// reproductor completo si estaba abierto).
Future<void> goToAlbum(BuildContext context, WidgetRef ref, Track track) async {
  final router = GoRouter.of(context);
  final player = ref.read(playerProvider.notifier);
  showAppMessage('Buscando el álbum…');
  Album? album;
  try {
    album = await ref.read(albumOfProvider(track).future);
  } catch (_) {
    album = null;
  }
  appMessenger.currentState?.hideCurrentSnackBar();
  if (album == null) {
    showAppMessage('No encontramos el álbum de esta canción');
    return;
  }
  player.collapse();
  // `go` y no `push`: el álbum vive en la pestaña Buscar. Empujarlo desde
  // otra pestaña (Inicio, el reproductor) dejaba Buscar en blanco y trabada
  // en iPhone. Así queda Buscar → Álbum y Atrás vuelve a Buscar.
  router.go(albumLocation(album));
}

/// Fila desplazable de álbumes: los que coinciden con la búsqueda o, con
/// [artistId], los del artista.
class AlbumRow extends ConsumerWidget {
  const AlbumRow({super.key, this.artistId, this.title = 'Álbumes'});
  final String? artistId;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albums =
        ref
            .watch(
              artistId == null
                  ? albumResultsProvider
                  : artistAlbumsProvider(artistId!),
            )
            .value ??
        const <Album>[];
    if (albums.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(title),
        SizedBox(
          height: 196,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: albums.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, i) {
              final a = albums[i];
              return InkWell(
                key: ValueKey('album-${a.id}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => openAlbum(context, a),
                child: SizedBox(
                  width: 136,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Artwork(a.artworkUrl, size: 136, radius: 12),
                      const SizedBox(height: 8),
                      Text(
                        a.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        a.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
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

/// Un álbum: portada grande, nombre, artista, reproducir / aleatorio /
/// descargar y sus canciones.
class AlbumScreen extends ConsumerWidget {
  const AlbumScreen({super.key, required this.album});
  final Album album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracksAsync = ref.watch(albumTracksProvider(album));
    final tracks = tracksAsync.value ?? const <Track>[];
    final player = ref.read(playerProvider.notifier);
    final canDownload = ref.watch(downloadsSupportedProvider);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final total = tracks.fold(
      Duration.zero,
      (sum, t) => sum + (t.duration ?? Duration.zero),
    );

    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 180),
        children: [
          Center(child: Artwork(album.artworkUrl, size: 220, radius: 16)),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                Text(
                  album.title,
                  textAlign: TextAlign.center,
                  style: text.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  album.artist,
                  textAlign: TextAlign.center,
                  style: text.titleMedium?.copyWith(color: scheme.primary),
                ),
                if (tracks.isNotEmpty)
                  Text(
                    '${tracks.length} canciones · ${formatDuration(total)}',
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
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
                        player.playTracks(tracks);
                      },
                icon: const Icon(Icons.shuffle_rounded),
              ),
              if (canDownload) ...[
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Descargar álbum',
                  onPressed: tracks.isEmpty
                      ? null
                      : () => ref
                            .read(downloadsProvider.notifier)
                            .downloadAll(tracks, name: album.title),
                  icon: const Icon(Icons.download_rounded),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          ...tracksAsync.when(
            loading: () => const [
              Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
            error: (_, _) => const [
              Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No se pudo cargar el álbum. ¿Tienes internet?',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
            data: (list) => [
              for (var i = 0; i < list.length; i++)
                TrackTile(
                  track: list[i],
                  number: i + 1,
                  onTap: () => player.playTracks(list, startIndex: i),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
