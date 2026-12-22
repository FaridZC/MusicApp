import 'dart:math' show max;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/tv.dart';
import '../features/music/player/player_controller.dart';
import 'glass.dart';
import 'layout.dart';
import 'tv_frame.dart';

class ShellDestination {
  const ShellDestination(
    this.icon,
    this.selectedIcon,
    this.label, {
    this.wrapIcon,
    this.opens,
  });
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  /// Para agregar algo al ícono (p. ej. el globito de no leídos).
  final Widget Function(Widget icon)? wrapIcon;

  /// Si no es una pestaña sino un botón que abre otra pantalla encima
  /// (p. ej. "Crear" abre el editor a pantalla completa).
  final String? opens;
}

/// Marco de cada sección (Música o Social): contenido + barra inferior
/// flotante tipo "píldora". [overlay] se muestra encima de la barra
/// (por ejemplo, el mini reproductor).
class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.navigationShell,
    required this.destinations,
    this.overlay,
    this.inMusic = true,
    this.sidebarExtra,
  });

  final StatefulNavigationShell navigationShell;
  final List<ShellDestination> destinations;
  final Widget? overlay;

  /// Sección actual (para el botón "Ir a Social / Ir a Música" de la barra
  /// lateral de la tablet).
  final bool inMusic;

  /// Algo más en la barra lateral ancha de la tablet (p. ej. tus listas).
  final Widget? sidebarExtra;

  /// Los botones que abren otra pantalla no cuentan como pestaña.
  int _branchOf(int destination) =>
      destinations.take(destination).where((d) => d.opens == null).length;

  int _destinationOf(int branch) {
    var seen = 0;
    for (var i = 0; i < destinations.length; i++) {
      if (destinations[i].opens != null) continue;
      if (seen == branch) return i;
      seen++;
    }
    return 0;
  }

  void _select(BuildContext context, int i) {
    final opens = destinations[i].opens;
    if (opens != null) {
      context.push(opens);
      return;
    }
    final branch = _branchOf(i);
    navigationShell.goBranch(
      branch,
      initialLocation: branch == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final glass = GlassTheme.of(context).enabled;
    if (isTablet(context)) {
      // iPad o tablet: barra lateral a la izquierda en vez de la de abajo.
      final width = tabletSidebarWidth(MediaQuery.sizeOf(context).width);
      final sidebar = _Sidebar(
        width: width,
        destinations: destinations,
        selected: _destinationOf(navigationShell.currentIndex),
        onSelect: (i) => _select(context, i),
        inMusic: inMusic,
        extra: sidebarExtra,
      );
      final content = MediaQuery.removePadding(
        context: context,
        removeLeft: true,
        child: navigationShell,
      );
      return Scaffold(
        // El teclado lo acomoda cada pantalla (su propio Scaffold). Si este
        // también se achicara, el espacio del teclado se restaría dos veces y
        // en la tablet acostada Buscar quedaría vacío.
        resizeToAvoidBottomInset: false,
        body: isTv
            ? TvShell(
                sidebar: sidebar,
                navigator: () => navigationShell
                    .route
                    .branches[navigationShell.currentIndex]
                    .navigatorKey
                    .currentState,
                content: Consumer(
                  child: content,
                  builder: (context, ref, child) => Padding(
                    // Margen también a la derecha y, si suena algo, abajo: el
                    // mini reproductor no tapa lo seleccionado.
                    padding: EdgeInsets.only(
                      right: MediaQuery.paddingOf(context).right,
                      bottom:
                          ref.watch(
                            playerProvider.select((s) => s.current != null),
                          )
                          ? 92
                          : 0,
                    ),
                    child: child,
                  ),
                ),
              )
            : Row(
                children: [
                  sidebar,
                  Expanded(child: content),
                ],
              ),
      );
    }
    return Scaffold(
      extendBody: true,
      body: navigationShell,
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?overlay,
            _NavFrame(
              glass: glass,
              child: NavigationBar(
                height: 68,
                backgroundColor: glass
                    ? Colors.transparent
                    : scheme.surfaceContainer.withValues(alpha: 0.95),
                selectedIndex: _destinationOf(navigationShell.currentIndex),
                onDestinationSelected: (i) => _select(context, i),
                destinations: [
                  for (final d in destinations)
                    NavigationDestination(
                      icon: d.wrapIcon?.call(Icon(d.icon)) ?? Icon(d.icon),
                      selectedIcon:
                          d.wrapIcon?.call(Icon(d.selectedIcon)) ??
                          Icon(d.selectedIcon),
                      label: d.label,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Barra lateral de la tablet: logo, pestañas, cambiar de sección, lo que
/// agregue la sección (tus listas) y Ajustes abajo. Angosta (de pie): solo
/// íconos con el nombre chico debajo.
class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    required this.width,
    required this.destinations,
    required this.selected,
    required this.onSelect,
    required this.inMusic,
    this.extra,
  });

  final double width;
  final List<ShellDestination> destinations;
  final int selected;
  final ValueChanged<int> onSelect;
  final bool inMusic;
  final Widget? extra;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final glass = GlassTheme.of(context).enabled;
    final compact = width < 200;
    final padding = MediaQuery.paddingOf(context);

    Widget item({
      required Widget icon,
      required String label,
      required VoidCallback onTap,
      bool on = false,
      String? tooltip,
    }) {
      final color = on ? scheme.primary : scheme.onSurface;
      final bg = on
          ? scheme.primary.withValues(alpha: 0.16)
          : Colors.transparent;
      final child = compact
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 56,
                    height: 32,
                    // Centrado: con el globito de no leídos (Mensajes) el
                    // ícono no se corre a la izquierda.
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: IconTheme.merge(
                      data: IconThemeData(color: color),
                      child: icon,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: color,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            )
          : AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  IconTheme.merge(
                    data: IconThemeData(color: color, size: 22),
                    child: icon,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        color: color,
                        fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            );
      return Tooltip(
        message: tooltip ?? label,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: child,
        ),
      );
    }

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(compact ? 0 : 10, 6, 0, 18),
          child: Row(
            mainAxisAlignment: compact
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Image.asset(
                  'assets/app_icons/violeta.png',
                  width: 32,
                  height: 32,
                ),
              ),
              if (!compact) ...[
                const SizedBox(width: 10),
                const Text(
                  'Veyra',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
              ],
            ],
          ),
        ),
        for (var i = 0; i < destinations.length; i++)
          item(
            icon:
                destinations[i].wrapIcon?.call(
                  Icon(
                    i == selected
                        ? destinations[i].selectedIcon
                        : destinations[i].icon,
                  ),
                ) ??
                Icon(
                  i == selected
                      ? destinations[i].selectedIcon
                      : destinations[i].icon,
                ),
            label: destinations[i].label,
            on: i == selected,
            onTap: () => onSelect(i),
          ),
        const SizedBox(height: 8),
        Divider(color: scheme.outlineVariant.withValues(alpha: 0.4)),
        const SizedBox(height: 8),
        if (!isTv)
          item(
            icon: Icon(inMusic ? Icons.people_alt_outlined : Icons.music_note),
            label: inMusic ? 'Social' : 'Música',
            tooltip: inMusic ? 'Ir a Social' : 'Ir a Música',
            onTap: () => context.go(inMusic ? '/social' : '/musica'),
          )
        // TV: llegar al mini reproductor con las flechas es largo; desde
        // aquí se abre el reproductor completo.
        else if (ref.watch(playerProvider.select((s) => s.current != null)))
          item(
            icon: const Icon(Icons.graphic_eq_rounded),
            label: 'Sonando',
            tooltip: 'Abrir el reproductor',
            onTap: ref.read(playerProvider.notifier).expand,
          ),
        if (!compact && extra != null)
          Expanded(child: extra!)
        else
          const Spacer(),
        item(
          icon: const Icon(Icons.settings_outlined),
          label: 'Ajustes',
          onTap: () => context.push('/ajustes'),
        ),
      ],
    );

    final inner = Padding(
      padding: EdgeInsets.fromLTRB(compact ? 6 : 12, 16, compact ? 6 : 12, 16),
      child: content,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        12 + padding.left,
        max(padding.top, 12),
        4,
        max(padding.bottom, 12),
      ),
      child: SizedBox(
        width: width - 16,
        child: glass
            ? GlassSurface(
                borderRadius: BorderRadius.circular(28),
                opacity: 0.5,
                child: inner,
              )
            : Material(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(28),
                child: inner,
              ),
      ),
    );
  }
}

