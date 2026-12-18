import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/messenger.dart';

import '../../../shared/app_sheet.dart';
import '../../social/data/social_providers.dart';
import '../../social/presentation/social_widgets.dart' show showShareSheet;
import '../data/artwork.dart';
import '../data/download_repository.dart';
import '../data/library_repository.dart';
import '../data/music_providers.dart';
import '../data/music_source.dart';
import '../player/player_controller.dart';
import 'album_screens.dart';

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
    final scheme = Theme.of(context).colorScheme;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primaryContainer, scheme.tertiaryContainer],
        ),
      ),
      child: Icon(
        Icons.music_note_rounded,
        size: size * 0.4,
        color: scheme.onPrimaryContainer.withValues(alpha: 0.6),
      ),
    );
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    final u = url;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: u == null
            ? placeholder
            : Image(
                image: artworkProvider(u, (size * dpr).round()),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                frameBuilder: (context, child, frame, sync) => sync
                    ? child
                    : AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        child: frame == null ? placeholder : child,
                      ),
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

/// Imagen de portada: archivo local (descargas) o de internet, pedida al
/// tamaño justo cuando la fuente lo permite.
ImageProvider artworkProvider(String url, int px) {
  if (url.startsWith('/')) return FileImage(File(url));
  return NetworkImage(sizedArtwork(url, px));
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
    final downloaded = ref.watch(downloadsProvider.select((d) => d.has(track)));
    final art = ref.watch(trackArtworkProvider(track));
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      onTap: onTap,
      onLongPress: () =>
          showTrackMenu(context, ref, track, playlistId: playlistId),
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (number != null)
            SizedBox(
              width: 28,
              child: Text(
                '$number',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (number != null) const SizedBox(width: 6),
          Artwork(art, size: 56, radius: 8),
        ],
      ),
      title: Text(
        track.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: playing
            ? TextStyle(color: scheme.primary, fontWeight: FontWeight.w700)
            : const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Row(
        children: [
          if (downloaded)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(
                Icons.download_done_rounded,
                size: 16,
                color: scheme.primary,
              ),
            ),
          Expanded(
            child: Text(
              [
                'Canción',
                track.artist,
                if (track.duration != null) formatDuration(track.duration!),
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      trailing: IconButton(
        tooltip: 'Opciones',
        icon: const Icon(Icons.more_horiz_rounded),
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
  return showAppSheet<void>(
    context: context,
    builder: (sheet) => Consumer(
      builder: (context, ref, _) {
        final fav = ref.watch(isFavoriteProvider(track)).value ?? false;
        final downloads = ref.watch(downloadsProvider);
        final canDownload = ref.watch(downloadsSupportedProvider);
        final progress = downloads.progressOf(track);
        void close() => Navigator.of(sheet).pop();
        var i = 0;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetHeader(
              leading: Artwork(
                ref.watch(trackArtworkProvider(track)),
                size: 56,
                radius: 12,
              ),
              title: track.title,
              subtitle: 'Canción · ${track.artist}',
            ),
            SheetAction(
              index: i++,
              icon: fav
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              highlighted: fav,
              label: fav ? 'Quitar de Favoritos' : 'Agregar a Favoritos',
              onTap: () {
                close();
                ref.read(libraryActionsProvider).toggleFavorite(track);
              },
            ),
            SheetAction(
              index: i++,
              icon: Icons.playlist_add_rounded,
              label: 'Agregar a una lista',
              onTap: () {
                close();
                showAddToPlaylist(context, ref, track);
              },
            ),
            SheetAction(
              index: i++,
              icon: Icons.queue_play_next_rounded,
              label: 'Reproducir a continuación',
              onTap: () {
                close();
                ref.read(playerProvider.notifier).playNext(track);
              },
            ),
            SheetAction(
              index: i++,
              icon: Icons.add_to_queue_rounded,
              label: 'Agregar a la cola',
              onTap: () {
                close();
                ref.read(playerProvider.notifier).addToQueue(track);
              },
            ),
            if (canDownload)
              SheetAction(
                index: i++,
                icon: downloads.has(track)
                    ? Icons.download_done_rounded
                    : Icons.download_rounded,
                highlighted: downloads.has(track),
                label: downloads.has(track)
                    ? 'Quitar descarga'
                    : progress != null
                    ? 'Descargando… ${(progress * 100).round()} %'
                    : 'Descargar',
                subtitle: downloads.has(track)
                    ? 'Se puede escuchar sin internet'
                    : null,
                onTap: progress != null
                    ? null
                    : () {
                        close();
                        final d = ref.read(downloadsProvider.notifier);
                        downloads.has(track)
                            ? d.remove(track)
                            : d.download(track);
                      },
              ),
            if (ref.watch(albumsSupportedProvider))
              SheetAction(
                index: i++,
                icon: Icons.album_outlined,
                label: 'Ir al álbum',
                onTap: () {
                  close();
                  goToAlbum(context, ref, track);
                },
              ),
            if (ref.watch(socialRepositoryProvider) != null)
              SheetAction(
                index: i++,
                icon: Icons.send_rounded,
                label: 'Enviar a…',
                subtitle: 'Mándala por mensaje',
                onTap: () {
                  close();
                  showShareSheet(context, track: track);
                },
              ),
            if (playlistId != null)
              SheetAction(
                index: i++,
                icon: Icons.remove_circle_outline_rounded,
                label: 'Quitar de esta lista',
                onTap: () {
                  close();
                  ref
                      .read(libraryActionsProvider)
                      .removeFromPlaylist(playlistId, track);
                },
              ),
            SheetAction(
              index: i++,
              icon: Icons.not_interested_rounded,
              label: 'No me interesa',
              subtitle: 'No la usaremos para recomendarte',
              onTap: () {
                close();
                ref.read(libraryActionsProvider).notInterested(track);
              },
            ),
          ],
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
  return showAppSheet<void>(
    context: context,
    builder: (sheet) => Consumer(
      builder: (context, ref, _) {
        final lists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
        Future<void> add(String id, String name) async {
          Navigator.of(sheet).pop();
          await ref.read(libraryActionsProvider).addToPlaylist(id, track);
          showAppMessage('Agregada a "$name"');
        }

        var i = 0;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetHeader(
              icon: Icons.playlist_add_rounded,
              title: 'Agregar a una lista',
              subtitle: track.title,
            ),
            SheetAction(
              index: i++,
              icon: Icons.add_rounded,
              highlighted: true,
              label: 'Nueva lista',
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
              StaggeredIn(
                index: i++,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  leading: PlaylistCover(covers: p.covers, size: 48),
                  title: Text(
                    p.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text('${p.trackCount} canciones'),
                  onTap: () => add(p.id, p.name),
                ),
              ),
          ],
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
