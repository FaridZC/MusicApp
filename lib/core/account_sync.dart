import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/social/data/social_providers.dart';
import 'theme/app_themes.dart';
import 'theme/appearance_controller.dart';
import 'theme/theme_controller.dart';

/// Lo que se hace al iniciar sesión, en cualquier celular:
/// - crea tu perfil si falta (así siempre te encuentran en Buscar personas),
/// - trae tu tema y apariencia guardados en tu cuenta (y guarda los cambios),
/// - borra tus archivos vencidos (chat de más de 30 días, historias viejas).
///
/// Lo vigila el widget raíz; no hace nada sin cuenta.
final accountSyncProvider = Provider<void>((ref) {
  final repo = ref.watch(socialRepositoryProvider);
  if (repo == null) return;

  var ready = false;
  Timer? saveLater;

  Map<String, dynamic> current() {
    final look = ref.read(appearanceProvider);
    return {
      'palette': ref.read(themeControllerProvider).id,
      'theme_mode': look.mode.name,
      'pure_black': look.pureBlack,
      'glass': look.glass,
      'reduce_transparency': look.reduceTransparency,
      'neon': look.neon,
      'neon_palette': ref.read(neonPaletteProvider).id,
    };
  }

  void save() {
    if (!ready) return;
    saveLater?.cancel();
    saveLater = Timer(const Duration(seconds: 2), () {
      repo.saveSettings(current()).catchError((Object _) {});
    });
  }

  ref
    ..onDispose(() => saveLater?.cancel())
    ..listen(themeControllerProvider, (_, _) => save())
    ..listen(neonPaletteProvider, (_, _) => save())
    ..listen(appearanceProvider, (_, _) => save());

  Future<void> start() async {
    try {
      await repo.ensureProfile();
      ref.invalidate(myProfileProvider);
    } catch (_) {
      // Sin la migración nueva: el resto sigue igual.
    }
    try {
      final saved = await repo.loadSettings();
      if (saved['palette'] case final String id) {
        await ref
            .read(themeControllerProvider.notifier)
            .select(paletteById(id));
      }
      if (saved['neon_palette'] case final String id) {
        await ref
            .read(neonPaletteProvider.notifier)
            .select(neonPaletteById(id));
      }
      if (saved['theme_mode'] case final String mode) {
        await ref
            .read(appearanceProvider.notifier)
            .apply(
              Appearance(
                mode: ThemeMode.values.firstWhere(
                  (m) => m.name == mode,
                  orElse: () => ThemeMode.system,
                ),
                pureBlack: saved['pure_black'] == true,
                glass: saved['glass'] == true,
                reduceTransparency: saved['reduce_transparency'] == true,
                neon: saved['neon'] == true,
              ),
            );
      }
      ready = true;
      if (saved.isEmpty) save();
    } catch (_) {
      ready = true;
    }
    try {
      await repo.cleanupOldFiles();
    } catch (_) {
      // Se vuelve a intentar la próxima vez que abras la app.
    }
  }

  unawaited(start());
});