/// En Cristal la barra es una cápsula de vidrio flotante.
class _NavFrame extends StatelessWidget {
  const _NavFrame({required this.glass, required this.child});
  final bool glass;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(32);
    if (!glass) return ClipRRect(borderRadius: radius, child: child);
    return GlassSurface(borderRadius: radius, opacity: 0.5, child: child);
  }
}

/// Botones de la esquina superior: cambiar de sección y abrir Ajustes.
class TopActions extends StatelessWidget {
  const TopActions({super.key, required this.inMusic});
  final bool inMusic;

  @override
  Widget build(BuildContext context) {
    // En la TV, Ajustes está en la barra lateral y no hay Social.
    if (isTv) return const SizedBox(width: 12);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassIconButton(
          tonal: true,
          tooltip: inMusic ? 'Ir a Social' : 'Ir a Música',
          icon: Icon(inMusic ? Icons.people_alt_outlined : Icons.music_note),
          onPressed: () => context.go(inMusic ? '/social' : '/musica'),
        ),
        const SizedBox(width: 8),
        GlassIconButton(
          tonal: true,
          tooltip: 'Ajustes',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => context.push('/ajustes'),
        ),
        const SizedBox(width: 12),
      ],
    );
  }
}

/// Pantalla provisional para lo que llega en pasos siguientes.
class ComingSoon extends StatelessWidget {
  const ComingSoon({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
