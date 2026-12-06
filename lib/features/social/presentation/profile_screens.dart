import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/app_shell.dart';
import '../data/social_models.dart';
import '../data/social_providers.dart';
import 'social_widgets.dart';

/// Tu perfil (pestaña Perfil).
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final myId = ref.watch(socialRepositoryProvider)?.myId;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Perfil'),
        actions: const [TopActions(inMusic: false)],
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
    final actions = ref.read(socialActionsProvider);
    final scheme = Theme.of(context).colorScheme;

    final profile = profileAsync.value;
    if (profile == null) {
      return profileAsync.hasError
          ? Center(child: Text('${profileAsync.error}'))
          : const Center(child: CircularProgressIndicator());
    }

    Widget stat(int n, String label) => Expanded(
      child: Column(
        children: [
          Text(
            '$n',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          Text(label),
        ],
      ),
    );

    return RefreshIndicator(
      onRefresh: () async => ref
        ..invalidate(profileProvider(userId))
        ..invalidate(profileStatsProvider(userId))
        ..invalidate(postsByProvider(userId)),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 180),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                UserAvatar(profile, radius: 40),
                const SizedBox(width: 16),
                stat(stats.posts, 'publicaciones'),
                stat(stats.followers, 'seguidores'),
                stat(stats.following, 'seguidos'),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profile.name,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                if (profile.bio != null && profile.bio!.isNotEmpty)
                  Text(profile.bio!),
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
                            child: const Text('Seguir'),
                          ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final id = await ref
                            .read(socialRepositoryProvider)!
                            .openConversationWith(userId);
                        if (context.mounted) {
                          context.push('/social/mensajes/$id', extra: profile);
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
          const SizedBox(height: 16),
          const Divider(height: 1),
          if (posts.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('Sin publicaciones todavía.')),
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
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => Scaffold(
                          appBar: AppBar(),
                          body: ListView(children: [PostCard(post: p)]),
                        ),
                      ),
                    ),
                    child: (p.mediaUrl ?? p.track?.artworkUrl) == null
                        ? ColoredBox(
                            color: scheme.surfaceContainer,
                            child: const Icon(Icons.music_note),
                          )
                        : Image.network(
                            p.mediaUrl ?? p.track!.artworkUrl!,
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
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
      }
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
                      if (img != null) setState(() => _avatar = img);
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
