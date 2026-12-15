import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

/// Ajustes del estilo "Cristal" (tipo Liquid Glass), guardados en el tema.
/// Sin esta extensión (o con [enabled] en false) todo se ve "Clásico".
class GlassTheme extends ThemeExtension<GlassTheme> {
  const GlassTheme({
    this.enabled = false,
    this.reduceTransparency = false,
    this.pureBlack = false,
  });

  /// Estilo Cristal elegido en Ajustes > Estilo.
  final bool enabled;

  /// "Reducir transparencia": el vidrio pasa a color sólido, sin desenfoque
  /// (más liviano para celulares antiguos).
  final bool reduceTransparency;

  /// Negro puro (OLED) en modo oscuro: fondo negro total y vidrio oscuro.
  /// Lo pone `AppPalette.toTheme`; no hace falta pasarlo a mano.
  final bool pureBlack;

  /// Si hay que desenfocar lo que queda detrás.
  bool get blur => enabled && !reduceTransparency;

  static GlassTheme of(BuildContext context) =>
      Theme.of(context).extension<GlassTheme>() ?? const GlassTheme();

  @override
  GlassTheme copyWith({
    bool? enabled,
    bool? reduceTransparency,
    bool? pureBlack,
  }) => GlassTheme(
    enabled: enabled ?? this.enabled,
    reduceTransparency: reduceTransparency ?? this.reduceTransparency,
    pureBlack: pureBlack ?? this.pureBlack,
  );

  @override
  GlassTheme lerp(GlassTheme? other, double t) =>
      t < 0.5 ? this : (other ?? this);
}

/// Clave compartida por la barra inferior y el mini reproductor (ver
/// [GlassSurface.backdropKey]).
final bottomBarBackdrop = BackdropKey();

/// Una clave por pantalla: los vidrios de una misma pantalla (botones de
/// arriba, botones sueltos) comparten una sola captura de lo de atrás, y si
/// tienen el mismo desenfoque, un solo desenfoque. En celulares de gama
/// media cada captura aparte cuesta mucho en cada cuadro.
final _routeBackdrops = Expando<BackdropKey>('glass');

BackdropKey? _sharedBackdropOf(BuildContext context) {
  // Dentro de otro vidrio (p. ej. un botón en una ventana de vidrio) se usa
  // la clave nueva que ese vidrio da a lo suyo: así el botón desenfoca la
  // ventana y no lo que había antes de ella.
  final group = BackdropGroup.of(context);
  if (group != null) return group.backdropKey;
  final route = ModalRoute.of(context);
  if (route == null) return null;
  return _routeBackdrops[route] ??= BackdropKey();
}

/// Superficie de vidrio: desenfoca lo que hay detrás, lo tiñe con el color
/// de la app y le pone un borde brillante con un reflejo suave arriba.
///
/// Con "Reducir transparencia" se dibuja con un color sólido parecido.
/// [circle] la hace redonda (para botones).
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.circle = false,
    this.opacity = 0.55,
    this.sigma = 22,
    this.shadow = true,
    this.backdropKey,
  });

  /// Vidrios que no se tapan entre sí y se dibujan uno tras otro (la barra
  /// de abajo y el mini reproductor) comparten la captura de lo de atrás y
  /// un solo desenfoque, en vez de hacer cada uno el suyo.
  final BackdropKey? backdropKey;

  final Widget child;
  final BorderRadius borderRadius;
  final bool circle;

  /// Cuánto tapa el tinte (0 = vidrio transparente, 1 = sólido).
  final double opacity;
  final double sigma;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final glass = GlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final solid = !glass.blur;
    // En Negro puro el vidrio es negro translúcido (sigue el borde y el reflejo).
    final base = glass.pureBlack ? Colors.black : scheme.surfaceContainer;
    final tint = solid
        ? Color.alphaBlend(scheme.primary.withValues(alpha: 0.06), base)
        : base.withValues(alpha: opacity);
    final shape = circle ? BoxShape.circle : BoxShape.rectangle;
    final radius = circle ? null : borderRadius;

    Widget body = DecoratedBox(
      decoration: BoxDecoration(
        shape: shape,
        borderRadius: radius,
        // Reflejo: más claro arriba, se apaga hacia abajo.
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: dark ? 0.10 : 0.35),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0, 0.6],
        ),
      ),
      position: DecorationPosition.foreground,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: shape,
          borderRadius: radius,
          color: tint,
        ),
        child: child,
      ),
    );

    // Borde fino y brillante, más fuerte arriba a la izquierda.
    body = CustomPaint(
      foregroundPainter: _RimPainter(
        circle: circle,
        radius: borderRadius,
        dark: dark,
      ),
      child: body,
    );

    if (!solid) {
      body = BackdropFilter(
        backdropGroupKey: backdropKey ?? _sharedBackdropOf(context),
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        // Lo que va encima de este vidrio usa su propia captura.
        child: _InnerBackdrop(child: body),
      );
    }
    body = circle
        ? ClipOval(child: body)
        : ClipRRect(borderRadius: borderRadius, child: body);

    if (!shadow) return body;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: shape,
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.35 : 0.12),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: body,
    );
  }
}

