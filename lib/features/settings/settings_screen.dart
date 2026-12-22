import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/tv.dart';
import '../../core/app_icon.dart';
import '../../core/config.dart';
import '../../core/messenger.dart';
import '../../core/push.dart';
import '../../core/theme/app_themes.dart';
import '../../core/theme/appearance_controller.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/updater.dart';
import '../../shared/app_sheet.dart';
import '../../shared/glass.dart';
import '../../shared/layout.dart';
import '../auth/auth_providers.dart';
import '../music/data/download_repository.dart';
import '../music/karaoke/karaoke_controller.dart';
import '../social/data/notifications.dart';
import '../social/data/now_playing.dart';
import '../social/data/social_models.dart';
import '../social/data/social_providers.dart';
import '../social/presentation/social_widgets.dart' show UserAvatar;
import 'storage_screen.dart';
import 'update_sheet.dart';

/// Opciones de Ajustes que se abren en un panel (ventana en el celular,
/// panel derecho en la tablet).
enum _Panel {
  tema('Tema y apariencia', Icons.auto_awesome_rounded),
  color('Color', Icons.palette_rounded),
  icono('Ícono de la app', Icons.apps_rounded),
  notificaciones('Notificaciones', Icons.notifications_rounded);

  const _Panel(this.title, this.icon);
  final String title;
  final IconData icon;
}

