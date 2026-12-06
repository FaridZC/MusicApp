import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/library_repository.dart';
import '../data/music_providers.dart';
import '../data/music_source.dart';
import '../player/player_controller.dart';

String formatDuration(Duration d) {
  final m = d.inMinutes.remainder(60).toString();
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return d.inHours > 0 ? '${d.inHours}:${m.padLeft(2, '0')}:$s' : '$m:$s';
}

class Artwork extends StatelessWidget {
  const Artwork(this.url, {super.key, this.size = 52, this.radius = 10});
  final String? url;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: url == null
            ? ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainer,
                child: const Icon(Icons.music_note),
              )
            : Image.network(
                url!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Icon(Icons.music_note),
              ),
      ),
    );
  }
}

/// Portada de lista: mosaico de 4 portadas, o un ícono si no hay.
class PlaylistCover extends StatelessWidget {
  const PlaylistCover({
    super.key,
    required this.covers,
    this.size = 64,
    this.icon,
  });
  final List<String> covers;
  final double size;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (icon != null || covers.isEmpty) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: icon != null ? scheme.primary : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          icon ?? Icons.queue_music,
          color: icon != null ? scheme.onPrimary : scheme.onSurface,
          size: size * 0.45,
        ),
      );
    }
    if (covers.length < 4) return Artwork(covers.first, size: size, radius: 12);
    final half = size / 2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: size,
        child: Wrap(
          children: [
            for (final c in covers.take(4)) Artwork(c, size: half, radius: 0),
          ],
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 8, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Fila de canción con menú de opciones.
class TrackTile extends ConsumerWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.number,
    this.playlistId,
  });

  final Track track;
  final VoidCallback onTap;
  final int? number;

  /// Si se indica, el menú ofrece quitarla de esa lista.
  final String? playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(playerProvider.select((s) => s.current));
    final playing = current == track;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      onTap: onTap,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (number != null)
            SizedBox(
              width: 28,
              child: Text('$number', textAlign: TextAlign.center),
            ),
          Artwork(track.artworkUrl),
        ],
      ),
      title: Text(
        track.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: playing
            ? TextStyle(color: scheme.primary, fontWeight: FontWeight.w700)
            : null,
      ),
      subtitle: Text(
        [
          track.artist,
          if (track.duration != null) formatDuration(track.duration!),
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: IconButton(
        tooltip: 'Opciones',
        icon: const Icon(Icons.more_vert),
        onPressed: () =>
            showTrackMenu(context, ref, track, playlistId: playlistId),
      ),
    );
  }
}

Future<void> showTrackMenu(
  BuildContext context,
  WidgetRef ref,
  Track track, {
  String? playlistId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => Consumer(
      builder: (context, ref, _) {
        final fav = ref.watch(isFavoriteProvider(track)).value ?? false;
        void close() => Navigator.of(sheet).pop();
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Artwork(track.artworkUrl, size: 44),
                title: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(track.artist),
              ),
              const Divider(),
              ListTile(
                leading: Icon(fav ? Icons.favorite : Icons.favorite_border),
                title: Text(
                  fav ? 'Quitar de Favoritos' : 'Agregar a Favoritos',
                ),
                onTap: () {
                  close();
                  ref.read(libraryActionsProvider).toggleFavorite(track);
                },
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add),
                title: const Text('Agregar a una lista'),
                onTap: () {
                  close();
                  showAddToPlaylist(context, ref, track);
                },
              ),
              ListTile(
                leading: const Icon(Icons.queue_play_next),
                title: const Text('Reproducir a continuación'),
                onTap: () {
                  close();
                  ref.read(playerProvider.notifier).playNext(track);
                },
              ),
              ListTile(
                leading: const Icon(Icons.add_to_queue),
                title: const Text('Agregar a la cola'),
                onTap: () {
                  close();
                  ref.read(playerProvider.notifier).addToQueue(track);
                },
              ),
              if (playlistId != null)
                ListTile(
                  leading: const Icon(Icons.remove_circle_outline),
                  title: const Text('Quitar de esta lista'),
                  onTap: () {
                    close();
                    ref
                        .read(libraryActionsProvider)
                        .removeFromPlaylist(playlistId, track);
                  },
                ),
            ],
          ),
        );
      },
    ),
  );
}

Future<void> showAddToPlaylist(
  BuildContext context,
  WidgetRef ref,
  Track track,
) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => Consumer(
      builder: (context, ref, _) {
        final lists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
        Future<void> add(String id, String name) async {
          Navigator.of(sheet).pop();
          await ref.read(libraryActionsProvider).addToPlaylist(id, track);
          if (context.mounted) {
            ScaffoldMessenger.maybeOf(context)
                ?.showSnackBar(SnackBar(content: Text('Agregada a "$name"')));
          }
        }

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.7,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    'Agregar a una lista',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                ListTile(
                  leading: const PlaylistCover(
                    covers: [],
                    size: 48,
                    icon: Icons.add,
                  ),
                  title: const Text('Nueva lista'),
                  onTap: () async {
                    final name = await askPlaylistName(context);
                    if (name == null) return;
                    final p = await ref
                        .read(libraryActionsProvider)
                        .createPlaylist(name);
                    await add(p.id, p.name);
                  },
                ),
                for (final p in lists)
                  ListTile(
                    leading: PlaylistCover(covers: p.covers, size: 48),
                    title: Text(p.name),
                    subtitle: Text('${p.trackCount} canciones'),
                    onTap: () => add(p.id, p.name),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<String?> askPlaylistName(BuildContext context, {String initial = ''}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(initial.isEmpty ? 'Nueva lista' : 'Cambiar nombre'),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'Nombre de la lista'),
        onSubmitted: (v) =>
            Navigator.of(dialog).pop(v.trim().isEmpty ? null : v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            final v = controller.text.trim();
            Navigator.of(dialog).pop(v.isEmpty ? null : v);
          },
          child: const Text('Guardar'),
        ),
      ],
    ),
  );
}
