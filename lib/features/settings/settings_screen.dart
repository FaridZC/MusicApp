import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';
import '../../core/theme/app_themes.dart';
import '../../core/theme/appearance_controller.dart';
import '../../core/theme/theme_controller.dart';
import '../auth/auth_providers.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(themeControllerProvider);
    final look = ref.watch(appearanceProvider);
    final appearance = ref.read(appearanceProvider.notifier);
    final user = AppConfig.hasSupabase ? ref.watch(currentUserProvider) : null;

    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Apariencia', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          SegmentedButton<ThemeMode>(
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
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Negro puro (OLED)'),
            subtitle: const Text(
              'En modo oscuro, el fondo es totalmente negro para ahorrar batería.',
            ),
            value: look.pureBlack,
            onChanged: appearance.setPureBlack,
          ),
          const SizedBox(height: 24),
          Text('Color', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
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
          const SizedBox(height: 32),
          if (user != null) ...[
            Text('Cuenta', style: Theme.of(context).textTheme.titleLarge),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(user.email ?? ''),
              trailing: TextButton(
                onPressed: () => ref.read(supabaseProvider).auth.signOut(),
                child: const Text('Cerrar sesión'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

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
        width: 150,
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