/// Ajustes: tu perfil arriba y luego Personaliza, Tu cuenta y En este
/// celular, con íconos de color. En pantallas anchas, lista a la izquierda
/// y la opción elegida a la derecha.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  /// Opción abierta en el panel derecho (solo tablet).
  _Panel _selected = _Panel.tema;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final wide = isTablet(context);
        void open(_Panel panel) => wide
            ? setState(() => _selected = panel)
            : _showPanel(context, panel);
        final list = _SettingsList(
          onOpen: open,
          selected: wide ? _selected : null,
        );
        if (!wide) {
          return Scaffold(
            appBar: AppBar(title: const Text('Ajustes')),
            body: list,
          );
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Ajustes')),
          body: SafeArea(
            top: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: box.maxWidth < 1000 ? 320 : 380, child: list),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 20, 20),
                    child: AppCard(
                      radius: 28,
                      child: SizedBox.expand(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(12, 24, 12, 24),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            child: KeyedSubtree(
                              key: ValueKey(_selected),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      0,
                                      12,
                                      16,
                                    ),
                                    child: Text(
                                      _selected.title,
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                  ),
                                  _panelBody(_selected, wide: true),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// La lista de Ajustes (todo el celular, o el panel izquierdo).
class _SettingsList extends ConsumerWidget {
  const _SettingsList({required this.onOpen, this.selected});
  final void Function(_Panel) onOpen;

  /// Opción abierta a la derecha (tablet); null en el celular.
  final _Panel? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(appearanceProvider);
    final palette = look.neonOn
        ? ref.watch(neonPaletteProvider)
        : ref.watch(themeControllerProvider);
    final user = AppConfig.hasSupabase ? ref.watch(currentUserProvider) : null;
    final social = ref.watch(socialRepositoryProvider) != null;
    final version = ref.watch(installedVersionProvider).value;
    final icon = appIconById(ref.watch(appIconProvider));
    final wide = selected != null;

    final modeName = switch (look.mode) {
      ThemeMode.system => 'Sistema',
      ThemeMode.light => 'Claro',
      ThemeMode.dark => 'Oscuro',
    };
    final styleName = !look.glass
        ? 'Clásico'
        : look.neonOn
        ? 'Neón'
        : 'Cristal';
    // Un resumen: estilo y modo (Neón siempre es oscuro).
    final themeName = [
      styleName,
      if (!look.neonOn) modeName,
      if (look.pureBlack && look.effectiveMode != ThemeMode.light) 'Negro puro',
    ].join(' · ');

    _SettingsRow row(
      _Panel panel,
      Color color,
      String subtitle, {
      Widget? trailing,
    }) => _SettingsRow(
      key: ValueKey('ajustes-${panel.name}'),
      icon: panel.icon,
      color: color,
      title: panel.title,
      subtitle: subtitle,
      selected: selected == panel,
      trailing: trailing,
      onTap: () => onOpen(panel),
    );

    final personalize = wide
        ? _Group(
            children: [
              row(_Panel.tema, const Color(0xFF8B5CF6), themeName),
              row(_Panel.color, palette.accent, palette.name),
              if (AppIconController.supported)
                row(_Panel.icono, const Color(0xFF0EA5E9), icon.name),
            ],
          )
        : Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: _PreviewTile(
                      key: const ValueKey('ajustes-tema'),
                      title: 'Tema y apariencia',
                      subtitle: themeName,
                      preview: _ThemePreview(
                        glass: look.glass,
                        neon: look.neonOn,
                        mode: look.effectiveMode,
                      ),
                      onTap: () => onOpen(_Panel.tema),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: _PreviewTile(
                      key: const ValueKey('ajustes-color'),
                      title: 'Color',
                      subtitle: palette.name,
                      preview: _ColorPreview(
                        current: palette,
                        options: look.neonOn ? neonPalettes : appPalettes,
                      ),
                      onTap: () => onOpen(_Panel.color),
                    ),
                  ),
                ],
              ),
              if (AppIconController.supported) ...[
                const SizedBox(height: 10),
                _Group(
                  children: [
                    _SettingsRow(
                      key: const ValueKey('ajustes-icono'),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: Image.asset(icon.asset, width: 36, height: 36),
                      ),
                      title: 'Ícono de la app',
                      subtitle: icon.name,
                      onTap: () => onOpen(_Panel.icono),
                    ),
                  ],
                ),
              ],
            ],
          );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        if (social) ...[const _ProfileCard(), const SizedBox(height: 4)],
        const _Label('Personaliza'),
        personalize,
        if (social) ...[
          const _Label('Tu cuenta'),
          _Group(
            children: [
              row(
                _Panel.notificaciones,
                const Color(0xFFF43F5E),
                'Mensajes y actividad',
              ),
              _SettingsRow(
                icon: Icons.graphic_eq_rounded,
                color: const Color(0xFF8B5CF6),
                title: 'Escuchando ahora',
                subtitle: 'Tus seguidores ven qué suena',
                trailing: Switch(
                  value: ref.watch(shareNowPlayingProvider),
                  onChanged: ref.read(shareNowPlayingProvider.notifier).set,
                ),
                onTap: () => ref
                    .read(shareNowPlayingProvider.notifier)
                    .set(!ref.read(shareNowPlayingProvider)),
              ),
            ],
          ),
        ],
        if (ref.watch(downloadsSupportedProvider) || updatesSupported) ...[
          _Label(wide ? 'En este dispositivo' : 'En este celular'),
          _Group(
            children: [
              if (ref.watch(downloadsSupportedProvider)) const _StorageRow(),
              if (updatesSupported)
                _SettingsRow(
                  key: const ValueKey('ajustes-actualizaciones'),
                  icon: Icons.system_update_rounded,
                  color: const Color(0xFF22C55E),
                  title: 'Actualizaciones',
                  subtitle: version ?? 'Buscar una versión nueva',
                  trailing: const _Pill('Buscar'),
                  onTap: () => checkForUpdates(context),
                ),
            ],
          ),
        ],
        const SizedBox(height: 20),
        Center(
          child: Text(
            ['Veyra', ?version].join(' · '),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        if (user != null)
          Center(
            child: TextButton(
              onPressed: () async {
                // Este celular deja de recibir avisos de esta cuenta.
                await forgetPushToken(ref.read(socialRepositoryProvider));
                await ref.read(supabaseProvider).auth.signOut();
              },
              child: const Text('Cerrar sesión'),
            ),
          ),
      ],
    );
  }
}

