import 'package:material_ui/material_ui.dart';

import '../../shared/glass.dart';

/// Un tema de color de la app. Cada tema define su versión clara y oscura;
/// la app elige una u otra según el modo del sistema.
class AppPalette {
  const AppPalette({
    required this.id,
    required this.name,
    required this.accent,
    required this.darkBackground,
    required this.darkSurface,
    required this.darkText,
    required this.lightBackground,
    required this.lightSurface,
    required this.lightText,
    required this.onAccent,
    required this.secondary,
    this.lightAccent,
    this.lightOnAccent,
    this.neon = false,
  });

  final String id;
  final String name;
  final Color accent;
  final Color onAccent;
  final Color darkBackground;
  final Color darkSurface;
  final Color darkText;
  final Color lightBackground;
  final Color lightSurface;
  final Color lightText;

  /// Segundo tono (el del fondo del ícono): manchas del fondo de Cristal y
  /// detalles.
  final Color secondary;

  /// Acento en modo claro, si el de oscuro se pierde sobre fondo claro
  /// (p. ej. Grafito: blanco en oscuro, negro en claro).
  final Color? lightAccent;
  final Color? lightOnAccent;

  /// Color del tema Neón (solo en Cristal y siempre oscuro).
  final bool neon;

  /// Acento según el modo.
  Color accentFor(Brightness b) =>
      b == Brightness.light ? (lightAccent ?? accent) : accent;

  /// Con [pureBlack] (solo en oscuro) el fondo es negro total para ahorrar
  /// batería en pantallas OLED; las tarjetas conservan un leve tono del tema.
  ///
  /// Con [glass] activado (estilo Cristal) las pantallas son transparentes
  /// para dejar ver el fondo degradado (`GlassBackdrop`), las tarjetas son
  /// translúcidas con borde brillante y la flecha de volver va en un círculo
  /// de vidrio.
  ThemeData toTheme(
    Brightness brightness, {
    bool pureBlack = false,
    GlassTheme glass = const GlassTheme(),
  }) {
    final dark = brightness == Brightness.dark;
    final oled = dark && pureBlack;
    final accent = accentFor(brightness);
    final onAccentColor = dark ? onAccent : (lightOnAccent ?? onAccent);
    final background = oled
        ? const Color(0xFF000000)
        : dark
        ? darkBackground
        : lightBackground;
    final surface = oled
        ? Color.lerp(darkSurface, const Color(0xFF000000), 0.45)!
        : dark
        ? darkSurface
        : lightSurface;
    final text = dark ? darkText : lightText;
    final on = glass.enabled;
    if (on && oled) glass = glass.copyWith(pureBlack: true);
    final neonOn = on && glass.neon;
    // Neón: bordes del color del tema en vez de blancos.
    final rim = neonOn
        ? accent.withValues(alpha: 0.55)
        : Colors.white.withValues(alpha: dark ? 0.14 : 0.6);
    final glassCard = oled
        ? (glass.reduceTransparency
              ? Color.alphaBlend(accent.withValues(alpha: 0.06), Colors.black)
              : Colors.black.withValues(alpha: 0.55))
        : glass.reduceTransparency
        ? Color.alphaBlend(accent.withValues(alpha: 0.06), surface)
        : surface.withValues(alpha: dark ? 0.55 : 0.6);
    final glow = neonOn
        ? [Shadow(color: accent.withValues(alpha: 0.75), blurRadius: 14)]
        : null;

    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: onAccentColor,
          secondary: secondary,
          tertiary: Color.lerp(accent, secondary, 0.5),
          surface: background,
          onSurface: text,
          surfaceContainer: surface,
          surfaceContainerHighest: surface,
          // Chips, pastillas y botones tonales con el color de verdad, no un
          // gris del color.
          secondaryContainer: Color.alphaBlend(
            accent.withValues(alpha: dark ? 0.28 : 0.22),
            surface,
          ),
          onSecondaryContainer: text,
          outlineVariant: neonOn
              ? accent.withValues(alpha: 0.35)
              : Color.alphaBlend(
                  accent.withValues(alpha: dark ? 0.18 : 0.22),
                  surface,
                ),
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      extensions: [glass],
      scaffoldBackgroundColor: on ? Colors.transparent : background,
      // En Cristal la pantalla nueva se funde sobre la anterior (son
      // transparentes y no deben verse una encima de la otra).
      pageTransitionsTheme: on
          ? const PageTransitionsTheme(
              builders: {
                TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
                TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
                TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
                TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
                TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
              },
            )
          : null,
      actionIconTheme: on
          ? ActionIconThemeData(
              backButtonIconBuilder: (_) =>
                  const GlassCircle(child: Icon(Icons.arrow_back_rounded)),
              closeButtonIconBuilder: (_) =>
                  const GlassCircle(child: Icon(Icons.close_rounded)),
            )
          : null,
      appBarTheme: AppBarTheme(
        backgroundColor: on ? Colors.transparent : background,
        surfaceTintColor: on ? Colors.transparent : null,
        scrolledUnderElevation: on ? 0 : null,
        foregroundColor: text,
        elevation: 0,
        centerTitle: false,
        // Sobre la letra del sistema (la de los demás textos).
        titleTextStyle:
            (dark
                    ? Typography.material2021().white
                    : Typography.material2021().black)
                .headlineMedium!
                .copyWith(
                  color: text,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  shadows: glow,
                ),
      ),
      cardTheme: CardThemeData(
        color: on ? glassCard : surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(on ? 22 : 16),
          side: on ? BorderSide(color: rim) : BorderSide.none,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: on ? Colors.transparent : surface,
        indicatorColor: accent.withValues(alpha: on ? 0.28 : 0.35),
        elevation: 0,
        iconTheme: neonOn
            ? WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? IconThemeData(color: accent, shadows: glow)
                    : IconThemeData(color: text.withValues(alpha: 0.75)),
              )
            : null,
      ),
      switchTheme: neonOn
          ? SwitchThemeData(
              trackColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? accent.withValues(alpha: 0.85)
                    : surface,
              ),
              thumbColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? Colors.white
                    : text.withValues(alpha: 0.6),
              ),
            )
          : null,
      popupMenuTheme: on
          ? PopupMenuThemeData(
              color: surface.withValues(alpha: 0.96),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: rim),
              ),
            )
          : null,
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: on ? glassCard : surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(on ? 22 : 14),
          borderSide: on ? BorderSide(color: rim) : BorderSide.none,
        ),
        enabledBorder: on
            ? OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: rim),
              )
            : null,
      ),
    );
  }
}

