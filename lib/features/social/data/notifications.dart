import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'social_models.dart';
import 'social_providers.dart';

/// La Actividad: quién te siguió, le dio me gusta o comentó.
final activityProvider = FutureProvider.autoDispose<List<AppNotification>>(
  (ref) async =>
      await ref.watch(socialRepositoryProvider)?.notifications() ?? const [],
);

/// Puntito de la campana: avisos sin ver (se revisa cada minuto).
final unreadActivityProvider = FutureProvider<int>((ref) async {
  final repo = ref.watch(socialRepositoryProvider);
  if (repo == null) return 0;
  final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  try {
    return await repo.unreadNotifications();
  } catch (_) {
    return 0; // Si falta la migración de notificaciones.
  }
});

/// Ajustes > Cuenta > Notificaciones.
final pushPrefsProvider = FutureProvider.autoDispose<Map<String, bool>>(
  (ref) async => await ref.watch(socialRepositoryProvider)?.pushPrefs() ?? {},
);

/// Si el chat está silenciado.
final chatMutedProvider = FutureProvider.autoDispose.family<bool, String>(
  (ref, id) async =>
      await ref.watch(socialRepositoryProvider)?.isChatMuted(id) ?? false,
);