/// Tu perfil arriba de Ajustes: foto, nombre y @usuario; abre tu perfil.
class _ProfileCard extends ConsumerWidget {
  const _ProfileCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(myProfileProvider).value;
    final sharing = ref.watch(shareNowPlayingProvider);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return AppCard(
      key: const ValueKey('ajustes-perfil'),
      padding: const EdgeInsets.all(14),
      onTap: () => context.go('/social/perfil'),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: scheme.primary, width: 2),
            ),
            child: profile == null
                ? CircleAvatar(
                    radius: 26,
                    backgroundColor: scheme.primaryContainer,
                    child: const Icon(Icons.person_rounded),
                  )
                : UserAvatar(profile, radius: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profile?.displayName ?? profile?.username ?? 'Tu perfil',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  profile == null
                      ? 'Ver mi perfil'
                      : '@${profile.username} · Ver mi perfil',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (sharing)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      children: [
                        Icon(
                          Icons.graphic_eq_rounded,
                          size: 14,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Compartiendo lo que escuchas',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.labelSmall?.copyWith(
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

/// Título de un bloque ("PERSONALIZA").
class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 20, 6, 8),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          letterSpacing: 1,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Bloque de filas en una tarjeta, con líneas finas entre ellas.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final line = Theme.of(context).colorScheme.outlineVariant
        .withValues(alpha: 0.4);
    return AppCard(
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: line),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Fila de Ajustes: ícono en un cuadrado de color, título y detalle.
class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    super.key,
    required this.title,
    this.icon,
    this.color,
    this.leading,
    this.subtitle,
    this.trailing,
    this.selected = false,
    this.onTap,
    this.below,
  });

  final String title;
  final IconData? icon;
  final Color? color;
  final Widget? leading;
  final String? subtitle;
  final Widget? trailing;
  final bool selected;
  final VoidCallback? onTap;

  /// Algo debajo del detalle (la barra de Almacenamiento).
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final c = color ?? scheme.primary;
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.14)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(
            children: [
              leading ??
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color.lerp(c, Colors.white, 0.2)!, c],
                      ),
                    ),
                    child: Icon(icon, color: Colors.white, size: 20),
                  ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: text.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: selected ? scheme.primary : null,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ?below,
                  ],
                ),
              ),
              trailing ??
                  Icon(
                    Icons.chevron_right_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Etiqueta pequeña a la derecha de una fila ("Buscar").
class _Pill extends StatelessWidget {
  const _Pill(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: scheme.primary,
        ),
      ),
    );
  }
}

/// Almacenamiento con lo que ocupa y una barrita por partes.
class _StorageRow extends ConsumerWidget {
  const _StorageRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(storageUsageProvider).value;
    final scheme = Theme.of(context).colorScheme;
    Widget? bar;
    if (usage != null && usage.total > 0) {
      final parts = [
        (usage.downloads, const Color(0xFF38BDF8)),
        (usage.karaoke, const Color(0xFFA78BFA)),
        (usage.cache, const Color(0xFFF59E0B)),
        (usage.other, scheme.outline),
      ];
      bar = Padding(
        padding: const EdgeInsets.only(top: 8, right: 24),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: SizedBox(
            height: 6,
            child: Row(
              children: [
                for (final (bytes, color) in parts)
                  if (bytes > 0)
                    Expanded(
                      flex: (bytes * 1000 ~/ usage.total).clamp(1, 1000),
                      child: ColoredBox(color: color),
                    ),
              ],
            ),
          ),
        ),
      );
    }
    return _SettingsRow(
      key: const ValueKey('ajustes-almacenamiento'),
      icon: Icons.storage_rounded,
      color: const Color(0xFF0EA5E9),
      title: 'Almacenamiento',
      subtitle: usage != null
          ? '${formatBytes(usage.total)} en uso'
          : KaraokeController.supported
          ? 'Descargas, karaoke y caché'
          : 'Descargas y caché',
      below: bar,
      onTap: () => context.push('/ajustes/almacenamiento'),
    );
  }
}

/// Tarjeta de Personaliza (celular): vista previa, título y lo elegido.
class _PreviewTile extends StatelessWidget {
  const _PreviewTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.preview,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final Widget preview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AppCard(
      onTap: onTap,
      radius: 20,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1.45,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: preview,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Mini pantalla con una barra de abajo: sólida, de vidrio o neón, clara u
/// oscura según lo elegido.
class _ThemePreview extends StatelessWidget {
  const _ThemePreview({
    required this.glass,
    required this.neon,
    required this.mode,
  });
  final bool glass;
  final bool neon;
  final ThemeMode mode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rim = neon ? scheme.primary : Colors.white.withValues(alpha: 0.5);
    Widget screen({required bool dark}) {
      final bg = dark ? const Color(0xFF111018) : const Color(0xFFF1EEF8);
      return DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          gradient: glass
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: neon
                      ? [scheme.primary.withValues(alpha: 0.45), bg, bg]
                      : [scheme.primary.withValues(alpha: 0.7), bg],
                )
              : null,
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            height: 16,
            margin: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: glass
                  ? Colors.white.withValues(alpha: dark ? 0.12 : 0.3)
                  : (dark ? const Color(0xFF26232F) : const Color(0xFFDCD6EA)),
              border: glass ? Border.all(color: rim) : null,
              boxShadow: neon
                  ? [
                      BoxShadow(
                        color: scheme.primary.withValues(alpha: 0.6),
                        blurRadius: 8,
                      ),
                    ]
                  : null,
            ),
          ),
        ),
      );
    }

    if (mode == ThemeMode.system) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: screen(dark: false)),
          Expanded(child: screen(dark: true)),
        ],
      );
    }
    return screen(dark: mode == ThemeMode.dark);
  }
}

