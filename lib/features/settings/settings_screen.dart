import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';
import '../../core/updater.dart';
import '../../shared/app_sheet.dart';
import 'update_sheet.dart';
import '../../core/theme/app_themes.dart';
import '../../core/theme/appearance_controller.dart';
import '../../core/theme/theme_controller.dart';
import '../auth/auth_providers.dart';
import '../../core/push.dart';
import '../social/data/notifications.dart';
import '../social/data/now_playing.dart';
import '../social/data/social_models.dart';
import '../social/data/social_providers.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = ref.watch(themeControllerProvider);
    final look = ref.watch(appearanceProvider);
    final user = AppConfig.hasSupabase ? ref.watch(currentUserProvider) : null;
    final version = ref.watch(installedVersionProvider).value;

    final modeName = switch (look.mode) {
      ThemeMode.system => 'Sistema',
      ThemeMode.light => 'Claro',
      ThemeMode.dark => 'Oscuro',
    };
    var i = 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SheetAction(
            index: i++,
            icon: Icons.brightness_6_outlined,
            label: 'Apariencia',
            subtitle: look.pureBlack ? '$modeName · Negro puro' : modeName,
            onTap: () => _showAppearance(context),
          ),
          SheetAction(
            index: i++,
            icon: Icons.palette_outlined,
            label: 'Color',
            subtitle: palette.name,
            onTap: () => _showColors(context),
          ),
          if (user != null || ref.watch(socialRepositoryProvider) != null)
            SheetAction(
              index: i++,
              icon: Icons.person_outline,
              label: 'Cuenta',
              subtitle: user?.email,
              onTap: () => _showAccount(context),
            ),
          if (updatesSupported)
            SheetAction(
              index: i++,
              icon: Icons.system_update_outlined,
              label: 'Buscar actualizaciones',
              subtitle: version,
              onTap: () => checkForUpdates(context),
            ),
        ],
      ),
    );
  }
}

void _showAppearance(BuildContext context) => showAppSheet<void>(
  context: context,
  builder: (sheet) => Consumer(
    builder: (context, ref, _) {
      final look = ref.watch(appearanceProvider);
      final appearance = ref.read(appearanceProvider.notifier);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetHeader(
            title: 'Apariencia',
            icon: Icons.brightness_6_outlined,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text('Sistema'),
                  icon: Icon(Icons.brightness_auto),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text('Claro'),
                  icon: Icon(Icons.light_mode_outlined),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text('Oscuro'),
                  icon: Icon(Icons.dark_mode_outlined),
                ),
              ],
              selected: {look.mode},
              onSelectionChanged: (v) => appearance.setMode(v.first),
            ),
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            title: const Text('Negro puro (OLED)'),
            subtitle: const Text(
              'En modo oscuro, el fondo es totalmente negro para ahorrar batería.',
            ),
            value: look.pureBlack,
            onChanged: appearance.setPureBlack,
          ),
          const SizedBox(height: 8),
        ],
      );
    },
  ),
);

void _showColors(BuildContext context) => showAppSheet<void>(
  context: context,
  builder: (sheet) => Consumer(
    builder: (context, ref, _) {
      final current = ref.watch(themeControllerProvider);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetHeader(title: 'Color', icon: Icons.palette_outlined),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                for (final p in appPalettes)
                  _PaletteTile(
                    palette: p,
                    selected: p.id == current.id,
                    onTap: () =>
                        ref.read(themeControllerProvider.notifier).select(p),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  ),
);

void _showAccount(BuildContext context) => showAppSheet<void>(
  context: context,
  builder: (sheet) => Consumer(
    builder: (context, ref, _) {
      final user = AppConfig.hasSupabase
          ? ref.watch(currentUserProvider)
          : null;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SheetHeader(
            title: 'Cuenta',
            icon: Icons.person_outline,
            subtitle: user?.email,
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            secondary: const Icon(Icons.graphic_eq_rounded),
            title: const Text('Mostrar lo que escucho'),
            subtitle: const Text(
              'Tus seguidores ven "Escuchando ahora" en tu perfil.',
            ),
            value: ref.watch(shareNowPlayingProvider),
            onChanged: ref.read(shareNowPlayingProvider.notifier).set,
          ),
          SheetAction(
            icon: Icons.notifications_outlined,
            label: 'Notificaciones',
            subtitle: 'Elige qué avisos te llegan al celular',
            onTap: () {
              Navigator.of(sheet).pop();
              _showNotifications(context);
            },
          ),
          SheetAction(
            icon: Icons.logout,
            label: 'Cerrar sesión',
            onTap: () async {
              Navigator.of(sheet).pop();
              // Este celular deja de recibir avisos de esta cuenta.
              await forgetPushToken(ref.read(socialRepositoryProvider));
              await ref.read(supabaseProvider).auth.signOut();
            },
          ),
          const SizedBox(height: 8),
        ],
      );
    },
  ),
);

class _PaletteTile extends StatelessWidget {
  const _PaletteTile({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final AppPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 140,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: dark ? palette.darkSurface : palette.lightSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? palette.accent : Colors.transparent,
            width: 3,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                for (final c in [
                  palette.accent,
                  dark ? palette.darkBackground : palette.lightBackground,
                  dark ? palette.darkText : palette.lightText,
                ])
                  Container(
                    width: 22,
                    height: 22,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.black12),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              palette.name,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: dark ? palette.darkText : palette.lightText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _showNotifications(BuildContext context) => showAppSheet<void>(
  context: context,
  builder: (sheet) => Consumer(
    builder: (context, ref, _) {
      final prefs = ref.watch(pushPrefsProvider).value;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetHeader(
            title: 'Notificaciones',
            icon: Icons.notifications_outlined,
          ),
          if (prefs == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            )
          else
            for (final MapEntry(key: kind, value: label) in pushKinds.entries)
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                title: Text(label),
                value: prefs[kind] ?? true,
                onChanged: (on) async {
                  try {
                    await ref
                        .read(socialRepositoryProvider)
                        ?.setPushPref(kind, on);
                  } catch (_) {}
                  ref.invalidate(pushPrefsProvider);
                },
              ),
          const SizedBox(height: 8),
        ],
      );
    },
  ),
);