/// Da a lo que va encima de un vidrio una clave propia y fija (no una nueva
/// en cada reconstrucción, que haría reconstruir a sus hijos).
class _InnerBackdrop extends StatefulWidget {
  const _InnerBackdrop({required this.child});
  final Widget child;

  @override
  State<_InnerBackdrop> createState() => _InnerBackdropState();
}

class _InnerBackdropState extends State<_InnerBackdrop> {
  final _key = BackdropKey();

  @override
  Widget build(BuildContext context) =>
      BackdropGroup(backdropKey: _key, child: widget.child);
}

class _RimPainter extends CustomPainter {
  const _RimPainter({
    required this.circle,
    required this.radius,
    required this.dark,
  });
  final bool circle;
  final BorderRadius radius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: dark ? 0.45 : 0.85),
          Colors.white.withValues(alpha: dark ? 0.06 : 0.25),
          Colors.white.withValues(alpha: dark ? 0.18 : 0.5),
        ],
        stops: const [0, 0.55, 1],
      ).createShader(rect);
    final inner = rect.deflate(0.6);
    if (circle) {
      canvas.drawOval(inner, paint);
    } else {
      canvas.drawRRect(radius.toRRect(inner), paint);
    }
  }

  @override
  bool shouldRepaint(_RimPainter old) =>
      old.circle != circle || old.radius != radius || old.dark != dark;
}

/// Se "hunde" un poco mientras se mantiene apretado.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.scale = 0.9});
  final Widget child;
  final double scale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  var _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 90 : 220),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

/// Botón redondo. En Cristal es un círculo de vidrio que se hunde al
/// tocarlo; en Clásico es el botón de siempre ([tonal] = con fondo suave).
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.tonal = false,
    this.size = 42,
    this.iconSize = 22,
    this.color,
  });

  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool tonal;
  final double size;
  final double iconSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (!GlassTheme.of(context).enabled) {
      return tonal
          ? IconButton.filledTonal(
              tooltip: tooltip,
              iconSize: iconSize,
              color: color,
              icon: icon,
              onPressed: onPressed,
            )
          : IconButton(
              tooltip: tooltip,
              iconSize: iconSize,
              color: color,
              icon: icon,
              onPressed: onPressed,
            );
    }
    final scheme = Theme.of(context).colorScheme;
    Widget button = PressScale(
      child: SizedBox.square(
        dimension: size,
        child: GlassSurface(
          circle: true,
          shadow: false,
          opacity: 0.45,
          sigma: 14,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: Center(
                child: IconTheme.merge(
                  data: IconThemeData(
                    size: iconSize,
                    color: color ?? scheme.onSurface,
                  ),
                  child: icon,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (tooltip != null) button = Tooltip(message: tooltip, child: button);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Semantics(button: true, child: button),
    );
  }
}

/// Círculo de vidrio solo de adorno, para íconos que ya están dentro de un
/// botón (por ejemplo la flecha de volver de la barra de arriba).
class GlassCircle extends StatelessWidget {
  const GlassCircle({super.key, required this.child, this.size = 40});
  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: GlassSurface(
      circle: true,
      shadow: false,
      opacity: 0.45,
      sigma: 14,
      child: Center(child: child),
    ),
  );
}

/// Fondo de toda la app en Cristal: el color de fondo con manchas suaves
/// del color de la paleta, para que el vidrio tenga algo que desenfocar.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glass = GlassTheme.of(context);
    if (!glass.enabled) return child;
    // Negro puro: fondo negro total, sin manchas de color.
    if (glass.pureBlack) {
      return ColoredBox(color: Colors.black, child: child);
    }
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final a = dark ? 0.38 : 0.30;

    Widget blob(Alignment at, Color color, double radius) => Positioned.fill(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: at,
            radius: radius,
            colors: [
              color.withValues(alpha: a),
              color.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );

    return Stack(
      children: [
        Positioned.fill(child: ColoredBox(color: scheme.surface)),
        // Las manchas no cambian: se dibujan una vez y quedan guardadas.
        Positioned.fill(
          child: RepaintBoundary(
            child: Stack(
              children: [
                blob(const Alignment(-1.1, -0.9), scheme.primary, 1.1),
                blob(const Alignment(1.2, -0.1), scheme.tertiary, 0.9),
                blob(const Alignment(-0.6, 1.1), scheme.secondary, 1.0),
              ],
            ),
          ),
        ),
        Positioned.fill(child: child),
      ],
    );
  }
}