/// Círculos con los colores de las paletas; el elegido, marcado.
class _ColorPreview extends StatelessWidget {
  const _ColorPreview({required this.current, required this.options});
  final AppPalette current;
  final List<AppPalette> options;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = [
      current,
      ...options.where((p) => p.id != current.id),
    ].take(6).toList();
    return ColoredBox(
      color: scheme.onSurface.withValues(alpha: 0.05),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: GridView.count(
          crossAxisCount: 3,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final p in shown)
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: p.accentFor(Theme.of(context).brightness),
                  border: p.id == current.id
                      ? Border.all(color: scheme.onSurface, width: 2)
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Abre una opción en una ventana flotante (celular).
void _showPanel(BuildContext context, _Panel panel) => showAppSheet<void>(
  context: context,
  builder: (sheet) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SheetHeader(title: panel.title, icon: panel.icon),
      _panelBody(panel, wide: false),
      const SizedBox(height: 8),
    ],
  ),
);

/// Lo de adentro de cada opción (igual en la ventana y en el panel).
Widget _panelBody(_Panel panel, {required bool wide}) => switch (panel) {
  _Panel.tema => _ThemePanel(wide: wide),
  _Panel.color => const _ColorPanel(),
  _Panel.icono => _IconPanel(wide: wide),
  _Panel.notificaciones => const _NotificationsPanel(),
};

/// Tema y apariencia en una sola ventana: estilo (Clásico, Cristal o Neón),
/// modo (Sistema, Claro u Oscuro) y opciones.
class _ThemePanel extends ConsumerWidget {
  const _ThemePanel({required this.wide});
  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(appearanceProvider);
    final appearance = ref.read(appearanceProvider.notifier);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    Widget label(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Text(
        t.toUpperCase(),
        style: text.labelMedium?.copyWith(
          letterSpacing: 1.2,
          fontWeight: FontWeight.w700,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );

    Widget style(
      String key,
      String name, {
      required bool glass,
      bool neon = false,
    }) => Expanded(
      child: _StyleTile(
        key: ValueKey('estilo-$key'),
        label: name,
        glass: glass,
        neon: neon ? ref.watch(neonPaletteProvider).accent : null,
        selected: look.glass == glass && look.neonOn == neon,
        tall: wide,
        onTap: () => appearance.setStyle(glass: glass, neon: neon),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        label('Estilo'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Row(
              children: [
                style('clasico', 'Clásico', glass: false),
                const SizedBox(width: 10),
                style('cristal', 'Cristal', glass: true),
                const SizedBox(width: 10),
                style('neon', 'Neón', glass: true, neon: true),
              ],
            ),
          ),
        ),
        label('Modo'),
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
            selected: {look.effectiveMode},
            onSelectionChanged: look.neonOn
                ? null
                : (v) => appearance.setMode(v.first),
          ),
        ),
        if (look.neonOn)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Text(
              'Neón siempre es oscuro: el brillo no se ve sobre fondo claro.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        label('Opciones'),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: const Text('Negro puro (OLED)'),
          subtitle: const Text(
            'En modo oscuro, el fondo es totalmente negro para ahorrar batería.',
          ),
          value: look.pureBlack,
          onChanged: appearance.setPureBlack,
        ),
        // En la TV ya va siempre sin desenfoques.
        if (look.glass && !isTv)
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            title: const Text('Reducir transparencia'),
            subtitle: const Text(
              'Cambia el vidrio por un color sólido. Úsalo si la app va '
              'lenta.',
            ),
            value: look.reduceTransparency,
            onChanged: appearance.setReduceTransparency,
          ),
      ],
    );
  }
}

/// Vista previa de un estilo: una mini pantalla con una tarjeta y una
/// barra inferior, sólida (Clásico) o de vidrio (Cristal).
class _StyleTile extends StatelessWidget {
  const _StyleTile({
    super.key,
    required this.label,
    required this.glass,
    required this.selected,
    required this.onTap,
    this.tall = false,
    this.neon,
  });

  final String label;
  final bool glass;

  /// Color neón de la vista previa de Neón (null en Clásico y Cristal).
  final Color? neon;
  final bool selected;
  final VoidCallback onTap;

