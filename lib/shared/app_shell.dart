import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'glass.dart';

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
  });

  final StatefulNavigationShell navigationShell;
  final List<ShellDestination> destinations;
  final Widget? overlay;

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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final glass = GlassTheme.of(context).enabled;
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
                onDestinationSelected: (i) {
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
                },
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

/// En Cristal la barra es una cápsula de vidrio flotante.
class _NavFrame extends StatelessWidget {
  const _NavFrame({required this.glass, required this.child});
  final bool glass;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(32);
    if (!glass) return ClipRRect(borderRadius: radius, child: child);
    return GlassSurface(
      borderRadius: radius,
      opacity: 0.5,
      backdropKey: bottomBarBackdrop,
      child: child,
    );
  }
}

/// Botones de la esquina superior: cambiar de sección y abrir Ajustes.
class TopActions extends StatelessWidget {
  const TopActions({super.key, required this.inMusic});
  final bool inMusic;

  @override
  Widget build(BuildContext context) {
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