/// Los 6 colores, sacados de los 6 íconos planos de la app. El primero es
/// el de por defecto. En modo claro el fondo lleva bastante color para que
/// la app no se vea blanca.
const appPalettes = <AppPalette>[
  AppPalette(
    id: 'violeta',
    name: 'Violeta',
    accent: Color(0xFFA08CF0),
    onAccent: Color(0xFF12101F),
    lightAccent: Color(0xFF7B5CE6),
    lightOnAccent: Color(0xFFFFFFFF),
    secondary: Color(0xFF3B4BC8),
    darkBackground: Color(0xFF12101F),
    darkSurface: Color(0xFF211C38),
    darkText: Color(0xFFEEEBFA),
    lightBackground: Color(0xFFE9E4FA),
    lightSurface: Color(0xFFDAD1F7),
    lightText: Color(0xFF16122B),
  ),
  AppPalette(
    id: 'grafito',
    name: 'Grafito',
    accent: Color(0xFFEDEDED),
    onAccent: Color(0xFF0B0B0C),
    lightAccent: Color(0xFF17171A),
    lightOnAccent: Color(0xFFFFFFFF),
    secondary: Color(0xFF6B6B76),
    darkBackground: Color(0xFF0B0B0C),
    darkSurface: Color(0xFF1C1C20),
    darkText: Color(0xFFF2F2F3),
    lightBackground: Color(0xFFE4E4E8),
    lightSurface: Color(0xFFD3D3D9),
    lightText: Color(0xFF0E0E10),
  ),
  AppPalette(
    id: 'indigo',
    name: 'Índigo',
    accent: Color(0xFF8E7EF7),
    onAccent: Color(0xFF0F0A24),
    lightAccent: Color(0xFF4B3BC0),
    lightOnAccent: Color(0xFFFFFFFF),
    secondary: Color(0xFF2A1B66),
    darkBackground: Color(0xFF100C24),
    darkSurface: Color(0xFF1F1842),
    darkText: Color(0xFFECE9FA),
    lightBackground: Color(0xFFE6E3F6),
    lightSurface: Color(0xFFD4CDF0),
    lightText: Color(0xFF140F2E),
  ),
  AppPalette(
    id: 'menta',
    name: 'Menta',
    accent: Color(0xFF5EEBC0),
    onAccent: Color(0xFF04202A),
    lightAccent: Color(0xFF0E9C78),
    lightOnAccent: Color(0xFFFFFFFF),
    secondary: Color(0xFF0B5566),
    darkBackground: Color(0xFF061A22),
    darkSurface: Color(0xFF0E2D37),
    darkText: Color(0xFFE6FBF4),
    lightBackground: Color(0xFFDCF2EB),
    lightSurface: Color(0xFFC5E8DD),
    lightText: Color(0xFF062029),
  ),
  AppPalette(
    id: 'naranja',
    name: 'Naranja',
    accent: Color(0xFFF4592A),
    onAccent: Color(0xFFFFFFFF),
    lightAccent: Color(0xFFE04816),
    secondary: Color(0xFF7A1E3A),
    darkBackground: Color(0xFF1A0811),
    darkSurface: Color(0xFF2D1320),
    darkText: Color(0xFFFCEDE7),
    lightBackground: Color(0xFFFAE3DA),
    lightSurface: Color(0xFFF3CDBF),
    lightText: Color(0xFF22080F),
  ),
  AppPalette(
    id: 'azul',
    name: 'Azul',
    accent: Color(0xFF7171FF),
    onAccent: Color(0xFFFFFFFF),
    lightAccent: Color(0xFF3434D8),
    secondary: Color(0xFFC6E05A),
    darkBackground: Color(0xFF0C0E30),
    darkSurface: Color(0xFF191C4C),
    darkText: Color(0xFFECEDFD),
    lightBackground: Color(0xFFE2E3FA),
    lightSurface: Color(0xFFCDD0F6),
    lightText: Color(0xFF0C0E30),
  ),
];

