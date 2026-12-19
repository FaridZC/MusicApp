import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

/// Ajustes del estilo "Cristal" (tipo Liquid Glass), guardados en el tema.
/// Sin esta extensión (o con [enabled] en false) todo se ve "Clásico".
class GlassTheme extends ThemeExtension<GlassTheme> {
  const GlassTheme({
    this.enabled = false,
    this.reduceTransparency = false,
    this.pureBlack = false,
    this.neon = false,
  });

  /// Estilo Cristal elegido en Ajustes > Tema.
  final bool enabled;

  /// "Reducir transparencia": el vidrio pasa a color sólido, sin desenfoque
  /// (más liviano para celulares antiguos).
  final bool reduceTransparency;

  /// Negro puro (OLED) en modo oscuro: fondo negro total y vidrio oscuro.
  /// Lo pone `AppPalette.toTheme`; no hace falta pasarlo a mano.
  final bool pureBlack;

  /// Tema Neón (solo con Cristal): fondo casi negro, bordes y brillos del
  /// color del tema.
  final bool neon;

  /// Si hay que desenfocar lo que queda detrás.
  bool get blur => enabled && !reduceTransparency;

  static GlassTheme of(BuildContext context) =>
      Theme.of(context).extension<GlassTheme>() ?? const GlassTheme();

  @override
  GlassTheme copyWith({
    bool? enabled,
    bool? reduceTransparency,
    bool? pureBlack,
    bool? neon,
  }) => GlassTheme(
    enabled: enabled ?? this.enabled,
    reduceTransparency: reduceTransparency ?? this.reduceTransparency,
    pureBlack: pureBlack ?? this.pureBlack,
    neon: neon ?? this.neon,
  );

  @override
  GlassTheme lerp(GlassTheme? other, double t) =>
      t < 0.5 ? this : (other ?? this);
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
    this.always = false,
    this.neutral = false,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final bool circle;

  /// Vidrio aunque el estilo sea Clásico (p. ej. en el reproductor). Con
  /// "Reducir transparencia" sigue siendo sólido.
  final bool always;

  /// Tinte neutro (negro o blanco translúcido) en vez del color del tema:
  /// deja ver más lo de atrás (la portada en el reproductor).
  final bool neutral;

  /// Cuánto tapa el tinte (0 = vidrio transparente, 1 = sólido).
  final double opacity;
  final double sigma;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final glass = GlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final solid = always ? glass.reduceTransparency : !glass.blur;
    // En Negro puro el vidrio es negro translúcido (sigue el borde y el reflejo).
    final clear = neutral && !solid;
    final base = glass.pureBlack || (clear && dark)
        ? Colors.black
        : clear
        ? Colors.white
        : scheme.surfaceContainer;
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
        neon: glass.enabled && glass.neon && !neutral ? scheme.primary : null,
      ),
      child: body,
    );

    if (!solid) {
      body = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: body,
      );
    }
    body = circle
        ? ClipOval(child: body)
        : ClipRRect(borderRadius: borderRadius, child: body);

    // Neón: brillo suave del color del tema alrededor.
    final neonGlow = glass.enabled && glass.neon && !neutral;
    if (!shadow && !neonGlow) return body;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: shape,
        borderRadius: radius,
        boxShadow: [
          if (shadow)
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.35 : 0.12),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          if (neonGlow)
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.28),
              blurRadius: 16,
              spreadRadius: -2,
            ),
        ],
      ),
      child: body,
    );
  }
}

class _RimPainter extends CustomPainter {
  const _RimPainter({
    required this.circle,
    required this.radius,
    required this.dark,
    this.neon,
  });
  final bool circle;
  final BorderRadius radius;
  final bool dark;

  /// Neón: borde del color del tema.
  final Color? neon;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final neon = this.neon;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = neon != null ? 1.4 : 1.2
      ..shader = neon != null
          ? LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                neon.withValues(alpha: 0.95),
                neon.withValues(alpha: 0.35),
                neon.withValues(alpha: 0.7),
              ],
              stops: const [0, 0.55, 1],
            ).createShader(rect)
          : LinearGradient(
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
      old.circle != circle ||
      old.radius != radius ||
      old.dark != dark ||
      old.neon != neon;
}

/// Ícono "de vidrio", sin círculo: relleno translúcido en degradado (más
/// claro arriba), un filo brillante arriba y una sombra suave, para que
/// parezca una pieza de cristal sobre el fondo. Con [tint] (encendido) toma
/// ese color.
class GlassIcon extends StatelessWidget {
  const GlassIcon({super.key, required this.icon, this.size = 28, this.tint});
  final Widget icon;
  final double size;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = tint ?? Theme.of(context).colorScheme.onSurface;
    Widget paint(Color color) => IconTheme.merge(
      data: IconThemeData(size: size, color: color),
      // El color del ícono lo pone el degradado, no el que traiga.
      child: ColorFiltered(
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
        child: icon,
      ),
    );
    Widget gradient(List<Color> colors) => ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (r) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
      ).createShader(r),
      child: paint(Colors.white),
    );
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        // Sombra suave debajo.
        Transform.translate(
          offset: const Offset(0, 2),
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
            child: paint(Colors.black.withValues(alpha: dark ? 0.45 : 0.18)),
          ),
        ),
        // Filo brillante: el mismo ícono, claro y un poco más arriba.
        Transform.translate(
          offset: const Offset(0, -0.8),
          child: paint(Colors.white.withValues(alpha: dark ? 0.75 : 0.95)),
        ),
        // Cuerpo de vidrio: translúcido, más claro arriba.
        gradient([
          Color.lerp(
            base,
            Colors.white,
            dark ? 0.35 : 0.25,
          )!.withValues(alpha: dark ? 0.95 : 0.9),
          base.withValues(alpha: dark ? 0.55 : 0.62),
        ]),
      ],
    );
  }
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
    final a = glass.neon ? 0.30 : (dark ? 0.42 : 0.38);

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
                if (glass.neon) ...[
                  // Neón: dos luces del color sobre casi negro.
                  blob(const Alignment(-1.0, -1.0), scheme.primary, 0.8),
                  blob(const Alignment(1.1, 1.0), scheme.secondary, 0.9),
                ] else ...[
                  blob(const Alignment(-1.1, -0.9), scheme.primary, 1.1),
                  blob(const Alignment(1.2, -0.1), scheme.tertiary, 0.9),
                  blob(const Alignment(-0.6, 1.1), scheme.secondary, 1.0),
                ],
              ],
            ),
          ),
        ),
        Positioned.fill(child: child),
      ],
    );
  }
}

/// Tarjeta tocable: de vidrio en Cristal y sólida (color de superficie del
/// tema) en Clásico. La usan Inicio (Favoritos y listas) y Ajustes.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.radius = 22,
    this.padding = EdgeInsets.zero,
    this.highlighted = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double radius;
  final EdgeInsetsGeometry padding;

  /// Marcada (opción elegida): borde del color del tema.
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final glass = GlassTheme.of(context).enabled;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: highlighted
          ? BorderSide(color: scheme.primary, width: 2)
          : BorderSide.none,
    );
    final inner = Material(
      type: MaterialType.transparency,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
    if (!glass) {
      return Material(
        color: scheme.surfaceContainer,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: inner,
      );
    }
    final card = GlassSurface(
      borderRadius: BorderRadius.circular(radius),
      opacity: 0.45,
      sigma: 18,
      shadow: false,
      child: inner,
    );
    return onTap == null ? card : PressScale(scale: 0.97, child: card);
  }
}
