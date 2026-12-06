import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/app_shell.dart';
import '../data/social_models.dart';
import '../data/social_providers.dart';
import 'social_widgets.dart';

const _bottomSpace = EdgeInsets.only(bottom: 180);

class SocialHomeScreen extends ConsumerWidget {
  const SocialHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Social'),
        actions: [
          IconButton(
            tooltip: 'Buscar personas',
            icon: const Icon(Icons.person_search_outlined),
            onPressed: () => context.push('/social/buscar'),
          ),
          const TopActions(inMusic: false),
        ],
      ),
      body: const SocialGuard(child: _Feed()),
    );
  }
}

class _Feed extends ConsumerWidget {
  const _Feed();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final posts = ref.watch(feedProvider);
    final suggestions =
        ref.watch(suggestionsProvider).value ?? const <Suggestion>[];

    // Intercala una sugerencia cada 2 publicaciones (o todas si no hay posts).
    final items = <Widget>[];
    final list = posts.value ?? const <Post>[];
    var s = 0;
    for (var i = 0; i < list.length; i++) {
      items.add(PostCard(post: list[i]));
      if (i.isOdd && s < suggestions.length) {
        items.add(SuggestionCard(suggestion: suggestions[s++]));
      }
    }
    while (s < suggestions.length) {
      items.add(SuggestionCard(suggestion: suggestions[s++]));
    }

    return RefreshIndicator(
      onRefresh: () async {
        ref
          ..invalidate(feedProvider)
          ..invalidate(storyFeedProvider)
          ..invalidate(suggestionsProvider);
      },
      child: ListView(
        padding: _bottomSpace,
        children: [
          const _StoriesRow(),
          const Divider(height: 1),
          if (posts.isLoading && list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (posts.hasError)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('No se pudo cargar el feed: ${posts.error}'),
            ),
          if (!posts.isLoading && items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                children: [
                  const Text(
                    'Aún no hay nada por aquí. Sigue a alguien o comparte '
                    'la canción que estás escuchando.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: () => context.push('/social/buscar'),
                    child: const Text('Buscar personas'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          ...items,
        ],
      ),
    );
  }
}

class _StoriesRow extends ConsumerWidget {
  const _StoriesRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(storyFeedProvider).value ?? const <List<Story>>[];
    final me = ref.watch(myProfileProvider).value;
    final myId = ref.watch(socialRepositoryProvider)?.myId;
    final mine = groups.where((g) => g.first.author.id == myId).firstOrNull;
    final others = groups.where((g) => g.first.author.id != myId).toList();
    final scheme = Theme.of(context).colorScheme;

    Widget bubble({
      required Widget avatar,
      required String label,
      required bool ring,
      required VoidCallback onTap,
      Widget? badge,
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(40),
        onTap: onTap,
        child: SizedBox(
          width: 76,
          child: Column(
            children: [
              Stack(
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: ring ? scheme.primary : Colors.transparent,
                        width: 3,
                      ),
                    ),
                    child: avatar,
                  ),
                  if (badge != null)
                    Positioned(right: 0, bottom: 0, child: badge),
                ],
              ),
              const SizedBox(height: 4),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );

    return SizedBox(
      height: 112,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        children: [
          bubble(
            avatar: me == null
                ? CircleAvatar(
                    radius: 30,
                    backgroundColor: scheme.surfaceContainer,
                  )
                : UserAvatar(me, radius: 30),
            label: 'Tu historia',
            ring: mine != null,
            onTap: () => mine != null
                ? context.push('/historias/0')
                : context.go('/social/crear?tipo=historia'),
            badge: mine == null
                ? CircleAvatar(
                    radius: 11,
                    backgroundColor: scheme.primary,
                    child: Icon(Icons.add, size: 16, color: scheme.onPrimary),
                  )
                : null,
          ),
          for (var i = 0; i < others.length; i++)
            bubble(
              avatar: UserAvatar(others[i].first.author, radius: 30),
              label: others[i].first.author.username,
              ring: true,
              onTap: () =>
                  context.push('/historias/${i + (mine == null ? 0 : 1)}'),
            ),
        ],
      ),
    );
  }
}

class PeopleSearchScreen extends ConsumerWidget {
  const PeopleSearchScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(peopleSearchQueryProvider);
    final results = ref.watch(peopleSearchProvider);
    return Scaffold(
      appBar: AppBar(
        titleTextStyle: Theme.of(context).textTheme.titleLarge,
        title: const Text('Buscar personas'),
      ),
      body: SocialGuard(
        child: ListView(
          padding: _bottomSpace,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'Nombre o usuario',
                  prefixIcon: Icon(Icons.search),
                ),
                onSubmitted: ref.read(peopleSearchQueryProvider.notifier).set,
              ),
            ),
            if (query.isNotEmpty)
              ...switch (results) {
                AsyncData(:final value) when value.isEmpty => [
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No encontramos a nadie con ese nombre.'),
                  ),
                ],
                AsyncData(:final value) => [
                  for (final p in value)
                    ListTile(
                      leading: UserAvatar(p),
                      title: Text(p.name),
                      subtitle: Text('@${p.username}'),
                      onTap: () => context.push('/social/u/${p.id}'),
                    ),
                ],
                AsyncError(:final error) => [Text('$error')],
                _ => [const Center(child: CircularProgressIndicator())],
              },
          ],
        ),
      ),
    );
  }
}
