import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/app_sheet.dart';
import '../../../shared/app_shell.dart';
import '../data/social_models.dart';
import '../data/social_providers.dart';
import 'activity_screen.dart';
import 'social_widgets.dart';
import '../../../shared/glass.dart';

const _bottomSpace = EdgeInsets.only(bottom: 180);

class SocialHomeScreen extends ConsumerWidget {
  const SocialHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Social'),
        actions: [
          const ActivityButton(),
          GlassIconButton(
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
      items.add(PostCard(key: ValueKey(list[i].id), post: list[i]));
      if (i.isOdd && s < suggestions.length) {
        items.add(SuggestionCard(suggestion: suggestions[s++]));
      }
    }
    while (s < suggestions.length) {
      items.add(SuggestionCard(suggestion: suggestions[s++]));
    }
    // Entrada escalonada de las primeras tarjetas.
    for (var i = 0; i < items.length && i < 6; i++) {
      items[i] = StaggeredIn(index: i, child: items[i]);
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
            const SkeletonList(count: 2, withImage: true),
          if (posts.hasError && list.isEmpty)
            ErrorView(
              error: posts.error!,
              onRetry: () => ref.invalidate(feedProvider),
            ),
          if (!posts.isLoading && !posts.hasError && items.isEmpty)
            EmptyState(
              icon: Icons.people_alt_outlined,
              text:
                  'Aún no hay nada por aquí. Sigue a alguien o comparte '
                  'la canción que estás escuchando.',
              action: FilledButton.tonal(
                onPressed: () => context.push('/social/buscar'),
                child: const Text('Buscar personas'),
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
      bool seen = false,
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
                      // Anillo de color si hay historias sin ver; gris si
                      // ya las viste todas.
                      gradient: ring && !seen
                          ? SweepGradient(
                              colors: [
                                scheme.primary,
                                scheme.tertiary,
                                scheme.secondary,
                                scheme.primary,
                              ],
                            )
                          : null,
                      color: ring && seen ? scheme.outlineVariant : null,
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.surface,
                      ),
                      child: avatar,
                    ),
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
      height: 118,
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
                : context.push('/crear?tipo=historia'),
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
              seen: others[i].every((st) => st.seen),
              onTap: () =>
                  context.push('/historias/${i + (mine == null ? 0 : 1)}'),
            ),
        ],
      ),
    );
  }
}

class PeopleSearchScreen extends ConsumerStatefulWidget {
  const PeopleSearchScreen({super.key});

  @override
  ConsumerState<PeopleSearchScreen> createState() => _PeopleSearchState();
}

/// Busca mientras escribes (sin tener que presionar Enter).
class _PeopleSearchState extends ConsumerState<PeopleSearchScreen> {
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) ref.read(peopleSearchQueryProvider.notifier).set(v.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(peopleSearchQueryProvider);
    final results = ref.watch(peopleSearchProvider);
    final me = ref.watch(myProfileProvider).value;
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
                  hintText: 'Nombre o @usuario',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: _onChanged,
                onSubmitted: (v) {
                  _debounce?.cancel();
                  ref.read(peopleSearchQueryProvider.notifier).set(v.trim());
                },
              ),
            ),
            if (query.isEmpty && me != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  'Tu usuario es @${me.username}. Compártelo para que te '
                  'encuentren.',
                  textAlign: TextAlign.center,
                ),
              ),
            if (query.isNotEmpty)
              ...switch (results) {
                AsyncData(:final value) when value.isEmpty => [
                  EmptyState(
                    icon: Icons.person_search_outlined,
                    text:
                        'No encontramos a nadie con "$query". Revisa que el '
                        'usuario esté bien escrito (se ve en su Perfil).',
                  ),
                ],
                AsyncData(:final value) => [
                  for (final p in value) PersonTile(profile: p),
                ],
                AsyncError(:final error) => [
                  ErrorView(
                    error: error,
                    onRetry: () => ref.invalidate(peopleSearchProvider),
                  ),
                ],
                _ => [const SkeletonList(count: 3)],
              },
          ],
        ),
      ),
    );
  }
}
