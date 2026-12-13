import 'package:material_ui/material_ui.dart';

/// Muestra una hoja como tarjeta flotante, siempre por encima de los botones
/// de navegación de Android y con desplazamiento si no cabe en la pantalla
/// (antes, en celulares con botones, las últimas opciones quedaban ocultas).
///
/// Con [scrollable] en false el contenido maneja su propio desplazamiento
/// (por ejemplo, una lista larga) y la hoja ocupa [height] de la pantalla.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool scrollable = true,
  double height = 0.75,
}) {
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black54,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 420),
      reverseDuration: Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    ),
    builder: (sheet) => _SheetFrame(
      scrollable: scrollable,
      height: height,
      child: builder(sheet),
    ),
  );
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.child,
    required this.scrollable,
    required this.height,
  });
  final Widget child;
  final bool scrollable;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final media = MediaQuery.of(context);
    final maxH = media.size.height * 0.88;
    final card = Material(
      color: scheme.surfaceContainerLow,
      surfaceTintColor: scheme.primary,
      elevation: 8,
      shadowColor: Colors.black45,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              scheme.primary.withValues(alpha: 0.10),
              scheme.surfaceContainerLow,
            ],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            if (scrollable)
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(0, 8, 0, 16),
                  child: child,
                ),
              )
            else
              SizedBox(
                height: media.size.height * height,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: child,
                ),
              ),
          ],
        ),
      ),
    );
    return Padding(
      // Sube con el teclado y deja aire a los lados y abajo.
      padding: EdgeInsets.fromLTRB(10, 0, 10, 10 + media.viewInsets.bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: maxH),
          child: card,
        ),
      ),
    );
  }
}

/// Encabezado de hoja: ícono en un círculo del color de la paleta, título
/// grande y botón redondo para cerrar.
class SheetHeader extends StatelessWidget {
  const SheetHeader({
    super.key,
    required this.title,
    this.icon,
    this.leading,
    this.subtitle,
    this.onClose,
  });

  final String title;
  final IconData? icon;

  /// Reemplaza al ícono (por ejemplo, la portada de una canción).
  final Widget? leading;
  final String? subtitle;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
      child: Row(
        children: [
          leading ??
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [scheme.primary, scheme.tertiary],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Icon(icon ?? Icons.music_note, color: scheme.onPrimary),
              ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          IconButton.filledTonal(
            tooltip: 'Cerrar',
            icon: const Icon(Icons.close_rounded),
            onPressed: onClose ?? () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }
}

/// Opción grande de una hoja: ícono en un círculo de color suave y texto.
class SheetAction extends StatelessWidget {
  const SheetAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.highlighted = false,
    this.index = 0,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback? onTap;

  /// Pinta el ícono con el color principal (p. ej. ya está en Favoritos).
  final bool highlighted;

  /// Posición en la hoja, para que las opciones aparezcan escalonadas.
  final int index;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StaggeredIn(
      index: index,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: highlighted
                          ? scheme.primary
                          : scheme.secondaryContainer,
                    ),
                    child: Icon(
                      icon,
                      size: 22,
                      color: highlighted
                          ? scheme.onPrimary
                          : scheme.onSecondaryContainer,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Aparece deslizándose hacia arriba con un pequeño retraso según [index].
class StaggeredIn extends StatelessWidget {
  const StaggeredIn({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final delay = 40.0 * index.clamp(0, 12);
    const run = 280.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: (delay + run).round()),
      curve: Interval(delay / (delay + run), 1, curve: Curves.easeOutCubic),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 16 * (1 - t)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
