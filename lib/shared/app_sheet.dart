import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'glass.dart';

/// true mientras el reproductor está abierto a pantalla completa: las
/// ventanas que se abren ahí son de vidrio y desenfocan lo de atrás.
final frostedSheets = ValueNotifier<bool>(false);

/// Muestra una "hoja" como ventana flotante centrada en la pantalla, por
/// encima de todo (barra inferior, mini reproductor y botones de Android),
/// así siempre se pueden tocar todas las opciones. Si no cabe, se desplaza.
///
/// Con [scrollable] en false el contenido maneja su propio desplazamiento
/// (por ejemplo, una lista larga) y la ventana ocupa [height] de la pantalla.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool scrollable = true,
  double height = 0.75,
}) {
  final frosted = frostedSheets.value;
  return showGeneralDialog<T>(
    context: context,
    // El navegador raíz queda encima de la barra inferior y del reproductor.
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: 'Cerrar',
    barrierColor: frosted
        ? Colors.black12
        : GlassTheme.of(context).enabled
        ? Colors.black26
        : Colors.black54,
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (sheet, _, _) => _SheetFrame(
      scrollable: scrollable,
      height: height,
      frosted: frosted,
      child: Builder(builder: builder),
    ),
    transitionBuilder: (context, animation, _, child) {
      final scale = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeInCubic,
      );
      final sheet = FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.88, end: 1).animate(scale),
          child: child,
        ),
      );
      // Se lee aquí (no al abrir) para que "Reducir transparencia" quite el
      // desenfoque en el acto.
      if (GlassTheme.of(context).reduceTransparency) return sheet;
      // Lo de atrás se desenfoca (crece con la apertura), en Cristal y en
      // Clásico; con el reproductor abierto, un poco menos.
      return Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: animation,
                builder: (context, _) {
                  final s = (frosted ? 6 : 8) * animation.value;
                  return BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: s, sigmaY: s),
                    child: const SizedBox.expand(),
                  );
                },
              ),
            ),
          ),
          sheet,
        ],
      );
    },
  );
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.child,
    required this.scrollable,
    required this.height,
    this.frosted = false,
  });
  final Widget child;
  final bool scrollable;
  final double height;
  final bool frosted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final media = MediaQuery.of(context);
    final free =
        media.size.height -
        media.padding.vertical -
        media.viewInsets.bottom -
        32;
    final content = scrollable
        ? SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(0, 16, 0, 12),
            child: child,
          )
        : SizedBox(
            height: (media.size.height * height).clamp(0, free),
            child: Padding(
              padding: const EdgeInsets.only(top: 16),
              child: child,
            ),
          );
    // En Cristal la ventana es de vidrio (un poco más tapada, para leer bien).
    final card = frosted
        ? GlassSurface(
            borderRadius: BorderRadius.circular(32),
            opacity: 0.38,
            sigma: 30,
            always: true,
            neutral: true,
            child: Material(type: MaterialType.transparency, child: content),
          )
        : GlassTheme.of(context).enabled
        ? GlassSurface(
            borderRadius: BorderRadius.circular(32),
            opacity: 0.72,
            sigma: 30,
            child: Material(type: MaterialType.transparency, child: content),
          )
        : Material(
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
              child: content,
            ),
          );
    return SafeArea(
      child: Padding(
        // Sube con el teclado y deja aire alrededor.
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + media.viewInsets.bottom),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 520,
              maxHeight: free.clamp(120, double.infinity),
            ),
            child: card,
          ),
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
          GlassIconButton(
            tonal: true,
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
    final glass = GlassTheme.of(context).enabled;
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
                          : glass
                          ? scheme.secondaryContainer.withValues(alpha: 0.55)
                          : scheme.secondaryContainer,
                      border: glass && !highlighted
                          ? Border.all(
                              color: Colors.white.withValues(alpha: 0.35),
                            )
                          : null,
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
