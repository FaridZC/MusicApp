import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/messenger.dart';
import '../../../shared/app_shell.dart';
import '../../music/data/music_source.dart';
import '../../music/player/player_controller.dart';
import '../../music/presentation/music_widgets.dart';
import '../data/now_playing.dart';
import '../data/social_models.dart';
import '../data/social_providers.dart';
import 'avatar_crop.dart';
import 'social_widgets.dart';
import '../../../shared/glass.dart';

/// Tu perfil (pestaña Perfil).
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final myId = ref.watch(socialRepositoryProvider)?.myId;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Perfil'),
        actions: [
          GlassIconButton(
            tooltip: 'Buscar personas',
            icon: const Icon(Icons.person_search_outlined),
            onPressed: () => context.push('/social/buscar'),
          ),
          const TopActions(inMusic: false),
        ],
      ),
      body: SocialGuard(
        child: myId == null ? const SizedBox() : _ProfileBody(userId: myId),
      ),
    );
  }
}

/// Perfil de otra persona.
class UserProfileScreen extends ConsumerWidget {
  const UserProfileScreen({super.key, required this.userId});
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider(userId)).value;
    return Scaffold(
      appBar: AppBar(
        titleTextStyle: Theme.of(context).textTheme.titleLarge,
        title: Text(profile == null ? '' : '@${profile.username}'),
      ),
      body: SocialGuard(child: _ProfileBody(userId: userId)),
    );
  }
}

class _ProfileBody extends ConsumerWidget {
  const _ProfileBody({required this.userId});
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isMe = ref.watch(socialRepositoryProvider)?.myId == userId;
    final profileAsync = ref.watch(profileProvider(userId));
    final stats =
        ref.watch(profileStatsProvider(userId)).value ?? const ProfileStats();
    final posts = ref.watch(postsByProvider(userId)).value ?? const <Post>[];
    final following = isMe
        ? false
        : (ref.watch(isFollowingProvider(userId)).value ?? false);
    final followsMe = isMe
        ? false
        : (ref.watch(followsMeProvider(userId)).value ?? false);
    final actions = ref.read(socialActionsProvider);
    final scheme = Theme.of(context).colorScheme;

    final profile = profileAsync.value;
    if (profile == null) {
      return profileAsync.hasError
          ? ErrorView(
              error: profileAsync.error!,
              onRetry: () => ref.invalidate(profileProvider(userId)),
            )
          : const SkeletonList(count: 3);
    }