/// Los 6 colores del tema Neón (de los íconos neón). Siempre oscuros.
const neonPalettes = <AppPalette>[
  AppPalette(
    id: 'neon_laser',
    name: 'Láser',
    neon: true,
    accent: Color(0xFF3FF0F0),
    onAccent: Color(0xFF00181A),
    secondary: Color(0xFF1E7BFF),
    darkBackground: Color(0xFF03080D),
    darkSurface: Color(0xFF0A1922),
    darkText: Color(0xFFE8FDFF),
    lightBackground: Color(0xFF03080D),
    lightSurface: Color(0xFF0A1922),
    lightText: Color(0xFFE8FDFF),
  ),
  AppPalette(
    id: 'neon_aurora',
    name: 'Aurora',
    neon: true,
    accent: Color(0xFFE452E4),
    onAccent: Color(0xFF1A001A),
    secondary: Color(0xFF7860F0),
    darkBackground: Color(0xFF07040F),
    darkSurface: Color(0xFF170D26),
    darkText: Color(0xFFFBEFFF),
    lightBackground: Color(0xFF07040F),
    lightSurface: Color(0xFF170D26),
    lightText: Color(0xFFFBEFFF),
  ),
  AppPalette(
    id: 'neon_eclipse',
    name: 'Eclipse',
    neon: true,
    accent: Color(0xFFFFB02E),
    onAccent: Color(0xFF1A0E00),
    secondary: Color(0xFFFF6A1A),
    darkBackground: Color(0xFF0A0603),
    darkSurface: Color(0xFF1D1308),
    darkText: Color(0xFFFFF6E8),
    lightBackground: Color(0xFF0A0603),
    lightSurface: Color(0xFF1D1308),
    lightText: Color(0xFFFFF6E8),
  ),
  AppPalette(
    id: 'neon_ion',
    name: 'Ion',
    neon: true,
    accent: Color(0xFF22F59A),
    onAccent: Color(0xFF00180D),
    secondary: Color(0xFF00B3A0),
    darkBackground: Color(0xFF030A07),
    darkSurface: Color(0xFF0A1D15),
    darkText: Color(0xFFEAFFF5),
    lightBackground: Color(0xFF030A07),
    lightSurface: Color(0xFF0A1D15),
    lightText: Color(0xFFEAFFF5),
  ),
  AppPalette(
    id: 'neon_plasma',
    name: 'Plasma',
    neon: true,
    accent: Color(0xFFFF5CC8),
    onAccent: Color(0xFF1A0012),
    secondary: Color(0xFF8A2BE2),
    darkBackground: Color(0xFF0B0410),
    darkSurface: Color(0xFF1E0C25),
    darkText: Color(0xFFFFEEF9),
    lightBackground: Color(0xFF0B0410),
    lightSurface: Color(0xFF1E0C25),
    lightText: Color(0xFFFFEEF9),
  ),
  AppPalette(
    id: 'neon_solar',
    name: 'Solar',
    neon: true,
    accent: Color(0xFFFF3B5C),
    onAccent: Color(0xFFFFFFFF),
    secondary: Color(0xFFFF7A1A),
    darkBackground: Color(0xFF0C0305),
    darkSurface: Color(0xFF210A11),
    darkText: Color(0xFFFFEEF0),
    lightBackground: Color(0xFF0C0305),
    lightSurface: Color(0xFF210A11),
    lightText: Color(0xFFFFEEF0),
  ),
];

/// Colores que ya no existen, guardados en celulares o cuentas: pasan al
/// más parecido.
const _oldPalettes = {
  'lavanda': 'violeta',
  'oceano': 'azul',
  'coral': 'naranja',
  'acid_olive': 'menta',
};

AppPalette paletteById(String? id) {
  final wanted = _oldPalettes[id] ?? id;
  return appPalettes.firstWhere(
    (p) => p.id == wanted,
    orElse: () => appPalettes.first,
  );
}

AppPalette neonPaletteById(String? id) => neonPalettes.firstWhere(
  (p) => p.id == id,
  orElse: () => neonPalettes.first,
);
