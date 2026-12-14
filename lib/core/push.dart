import 'dart:async';

// getToken/onTokenRefresh siguen funcionando con la API HTTP v1 de FCM
// (send-push manda a ese código); la API nueva da otro tipo de id.
// ignore_for_file: deprecated_member_use

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/social/data/notifications.dart';
import '../features/social/data/social_providers.dart';
import '../features/social/data/social_repository.dart';
import 'messenger.dart';
import 'router.dart';

/// Avisos push (Firebase Cloud Messaging), solo en Android.
///
/// Al iniciar sesión guarda el código de este celular en Supabase. Al tocar
/// un aviso abre la pantalla que corresponde (perfil, publicación o chat).
/// Si la app no trae `google-services.json`, Firebase no arranca y la app
/// sigue igual, sin avisos.
final pushSyncProvider = Provider<void>((ref) {
  final repo = ref.watch(socialRepositoryProvider);
  if (repo == null || !pushSupported) return;
  final subs = <StreamSubscription<Object?>>[];
  ref.onDispose(() {
    for (final s in subs) {
      s.cancel();
    }
  });

  void open(RemoteMessage m) {
    final route = m.data['route'];
    if (route is String && route.startsWith('/')) {
      ref.read(routerProvider).push(route);
    }
  }

  Future<void> start() async {
    if (!await ensureFirebase()) return;
    final fcm = FirebaseMessaging.instance;
    await fcm.requestPermission();
    final token = await fcm.getToken();
    if (token != null) await repo.savePushToken(token);
    subs
      ..add(fcm.onTokenRefresh.listen((t) => repo.savePushToken(t).ignore()))
      ..add(FirebaseMessaging.onMessageOpenedApp.listen(open))
      // Con la app abierta Android no muestra el aviso: sale abajo.
      ..add(
        FirebaseMessaging.onMessage.listen((m) {
          ref.invalidate(unreadActivityProvider);
          ref.invalidate(unreadTotalProvider);
          final n = m.notification;
          if (n == null) return;
          // Si ya estás en ese chat, no hace falta avisar.
          final route = m.data['route'];
          final here = ref
              .read(routerProvider)
              .routerDelegate
              .currentConfiguration
              .uri
              .path;
          if (route == here) return;
          showAppMessage(
            [n.title, n.body].whereType<String>().join(': '),
            actionLabel: 'Ver',
            onAction: () => open(m),
          );
        }),
      );
    final initial = await fcm.getInitialMessage();
    if (initial != null) open(initial);
  }

  start().catchError((Object _) {});
});

bool get pushSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

Future<bool> ensureFirebase() async {
  if (Firebase.apps.isNotEmpty) return true;
  try {
    await Firebase.initializeApp();
    return true;
  } catch (_) {
    return false;
  }
}

/// Al cerrar sesión: este celular deja de recibir avisos de esa cuenta.
Future<void> forgetPushToken(SocialRepository? repo) async {
  if (repo == null || !pushSupported || Firebase.apps.isEmpty) return;
  try {
    final token = await FirebaseMessaging.instance.getToken();
    if (token != null) await repo.deletePushToken(token);
  } catch (_) {}
}