    Widget stat(int n, String label, [VoidCallback? onTap]) => Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              Text(
                '$n',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              // En pantallas angostas la palabra se achica en vez de
              // partirse en dos líneas ("publicacion / es").
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label, maxLines: 1, softWrap: false),
              ),
            ],
          ),
        ),
      ),
    );

    void openNetwork(int tab) =>
        context.push('/social/u/$userId/red?tab=$tab', extra: profile);

    return RefreshIndicator(
      onRefresh: () async => ref
        ..invalidate(profileProvider(userId))
        ..invalidate(profileStatsProvider(userId))
        ..invalidate(postsByProvider(userId))
        ..invalidate(topArtistsProvider(userId))
        ..invalidate(musicMatchProvider(userId)),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 180),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(
              builder: (context, box) {
                final numbers = [
                  stat(stats.posts, 'publicaciones'),
                  stat(stats.followers, 'seguidores', () => openNetwork(0)),
                  stat(stats.following, 'seguidos', () => openNetwork(1)),
                ];
                // Celulares angostos: los números van debajo de la foto.
                if (box.maxWidth < 330) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      UserAvatar(profile, radius: 40),
                      const SizedBox(height: 12),
                      Row(children: numbers),
                    ],
                  );
                }
                return Row(
                  children: [
                    UserAvatar(profile, radius: 40),
                    const SizedBox(width: 16),
                    ...numbers,
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        profile.name,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (followsMe) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Te sigue',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                // Tu @usuario, para que te puedan buscar.
                InkWell(
                  onTap: () async {
                    await Clipboard.setData(
                      ClipboardData(text: '@${profile.username}'),
                    );
                    showAppMessage('Usuario copiado: @${profile.username}');
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '@${profile.username}',
                          style: TextStyle(color: scheme.primary),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.copy_rounded,
                          size: 14,
                          color: scheme.primary,
                        ),
                      ],
                    ),
                  ),
                ),
                if (profile.bio != null && profile.bio!.isNotEmpty)
                  Text(profile.bio!),
                if (ref.watch(nowPlayingProvider(userId)).value
                    case final track?)
                  _NowPlaying(track: track),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                if (isMe)
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () => context.push('/social/perfil/editar'),
                      child: const Text('Editar perfil'),
                    ),
                  )
                else ...[
                  Expanded(
                    child: following
                        ? FilledButton.tonal(
                            onPressed: () =>
                                actions.setFollowing(userId, false),
                            child: const Text('Siguiendo'),
                          )
                        : FilledButton(
                            onPressed: () => actions.setFollowing(userId, true),
                            child: Text(
                              followsMe ? 'Seguir también' : 'Seguir',
                            ),
                          ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        try {
                          final id = await ref
                              .read(socialRepositoryProvider)!
                              .openConversationWith(userId);
                          if (context.mounted) {
                            context.push(
                              '/social/mensajes/$id',
                              extra: profile,
                            );
                          }
                        } catch (e) {
                          showAppMessage(
                            'No se pudo abrir el chat: ${friendlyError(e)}',
                          );
                        }
                      },
                      child: const Text('Mensaje'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Text(
                  'Canción del momento',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                if (isMe)
                  TextButton(
                    onPressed: () async {
                      final t = await pickTrack(context);
                      if (t != null) await actions.setFavoriteTrack(t);
                    },
                    child: Text(
                      profile.favoriteTrack == null ? 'Elegir' : 'Cambiar',
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: profile.favoriteTrack == null
                ? Text(
                    isMe ? 'Aún no elegiste una.' : 'Sin canción del momento.',
                  )
                : Align(
                    alignment: Alignment.centerLeft,
                    child: SongChip(profile.favoriteTrack!),
                  ),
          ),
          _MusicProfile(userId: userId, isMe: isMe),
          const SizedBox(height: 16),
          const Divider(height: 1),
          if (posts.isEmpty)
            const EmptyState(
              icon: Icons.photo_library_outlined,
              text: 'Sin publicaciones todavía.',
            )
          else
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
              children: [
                for (final p in posts)
                  InkWell(
                    onTap: () => context.push('/social/p/${p.id}'),
                    child: (p.mediaUrl ?? p.track?.artworkUrl) == null
                        ? ColoredBox(
                            color: scheme.surfaceContainer,
                            child: Icon(
                              p.playlist != null
                                  ? Icons.queue_music
                                  : Icons.music_note,
                            ),
                          )
                        : CachedNetworkImage(
                            imageUrl: p.mediaUrl ?? p.track!.artworkUrl!,
                            fit: BoxFit.cover,
                          ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Perfil musical: los 3 artistas que más escucha este mes y, en el perfil
/// de otra persona, cuánto coinciden sus gustos con los tuyos.
class _MusicProfile extends ConsumerWidget {
  const _MusicProfile({required this.userId, required this.isMe});
  final String userId;
  final bool isMe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = ref.watch(topArtistsProvider(userId)).value ?? const [];
    final match = isMe ? null : ref.watch(musicMatchProvider(userId)).value;
    final scheme = Theme.of(context).colorScheme;
    if (top.isEmpty && match == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (top.isNotEmpty) ...[
            const Text(
              'Lo que más escucha este mes',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final (i, a) in top.indexed)
                  Chip(
                    avatar: CircleAvatar(
                      backgroundColor: scheme.primary,
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(color: scheme.onPrimary, fontSize: 12),
                      ),
                    ),
                    label: Text(a.artist),
                  ),
              ],
            ),
          ],
          if (match != null) ...[
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              color: scheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox.square(
                          dimension: 52,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              CircularProgressIndicator(
                                value: match.percent / 100,
                                strokeWidth: 5,
                                backgroundColor: scheme.surface.withValues(
                                  alpha: 0.4,
                                ),
                              ),
                              Text(
                                '${match.percent}%',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            match.artists.isEmpty
                                ? 'Compatibilidad musical. Aún no tienen '
                                      'artistas en común.'
                                : 'Compatibilidad musical. En común: '
                                      '${match.artists.take(4).join(', ')}',
                            style: TextStyle(color: scheme.onPrimaryContainer),
                          ),
                        ),
                      ],
                    ),
                    if (match.tracks.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Canciones en común (${match.tracks.length})',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 64,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final (i, t) in match.tracks.indexed)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => ref
                                      .read(playerProvider.notifier)
                                      .playTracks(match.tracks, startIndex: i),
                                  child: Artwork(
                                    t.artworkUrl,
                                    size: 64,
                                    radius: 8,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Seguidores y seguidos de alguien, en dos pestañas.
class FollowListScreen extends ConsumerWidget {
  const FollowListScreen({
    super.key,
    required this.userId,
    this.initialTab = 0,
    this.profile,
  });
  final String userId;
  final int initialTab;
  final Profile? profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget list(AsyncValue<List<Profile>> people, String empty) =>
        switch (people) {
          AsyncData(:final value) when value.isEmpty => EmptyState(
            icon: Icons.people_outline,
            text: empty,
          ),
          AsyncData(:final value) => ListView(
            padding: const EdgeInsets.only(bottom: 180),
            children: [for (final p in value) PersonTile(profile: p)],
          ),
          AsyncError(:final error) => ErrorView(error: error),
          _ => const SkeletonList(count: 4),
        };
    return DefaultTabController(
      length: 2,
      initialIndex: initialTab.clamp(0, 1),
      child: Scaffold(
        appBar: AppBar(
          titleTextStyle: Theme.of(context).textTheme.titleLarge,
          title: Text(profile == null ? '' : '@${profile!.username}'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Seguidores'),
              Tab(text: 'Seguidos'),
            ],
          ),
        ),
        body: SocialGuard(
          child: TabBarView(
            children: [
              list(
                ref.watch(followersProvider(userId)),
                'Todavía nadie sigue esta cuenta.',
              ),
              list(
                ref.watch(followingProvider(userId)),
                'Todavía no sigue a nadie.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una sola publicación (desde la grilla del perfil o un mensaje).
class PostScreen extends ConsumerWidget {
  const PostScreen({super.key, required this.postId});
  final String postId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = ref.watch(postProvider(postId));
    return Scaffold(
      appBar: AppBar(
        titleTextStyle: Theme.of(context).textTheme.titleLarge,
        title: const Text('Publicación'),
      ),
      body: SocialGuard(
        child: switch (post) {
          AsyncData(:final value) => ListView(
            padding: const EdgeInsets.only(bottom: 180),
            children: [PostCard(post: value)],
          ),
          AsyncError(:final error) => ErrorView(
            error: error,
            onRetry: () => ref.invalidate(postProvider(postId)),
          ),
          _ => const SkeletonList(count: 1, withImage: true),
        },
      ),
    );
  }
}

/// Canciones de una lista compartida en Social.
class SharedPlaylistScreen extends ConsumerWidget {
  const SharedPlaylistScreen({super.key, required this.id, this.name = ''});
  final String id;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(sharedPlaylistTracksProvider(id));
    final player = ref.read(playerProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        titleTextStyle: Theme.of(context).textTheme.titleLarge,
        title: Text(name),
        actions: [
          if (tracks.value case final List<Track> list when list.isNotEmpty)
            GlassIconButton(
              tooltip: 'Reproducir',
              icon: const Icon(Icons.play_arrow_rounded),
              onPressed: () => player.playTracks(list),
            ),
        ],
      ),
      body: switch (tracks) {
        AsyncData(:final value) when value.isEmpty => const EmptyState(
          icon: Icons.queue_music,
          text: 'Esta lista está vacía o ya no es pública.',
        ),
        AsyncData(:final value) => ListView(
          padding: const EdgeInsets.only(bottom: 180),
          children: [
            for (var i = 0; i < value.length; i++)
              TrackTile(
                track: value[i],
                onTap: () => player.playTracks(value, startIndex: i),
              ),
          ],
        ),
        AsyncError(:final error) => ErrorView(error: error),
        _ => const SkeletonList(count: 5),
      },
    );
  }
}

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _name = TextEditingController();
  final _bio = TextEditingController();
  PickedImage? _avatar;
  bool _saving = false;
  bool _loaded = false;

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final repo = ref.read(socialRepositoryProvider)!;
      final avatarUrl = _avatar == null
          ? null
          : await repo.uploadImage(_avatar!.bytes, _avatar!.ext);
      await ref
          .read(socialActionsProvider)
          .updateProfile(
            displayName: _name.text.trim(),
            bio: _bio.text.trim(),
            avatarUrl: avatarUrl,
          );
      if (mounted) context.pop();
    } catch (e) {
      showAppMessage('No se pudo guardar: ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(myProfileProvider).value;
    if (me != null && !_loaded) {
      _loaded = true;
      _name.text = me.displayName ?? '';
      _bio.text = me.bio ?? '';
    }
    return Scaffold(
      appBar: AppBar(
        titleTextStyle: Theme.of(context).textTheme.titleLarge,
        title: const Text('Editar perfil'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: const Text('Guardar'),
          ),
        ],
      ),
      body: me == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () async {
                      final img = await pickImage();
                      if (img == null || !context.mounted) return;
                      // Antes de subirla, se centra dentro del círculo.
                      final cropped = await cropAvatar(context, img.bytes);
                      if (cropped != null) {
                        setState(() => _avatar = (bytes: cropped, ext: 'jpg'));
                      }
                    },
                    child: _avatar == null
                        ? UserAvatar(me, radius: 48)
                        : CircleAvatar(
                            radius: 48,
                            backgroundImage: MemoryImage(_avatar!.bytes),
                          ),
                  ),
                ),
                const Center(child: Text('Toca la foto para cambiarla')),
                const SizedBox(height: 24),
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Nombre'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _bio,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Presentación'),
                ),
              ],
            ),
    );
  }
}

/// "Escuchando ahora": la canción que suena en el celular de esa persona.
class _NowPlaying extends ConsumerWidget {
  const _NowPlaying({required this.track});
  final Track track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showSongSheet(context, ref, track),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
            child: Row(
              children: [
                Artwork(track.artworkUrl, size: 40, radius: 8),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.graphic_eq_rounded,
                            size: 14,
                            color: scheme.onPrimaryContainer,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Escuchando ahora',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '${track.title} · ${track.artist}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
