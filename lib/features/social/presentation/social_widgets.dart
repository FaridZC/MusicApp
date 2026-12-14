
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../music/data/music_providers.dart';
import '../../music/data/music_source.dart';
import '../../music/player/player_controller.dart';
import '../../../core/messenger.dart';
import '../../music/presentation/music_widgets.dart';
import '../data/social_models.dart';
import '../data/social_providers.dart';
import 'story_layers.dart';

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
      foregroundImage: url == null ? null : CachedNetworkImageProvider(url),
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

/// Elige una foto y la comprime (máx. 1280 px, calidad 75): una foto de
/// 4 MB queda en unos 200 KB, para cuidar el espacio de Supabase.
Future<PickedImage?> pickImage({
  ImageSource source = ImageSource.gallery,
}) async {
  final file = await ImagePicker().pickImage(
    source: source,
    maxWidth: 1280,
    maxHeight: 1280,
    imageQuality: 75,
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

class PostCard extends ConsumerStatefulWidget {
  const PostCard({super.key, required this.post});
  final Post post;

  @override
  ConsumerState<PostCard> createState() => _PostCardState();
}

class _PostCardState extends ConsumerState<PostCard>
    with SingleTickerProviderStateMixin {
  /// Corazón grande que aparece con doble toque.
  late final AnimationController _heart = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );

  /// Me gusta local mientras responde el servidor.
  bool? _liked;

  @override
  void dispose() {
    _heart.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(PostCard old) {
    super.didUpdateWidget(old);
    if (old.post.likedByMe != widget.post.likedByMe) _liked = null;
  }

  Post get post => widget.post;
  bool get _isLiked => _liked ?? post.likedByMe;
  int get _likes =>
      post.likeCount +
      (_liked == null || _liked == post.likedByMe ? 0 : (_liked! ? 1 : -1));

  Future<void> _setLiked(bool value) async {
    HapticFeedback.lightImpact();
    setState(() => _liked = value);
    try {
      await ref.read(socialActionsProvider).setLiked(post.id, value);
    } catch (e) {
      if (mounted) setState(() => _liked = null);
      showAppMessage('No se pudo dar me gusta: ${friendlyError(e)}');
    }
  }

  void _doubleTap() {
    _heart.forward(from: 0);
    if (!_isLiked) _setLiked(true);
  }

  @override
  Widget build(BuildContext context) {
    final myId = ref.watch(socialRepositoryProvider)?.myId;
    final actions = ref.read(socialActionsProvider);
    final scheme = Theme.of(context).colorScheme;
    final image = post.mediaUrl ?? post.track?.artworkUrl;
    final hasVisual = image != null || post.overlays.isNotEmpty;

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
          trailing: PopupMenuButton<String>(
            tooltip: 'Opciones',
            onSelected: (v) async {
              switch (v) {
                case 'send':
                  await showShareSheet(context, post: post);
                case 'likes':
                  await showPeopleSheet(
                    context,
                    title: 'Me gusta',
                    provider: likersProvider(post.id),
                  );
                case 'delete':
                  await actions.deletePost(post.id);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'send', child: Text('Enviar a…')),
              const PopupMenuItem(
                value: 'likes',
                child: Text('Ver a quién le gusta'),
              ),
              if (post.author.id == myId)
                const PopupMenuItem(
                  value: 'delete',
                  child: Text('Eliminar publicación'),
                ),
            ],
          ),
        ),
        if (hasVisual)
          GestureDetector(
            onDoubleTap: _doubleTap,
            child: AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (image != null)
                    CachedNetworkImage(
                      imageUrl: image,
                      fit: BoxFit.cover,
                      placeholder: (_, _) =>
                          ColoredBox(color: scheme.surfaceContainer),
                      errorWidget: (_, _, _) =>
                          ColoredBox(color: scheme.surfaceContainer),
                    )
                  else
                    ColoredBox(color: scheme.surfaceContainerHigh),
                  if (post.overlays.isNotEmpty)
                    LayersView(
                      layers: post.overlays,
                      track: post.track,
                      onSongTap: post.track == null
                          ? null
                          : () => showSongSheet(context, ref, post.track!),
                    ),
                  Center(
                    child: AnimatedBuilder(
                      animation: _heart,
                      builder: (_, _) {
                        final t = _heart.value;
                        if (t == 0 || t == 1) return const SizedBox.shrink();
                        final scale = Curves.elasticOut.transform(
                          (t * 2).clamp(0.0, 1.0),
                        );
                        return Opacity(
                          opacity: t < 0.7 ? 1 : (1 - t) / 0.3,
                          child: Transform.scale(
                            scale: scale,
                            child: const Icon(
                              Icons.favorite,
                              color: Colors.white,
                              size: 110,
                              shadows: [
                                Shadow(blurRadius: 20, color: Colors.black38),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (post.playlist != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: SharedPlaylistCard(playlist: post.playlist!),
          ),
        if (post.track != null &&
            !post.overlays.any((o) => o.isSong))
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: SongChip(post.track!),
          ),
        Row(
          children: [
            IconButton(
              tooltip: _isLiked ? 'Ya no me gusta' : 'Me gusta',
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                transitionBuilder: (c, a) =>
                    ScaleTransition(scale: a, child: c),
                child: Icon(
                  _isLiked ? Icons.favorite : Icons.favorite_border,
                  key: ValueKey(_isLiked),
                  color: _isLiked ? scheme.primary : null,
                ),
              ),
              onPressed: () => _setLiked(!_isLiked),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => showPeopleSheet(
                context,
                title: 'Me gusta',
                provider: likersProvider(post.id),
              ),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Text('$_likes'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Comentarios',
              icon: const Icon(Icons.chat_bubble_outline),
              onPressed: () => showComments(context, post),
            ),
            Text('${post.commentCount}'),
            const Spacer(),
            IconButton(
              tooltip: 'Enviar a…',
              icon: const Icon(Icons.send_outlined),
              onPressed: () => showShareSheet(context, post: post),
            ),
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

/// Tarjeta de una lista de reproducción compartida.
class SharedPlaylistCard extends ConsumerWidget {
  const SharedPlaylistCard({super.key, required this.playlist});
  final SharedPlaylist playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final tracks = ref.watch(sharedPlaylistTracksProvider(playlist.id)).value;
    return Material(
      color: scheme.secondaryContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(
          Uri(
            path: '/social/lista/${playlist.id}',
            queryParameters: {'nombre': playlist.name},
          ).toString(),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              PlaylistCover(
                covers: [
                  for (final t in (tracks ?? const <Track>[]).take(4))
                    ?t.artworkUrl,
                ],
                size: 56,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      tracks == null
                          ? 'Lista de reproducción'
                          : 'Lista · ${tracks.length} canciones',
                    ),
                  ],
                ),
              ),
              IconButton.filled(
                tooltip: 'Reproducir lista',
                icon: const Icon(Icons.play_arrow_rounded),
                onPressed: tracks == null || tracks.isEmpty
                    ? null
                    : () => ref.read(playerProvider.notifier).playTracks(tracks),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showComments(BuildContext context, Post post) {
  final controller = TextEditingController();
  final focus = FocusNode();
  return showModalBottomSheet<void>(
    context: context,
    // Por encima de la barra inferior y del mini reproductor.
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => Consumer(
      builder: (context, ref, _) {
        final comments = ref.watch(commentsProvider(post.id));
        final myId = ref.watch(socialRepositoryProvider)?.myId;
        final actions = ref.read(socialActionsProvider);
        Future<void> send() async {
          final text = controller.text.trim();
          if (text.isEmpty) return;
          controller.clear();
          try {
            await actions.addComment(post.id, text);
          } catch (e) {
            showAppMessage('No se pudo comentar: ${friendlyError(e)}');
          }
        }

        void reply(Comment c) {
          controller
            ..text = '@${c.author.username} '
            ..selection = TextSelection.collapsed(
              offset: c.author.username.length + 2,
            );
          focus.requestFocus();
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
                        const EmptyState(
                          icon: Icons.chat_bubble_outline,
                          text: 'Sé el primero en comentar.',
                        ),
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
                              subtitle: Row(
                                children: [
                                  Text(timeAgo(c.createdAt)),
                                  const SizedBox(width: 12),
                                  GestureDetector(
                                    onTap: () => reply(c),
                                    child: const Text(
                                      'Responder',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              trailing:
                                  c.author.id == myId ||
                                      post.author.id == myId
                                  ? IconButton(
                                      tooltip: 'Eliminar comentario',
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 20,
                                      ),
                                      onPressed: () =>
                                          actions.deleteComment(post.id, c.id),
                                    )
                                  : null,
                            ),
                        ],
                      ),
                      AsyncError(:final error) => ErrorView(
                        error: error,
                        onRetry: () =>
                            ref.invalidate(commentsProvider(post.id)),
                      ),
                      _ => const SkeletonList(count: 4),
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      controller: controller,
                      focusNode: focus,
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

/// Lista de personas (quién dio me gusta, seguidores…) en una hoja.
Future<void> showPeopleSheet(
  BuildContext context, {
  required String title,
  required ProviderListenable<AsyncValue<List<Profile>>> provider,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Column(
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            Expanded(
              child: Consumer(
                builder: (context, ref, _) => switch (ref.watch(provider)) {
                  AsyncData(:final value) when value.isEmpty =>
                    const EmptyState(
                      icon: Icons.people_outline,
                      text: 'Nadie todavía.',
                    ),
                  AsyncData(:final value) => ListView(
                    children: [
                      for (final p in value)
                        PersonTile(
                          profile: p,
                          onTap: () {
                            Navigator.of(sheet).pop();
                            context.push('/social/u/${p.id}');
                          },
                        ),
                    ],
                  ),
                  AsyncError(:final error) => ErrorView(error: error),
                  _ => const SkeletonList(count: 4),
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Fila de una persona con su botón Seguir/Siguiendo.
class PersonTile extends ConsumerWidget {
  const PersonTile({super.key, required this.profile, this.onTap});
  final Profile profile;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final myId = ref.watch(socialRepositoryProvider)?.myId;
    final isMe = profile.id == myId;
    final following = isMe
        ? false
        : ref.watch(isFollowingProvider(profile.id)).value;
    final actions = ref.read(socialActionsProvider);
    return ListTile(
      leading: UserAvatar(profile),
      title: Text(profile.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('@${profile.username}'),
      onTap: onTap ?? () => context.push('/social/u/${profile.id}'),
      trailing: isMe || following == null
          ? null
          : following
          ? OutlinedButton(
              onPressed: () => actions.setFollowing(profile.id, false),
              child: const Text('Siguiendo'),
            )
          : FilledButton(
              onPressed: () => actions.setFollowing(profile.id, true),
              child: const Text('Seguir'),
            ),
    );
  }
}

/// Enviar una canción o publicación por mensaje a alguien.
Future<void> showShareSheet(BuildContext context, {Track? track, Post? post}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => Consumer(
      builder: (context, ref, _) {
        final repo = ref.watch(socialRepositoryProvider);
        if (repo == null) {
          return const SizedBox(
            height: 160,
            child: EmptyState(
              icon: Icons.lock_outline,
              text: 'Inicia sesión para enviar mensajes.',
            ),
          );
        }
        final convs = ref.watch(conversationsProvider).value ?? const [];
        final following = ref.watch(followingProvider(repo.myId)).value ?? [];
        final people = <String, Profile>{
          for (final c in convs) c.other.id: c.other,
          for (final p in following) p.id: p,
        }.values.toList();
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.55,
            child: Column(
              children: [
                const Text(
                  'Enviar a…',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                Expanded(
                  child: people.isEmpty
                      ? const EmptyState(
                          icon: Icons.send_outlined,
                          text:
                              'Sigue a alguien o abre un chat para poder '
                              'enviarle canciones.',
                        )
                      : ListView(
                          children: [
                            for (final p in people)
                              ListTile(
                                leading: UserAvatar(p),
                                title: Text(p.name),
                                subtitle: Text('@${p.username}'),
                                trailing: const Icon(Icons.send_rounded),
                                onTap: () async {
                                  Navigator.of(sheet).pop();
                                  try {
                                    await ref
                                        .read(socialActionsProvider)
                                        .shareWith(
                                          p.id,
                                          track: track,
                                          post: post,
                                        );
                                    showAppMessage('Enviado a ${p.name}');
                                  } catch (e) {
                                    showAppMessage(
                                      'No se pudo enviar: ${friendlyError(e)}',
                                    );
                                  }
                                },
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Explica un error en palabras simples (sin el texto técnico).
String friendlyError(Object error) {
  final s = '$error';
  if (s.contains('SocketException') ||
      s.contains('Failed host lookup') ||
      s.contains('Connection') ||
      s.contains('ClientException')) {
    return 'Sin conexión a internet. Inténtalo de nuevo.';
  }
  if (s.contains('Payload too large') ||
      s.contains('maximum allowed size') ||
      s.contains('413')) {
    return 'El archivo es muy pesado (máximo 10 MB).';
  }
  if (s.contains('42703') ||
      s.contains('PGRST202') ||
      s.contains('PGRST200') ||
      s.contains('does not exist') ||
      s.contains('schema cache')) {
    return 'Falta actualizar la base de datos: corre el archivo SQL nuevo '
        'en Supabase (ver README).';
  }
  if (s.contains('JWT') || s.contains('401')) {
    return 'Tu sesión venció. Cierra sesión y vuelve a entrar.';
  }
  return 'Algo salió mal. Inténtalo de nuevo.';
}

/// Mensaje de error amable con botón para reintentar y el detalle técnico
/// escondido (por si hay que reportarlo).
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 48, color: scheme.primary),
            const SizedBox(height: 12),
            Text(friendlyError(error), textAlign: TextAlign.center),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (onRetry != null)
                  FilledButton.tonal(
                    onPressed: onRetry,
                    child: const Text('Reintentar'),
                  ),
                TextButton(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: '$error'));
                    showAppMessage('Detalle copiado');
                  },
                  child: const Text('Copiar detalle'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Estado vacío con un ícono y un texto amable.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.text,
    this.action,
  });
  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 32,
              backgroundColor: scheme.primaryContainer,
              child: Icon(icon, size: 30, color: scheme.onPrimaryContainer),
            ),
            const SizedBox(height: 14),
            Text(text, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 12), action!],
          ],
        ),
      ),
    );
  }
}

/// Esqueleto de carga (filas grises que laten) en vez del circulito.
class SkeletonList extends StatefulWidget {
  const SkeletonList({super.key, this.count = 5, this.withImage = false});
  final int count;
  final bool withImage;

  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: base,
        borderRadius: BorderRadius.circular(8),
      ),
    );
    return FadeTransition(
      opacity: Tween(begin: 0.45, end: 1.0).animate(_c),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < widget.count; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(radius: 20, backgroundColor: base),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          bar(140, 12),
                          const SizedBox(height: 6),
                          bar(90, 10),
                        ],
                      ),
                    ],
                  ),
                  if (widget.withImage) ...[
                    const SizedBox(height: 10),
                    AspectRatio(aspectRatio: 1, child: bar(double.infinity, 0)),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Ícono con un globito con el número de mensajes sin leer.
class UnreadBadge extends ConsumerWidget {
  const UnreadBadge({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(unreadTotalProvider).value ?? 0;
    return Badge(
      isLabelVisible: n > 0,
      label: Text(n > 99 ? '99+' : '$n'),
      child: child,
    );
  }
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
