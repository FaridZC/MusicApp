import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class ShellDestination {
  const ShellDestination(
    this.icon,
    this.selectedIcon,
    this.label, {
    this.wrapIcon,
  });
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  /// Para agregar algo al ícono (p. ej. el globito de no leídos).
  final Widget Function(Widget icon)? wrapIcon;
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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      extendBody: true,
      body: navigationShell,
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?overlay,
            ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: NavigationBar(
                height: 68,
                backgroundColor: scheme.surfaceContainer.withValues(
                  alpha: 0.95,
                ),
                selectedIndex: navigationShell.currentIndex,
                onDestinationSelected: (i) => navigationShell.goBranch(
                  i,
                  initialLocation: i == navigationShell.currentIndex,
                ),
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

/// Botones de la esquina superior: cambiar de sección y abrir Ajustes.
class TopActions extends StatelessWidget {
  const TopActions({super.key, required this.inMusic});
  final bool inMusic;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filledTonal(
          tooltip: inMusic ? 'Ir a Social' : 'Ir a Música',
          icon: Icon(inMusic ? Icons.people_alt_outlined : Icons.music_note),
          onPressed: () => context.go(inMusic ? '/social' : '/musica'),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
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