  /// Más alta (panel de la tablet).
  final bool tall;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final neon = this.neon;
    final rim = neon ?? Colors.white.withValues(alpha: 0.5);
    BoxDecoration piece(double radius) => BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      // Opaco: el brillo se ve solo alrededor, no a través.
      color: neon != null
          ? const Color(0xFF0B0D14)
          : glass
          ? Colors.white.withValues(alpha: 0.22)
          : scheme.surfaceContainerHighest,
      border: glass ? Border.all(color: rim) : null,
      boxShadow: neon != null
          ? [BoxShadow(color: neon.withValues(alpha: 0.55), blurRadius: 8)]
          : null,
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Column(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: tall ? 260 : 150,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected ? scheme.primary : scheme.outlineVariant,
                width: selected ? 3 : 1,
              ),
              color: glass ? null : scheme.surface,
              gradient: neon != null
                  ? RadialGradient(
                      center: const Alignment(-0.9, -0.9),
                      radius: 1.3,
                      colors: [
                        neon.withValues(alpha: 0.45),
                        const Color(0xFF07060C),
                      ],
                    )
                  : glass
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        scheme.primary.withValues(alpha: 0.55),
                        scheme.surface,
                        scheme.tertiary.withValues(alpha: 0.45),
                      ],
                    )
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: glass
                        ? BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.22),
                            border: Border.all(color: rim),
                          )
                        : BoxDecoration(
                            shape: BoxShape.circle,
                            color: scheme.secondaryContainer,
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(child: Container(decoration: piece(glass ? 14 : 10))),
                const SizedBox(height: 8),
                Container(height: 24, decoration: piece(12)),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _ColorPanel extends ConsumerWidget {
  const _ColorPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Con Neón se eligen los 6 colores neón (aparte del color normal).
    final neon = ref.watch(appearanceProvider).neonOn;
    final current = neon
        ? ref.watch(neonPaletteProvider)
        : ref.watch(themeControllerProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        alignment: WrapAlignment.center,
        children: [
          for (final p in neon ? neonPalettes : appPalettes)
            _PaletteTile(
              key: ValueKey('color-${p.id}'),
              palette: p,
              selected: p.id == current.id,
              onTap: () => neon
                  ? ref.read(neonPaletteProvider.notifier).select(p)
                  : ref.read(themeControllerProvider.notifier).select(p),
            ),
        ],
      ),
    );
  }
}

/// Ícono de la app: los 12 en una cuadrícula (planos y neón).
class _IconPanel extends ConsumerWidget {
  const _IconPanel({required this.wide});
  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(appIconProvider);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    Future<void> pick(AppIconOption icon) async {
      try {
        await ref.read(appIconProvider.notifier).select(icon.id);
        if (AppIconController.changesLater) {
          showAppMessage('El ícono cambiará cuando salgas de la app');
        }
      } catch (_) {
        showAppMessage('No se pudo cambiar el ícono');
      }
    }

    Widget grid(bool neon) => GridView.count(
      crossAxisCount: wide ? 6 : 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.78,
      children: [
        for (final icon in appIcons.where((i) => i.neon == neon))
          InkWell(
            key: ValueKey('icono-${icon.id}'),
            borderRadius: BorderRadius.circular(18),
            onTap: () => pick(icon),
            child: Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: icon.id == current
                          ? scheme.primary
                          : Colors.transparent,
                      width: 3,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(17),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Image.asset(icon.asset, fit: BoxFit.cover),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  icon.name,
                  maxLines: 1,
                  style: text.labelMedium?.copyWith(
                    fontWeight: icon.id == current
                        ? FontWeight.w800
                        : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
      ],
    );

    Widget label(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 8),
      child: Text(
        t.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          letterSpacing: 1,
          fontWeight: FontWeight.w700,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        label('Planos'),
        grid(false),
        const SizedBox(height: 12),
        label('Neón'),
        grid(true),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
          child: Text(
            AppIconController.changesLater
                ? 'En Android el ícono cambia al salir de la app (si no '
                      'suena música) y puede tardar unos segundos.'
                : 'iOS te avisará que cambiaste el ícono.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

class _NotificationsPanel extends ConsumerWidget {
  const _NotificationsPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(pushPrefsProvider).value;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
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
      ],
    );
  }
}

class _PaletteTile extends StatelessWidget {
  const _PaletteTile({
    super.key,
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
