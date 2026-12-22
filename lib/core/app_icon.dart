import 'tv.dart';

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Un ícono de la app para elegir en Ajustes.
class AppIconOption {
  const AppIconOption(this.id, this.name, {this.neon = false});
  final String id;
  final String name;
  final bool neon;

  /// Vista previa (192 px) en `assets/app_icons/`.
  String get asset => 'assets/app_icons/$id.png';
}

/// Los 12 íconos: el principal, 5 planos y 6 neón. Los ids coinciden con
/// `AppIconBridge.kt` (Android) y los `AppIcon-<id>` de iOS.
const appIcons = [
  AppIconOption('violeta', 'Violeta'),
  AppIconOption('negro', 'Negro'),
  AppIconOption('claro', 'Claro'),
  AppIconOption('menta', 'Menta'),
  AppIconOption('naranja', 'Naranja'),
  AppIconOption('azul', 'Azul'),
  AppIconOption('laser', 'Láser', neon: true),
  AppIconOption('aurora', 'Aurora', neon: true),
  AppIconOption('eclipse', 'Eclipse', neon: true),
  AppIconOption('ion', 'Ion', neon: true),
  AppIconOption('plasma', 'Plasma', neon: true),
  AppIconOption('solar', 'Solar', neon: true),
];

AppIconOption appIconById(String? id) =>
    appIcons.firstWhere((i) => i.id == id, orElse: () => appIcons.first);

/// Cambia el ícono de la app (canal `musicapp/icon`).
///
/// En Android el cambio queda pendiente y se aplica con [applyPending]
/// cuando la app pasa a segundo plano sin música (o al cerrarla): algunos
/// lanzadores cierran la app al cambiarlo. En iPhone es inmediato y iOS
/// muestra su propio aviso.
class AppIconController extends Notifier<String> {
  static const _channel = MethodChannel('musicapp/icon');

  /// Solo en Android e iPhone/iPad (en la TV se ve el banner).
  static bool get supported =>
      !kIsWeb && !isTv && (Platform.isAndroid || Platform.isIOS);

  /// En Android el ícono cambia al salir de la app.
  static bool get changesLater => !kIsWeb && Platform.isAndroid;

  @override
  String build() {
    if (supported) _load();
    return appIcons.first.id;
  }

  Future<void> _load() async {
    try {
      final id = await _channel.invokeMethod<String>('current');
      if (id != null) state = appIconById(id).id;
    } catch (_) {}
  }

  Future<void> select(String id) async {
    if (!supported || id == state) return;
    final before = state;
    state = id;
    try {
      await _channel.invokeMethod<void>('set', id);
    } catch (_) {
      state = before;
      rethrow;
    }
  }

  /// Aplica el ícono pendiente (Android). Llamar con la app en segundo
  /// plano y sin música.
  static Future<void> applyPending() async {
    if (!changesLater) return;
    try {
      await _channel.invokeMethod<void>('apply');
    } catch (_) {}
  }
}

final appIconProvider = NotifierProvider<AppIconController, String>(
  AppIconController.new,
);
