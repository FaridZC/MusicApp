import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/notifications.dart';
import '../data/social_models.dart';
import '../data/social_providers.dart';
import 'social_widgets.dart';
import '../../../shared/glass.dart';

/// Campana de Social con un puntito si hay actividad sin ver.
class ActivityButton extends ConsumerWidget {
  const ActivityButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(unreadActivityProvider).value ?? 0;
    // El globito va por fuera del botón, para que no lo tape el círculo.
    return Badge(
      isLabelVisible: n > 0,
      label: Text(n > 99 ? '99+' : '$n'),
      offset: const Offset(-2, 2),
      child: GlassIconButton(
        tooltip: 'Actividad',
        icon: Icon(n > 0 ? Icons.favorite : Icons.favorite_border),
        onPressed: () => context.push('/social/actividad'),
      ),
    );
  }
}

/// Quién te siguió, le dio me gusta o comentó tus publicaciones.
class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});

  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  @override
  void initState() {
    super.initState();
    // Al abrirla, todo queda visto (el puntito se va).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await ref.read(socialRepositoryProvider)?.markNotificationsRead();
      } catch (_) {}
      ref.invalidate(unreadActivityProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    final activity = ref.watch(activityProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Actividad')),
      body: SocialGuard(
        child: switch (activity) {
          AsyncData(:final value) when value.isEmpty => const EmptyState(
            icon: Icons.favorite_border,
            text:
                'Aquí verás quién te sigue, le da me gusta o comenta tus '
                'publicaciones.',
          ),
          AsyncData(:final value) => RefreshIndicator(
            onRefresh: () async => ref.invalidate(activityProvider),
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 180),
              itemCount: value.length,
              itemBuilder: (_, i) => _ActivityTile(value[i]),
            ),
          ),
          AsyncError(:final error) => ErrorView(
            error: error,
            onRetry: () => ref.invalidate(activityProvider),
          ),
          _ => const SkeletonList(count: 6),
        },
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile(this.n);
  final AppNotification n;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (text, icon) = switch (n.kind) {
      'follow' => ('empezó a seguirte.', Icons.person_add_alt_1),
      'like' => ('le gustó tu publicación.', Icons.favorite),
      'comment' => (
        'comentó: ${n.body ?? ''}',
        Icons.chat_bubble_outline_rounded,
      ),
      _ => ('', Icons.notifications_none),
    };
    return ListTile(
      tileColor: n.read
          ? null
          : scheme.primaryContainer.withValues(alpha: 0.25),
      leading: Badge(
        backgroundColor: scheme.primary,
        alignment: AlignmentDirectional.bottomEnd,
        label: Icon(icon, size: 10, color: scheme.onPrimary),
        child: UserAvatar(n.actor, radius: 22),
      ),
      title: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: n.actor.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(text: ' $text'),
          ],
        ),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(timeAgo(n.createdAt)),
      onTap: () => n.postId != null
          ? context.push('/social/p/${n.postId}')
          : context.push('/social/u/${n.actor.id}'),
    );
  }
}
