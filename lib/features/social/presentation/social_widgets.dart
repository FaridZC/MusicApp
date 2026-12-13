import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../music/data/music_providers.dart';
import '../../music/data/music_source.dart';
import '../../music/player/player_controller.dart';
import '../../music/presentation/music_widgets.dart';
import '../data/social_models.dart';
import '../data/social_providers.dart';

class UserAvatar extends StatelessWidget {
  const UserAvatar(this.profile, {super.key, this.radius = 20});
  final Profile profile;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final url = profile.avatarUrl;
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primary,
      foregroundImage: url == null ? null : NetworkImage(url),
      child: Text(
        profile.name.characters.first.toUpperCase(),
        style: TextStyle(color: scheme.onPrimary, fontSize: radius * 0.8),
      ),
    );
  }
}

/// Etiqueta de canción (como el sticker de música de Instagram).
/// Al tocarla abre opciones para escucharla.
class SongChip extends ConsumerWidget {
  const SongChip(
    this.track, {
    super.key,
    this.onDark = false,
    this.onOpen,
    this.onClose,
  });
  final Track track;
  final bool onDark;

  /// Se llama antes de abrir las opciones (p. ej. para pausar una historia).
  final VoidCallback? onOpen;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: onDark
          ? Colors.white.withValues(alpha: 0.92)
          : scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          onOpen?.call();
          await showSongSheet(context, ref, track);
          onClose?.call();
        },
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Artwork(track.artworkUrl, size: 40, radius: 8),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: onDark ? Colors.black : null,
                      ),
                    ),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: onDark ? Colors.black87 : null),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.play_circle_fill,
                color: onDark ? Colors.black : scheme.primary,
                size: 28,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opciones de una canción vista en Social: reproducirla, guardarla, etc.
Future<void> showSongSheet(BuildContext context, WidgetRef ref, Track track) {
  return showModalBottomSheet<void>(
    context: context,
    // Por encima de la barra inferior y del mini reproductor.
    useRootNavigator: true,
    showDragHandle: true,
    builder: (sheet) => Consumer(
      builder: (context, ref, _) {
        final fav = ref.watch(isFavoriteProvider(track)).value ?? false;
        void close() => Navigator.of(sheet).pop();
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Artwork(track.artworkUrl, size: 64),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 2,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(track.artist),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Reproducir'),
                  onPressed: () {
                    close();
                    ref.read(playerProvider.notifier).playTrack(track);
                  },
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.queue_play_next),
                  label: const Text('Reproducir a continuación'),
                  onPressed: () {
                    close();
                    ref.read(playerProvider.notifier).playNext(track);
                  },
                ),
                ListTile(
                  leading: Icon(fav ? Icons.favorite : Icons.favorite_border),
                  title: Text(fav ? 'En tus Favoritos' : 'Agregar a Favoritos'),
                  onTap: () =>
                      ref.read(libraryActionsProvider).toggleFavorite(track),
                ),
                ListTile(
                  leading: const Icon(Icons.playlist_add),
                  title: const Text('Agregar a una lista'),
                  onTap: () {
                    close();
                    showAddToPlaylist(context, ref, track);
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Hoja para buscar y elegir una canción (para historias, posts y mensajes).
Future<Track?> pickTrack(BuildContext context) {
  return showModalBottomSheet<Track>(
    context: context,
    // Por encima de la barra inferior y del mini reproductor.
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => const _TrackPicker(),
  );
}

class _TrackPicker extends ConsumerStatefulWidget {
  const _TrackPicker();
  @override
  ConsumerState<_TrackPicker> createState() => _TrackPickerState();
}

class _TrackPickerState extends ConsumerState<_TrackPicker> {
  Future<List<Track>>? _results;

  @override
  Widget build(BuildContext context) {
    final recent = ref.watch(recentlyPlayedProvider).value ?? const <Track>[];
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'Busca una canción',
                  prefixIcon: Icon(Icons.search),
                ),
                onSubmitted: (q) {
                  final results = ref.read(musicSourceProvider).search(q);
                  setState(() {
                    _results = results;
                  });
                },
              ),
            ),
            Expanded(
              child: _results == null
                  ? _list(
                      recent,
                      title: recent.isEmpty ? null : 'Escuchado recientemente',
                    )
                  : FutureBuilder(
                      future: _results,
                      builder: (context, snap) {
                        if (snap.hasError) {
                          return Center(
                            child: Text('No se pudo buscar: ${snap.error}'),
                          );
                        }
                        if (!snap.hasData) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        return _list(snap.data!);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(List<Track> tracks, {String? title}) => ListView(
    children: [
      if (title != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      for (final t in tracks)
        ListTile(
          leading: Artwork(t.artworkUrl, size: 44),
          title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(t.artist, maxLines: 1),
          onTap: () => Navigator.of(context).pop(t),
        ),
    ],
  );
}

/// Imagen elegida de la galería.
typedef PickedImage = ({Uint8List bytes, String ext});

Future<PickedImage?> pickImage() async {
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 1440,
    imageQuality: 85,
  );
  if (file == null) return null;
  final name = file.name;
  final dot = name.lastIndexOf('.');
  return (
    bytes: await file.readAsBytes(),
    ext: dot == -1 ? 'jpg' : name.substring(dot + 1),
  );
}

String timeAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'Ahora';
  if (d.inMinutes < 60) return 'Hace ${d.inMinutes} min';
  if (d.inHours < 24) return 'Hace ${d.inHours} h';
  if (d.inDays < 7) return 'Hace ${d.inDays} d';
  return '${t.day}/${t.month}/${t.year}';
}

/// Muestra un aviso si la sección Social no está disponible.
class SocialGuard extends ConsumerWidget {
  const SocialGuard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(socialRepositoryProvider) != null) return child;
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Text(
          'La sección Social necesita una cuenta. Configura Supabase '
          '(mira el README) e inicia sesión.',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

class PostCard extends ConsumerWidget {
  const PostCard({super.key, required this.post});
  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final myId = ref.watch(socialRepositoryProvider)?.myId;
    final actions = ref.read(socialActionsProvider);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: UserAvatar(post.author),
          title: Text(
            post.author.name,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(timeAgo(post.createdAt)),
          onTap: () => context.push('/social/u/${post.author.id}'),
          trailing: post.author.id == myId
              ? PopupMenuButton<String>(
                  tooltip: 'Opciones',
                  onSelected: (_) => actions.deletePost(post.id),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('Eliminar publicación'),
                    ),
                  ],
                )
              : null,
        ),
        if (post.mediaUrl != null)
          AspectRatio(
            aspectRatio: 1,
            child: Image.network(post.mediaUrl!, fit: BoxFit.cover),
          )
        else if (post.track != null)
          AspectRatio(
            aspectRatio: 1,
            child: Image.network(
              post.track!.artworkUrl ?? '',
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  ColoredBox(color: scheme.surfaceContainer),
            ),
          ),
        if (post.track != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: SongChip(post.track!),
          ),
        Row(
          children: [
            IconButton(
              tooltip: post.likedByMe ? 'Ya no me gusta' : 'Me gusta',
              icon: Icon(
                post.likedByMe ? Icons.favorite : Icons.favorite_border,
                color: post.likedByMe ? scheme.primary : null,
              ),
              onPressed: () => actions.setLiked(post.id, !post.likedByMe),
            ),
            Text('${post.likeCount}'),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Comentarios',
              icon: const Icon(Icons.chat_bubble_outline),
              onPressed: () => showComments(context, post.id),
            ),
            Text('${post.commentCount}'),
          ],
        ),
        if (post.caption != null && post.caption!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${post.author.username} ',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: post.caption),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

Future<void> showComments(BuildContext context, String postId) {
  final controller = TextEditingController();
  return showModalBottomSheet<void>(
    context: context,
    // Por encima de la barra inferior y del mini reproductor.
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => Consumer(
      builder: (context, ref, _) {
        final comments = ref.watch(commentsProvider(postId));
        Future<void> send() async {
          final text = controller.text.trim();
          if (text.isEmpty) return;
          controller.clear();
          await ref.read(socialActionsProvider).addComment(postId, text);
        }

        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.6,
              child: Column(
                children: [
                  const Text(
                    'Comentarios',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  Expanded(
                    child: switch (comments) {
                      AsyncData(:final value) when value.isEmpty =>
                        const Center(child: Text('Sé el primero en comentar.')),
                      AsyncData(:final value) => ListView(
                        children: [
                          for (final c in value)
                            ListTile(
                              leading: UserAvatar(c.author, radius: 16),
                              title: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '${c.author.username} ',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    TextSpan(text: c.body),
                                  ],
                                ),
                              ),
                              subtitle: Text(timeAgo(c.createdAt)),
                            ),
                        ],
                      ),
                      AsyncError(:final error) => Center(child: Text('$error')),
                      _ => const Center(child: CircularProgressIndicator()),
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      controller: controller,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => send(),
                      decoration: InputDecoration(
                        hintText: 'Escribe un comentario',
                        suffixIcon: IconButton(
                          tooltip: 'Enviar',
                          icon: const Icon(Icons.send),
                          onPressed: send,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Publicación generada por la app con una canción sugerida.
class SuggestionCard extends ConsumerWidget {
  const SuggestionCard({super.key, required this.suggestion});
  final Suggestion suggestion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final t = suggestion.track;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showSongSheet(context, ref, t),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: scheme.primary,
                  child: Icon(Icons.auto_awesome, color: scheme.onPrimary),
                ),
                title: const Text(
                  'Sugerido para ti',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(suggestion.reason),
              ),
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Image.network(
                  t.artworkUrl ?? '',
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.music_note, size: 64),
                ),
              ),
              ListTile(
                title: Text(
                  t.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(t.artist),
                trailing: IconButton.filled(
                  tooltip: 'Reproducir',
                  icon: const Icon(Icons.play_arrow_rounded),
                  onPressed: () =>
                      ref.read(playerProvider.notifier).playTrack(t),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
