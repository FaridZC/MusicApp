import 'package:material_ui/material_ui.dart';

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

  /// Con [pureBlack] (solo en oscuro) el fondo es negro total para ahorrar
  /// batería en pantallas OLED; las tarjetas conservan un leve tono del tema.
  ThemeData toTheme(Brightness brightness, {bool pureBlack = false}) {
    final dark = brightness == Brightness.dark;
    final oled = dark && pureBlack;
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

    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: onAccent,
          surface: background,
          onSurface: text,
          surfaceContainer: surface,
          surfaceContainerHighest: surface,
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: text,
          fontSize: 30,
          fontWeight: FontWeight.w800,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: accent.withValues(alpha: 0.35),
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

/// Temas disponibles en Ajustes. El primero es el tema por defecto.
const appPalettes = <AppPalette>[
  AppPalette(
    id: 'acid_olive',
    name: 'Acid Olive',
    accent: Color(0xFFB5C96A),
    onAccent: Color(0xFF171A16),
    darkBackground: Color(0xFF171A16),
    darkSurface: Color(0xFF242820),
    darkText: Color(0xFFF3F1E9),
    lightBackground: Color(0xFFF3F1E9),
    lightSurface: Color(0xFFE6E8DA),
    lightText: Color(0xFF171A16),
  ),
  AppPalette(
    id: 'lavanda',
    name: 'Lavanda',
    accent: Color(0xFF8B5CF6),
    onAccent: Color(0xFFFFFFFF),
    darkBackground: Color(0xFF15131C),
    darkSurface: Color(0xFF221F2C),
    darkText: Color(0xFFF1EEF8),
    lightBackground: Color(0xFFF5F3FA),
    lightSurface: Color(0xFFE8E4F2),
    lightText: Color(0xFF15131C),
  ),
  AppPalette(
    id: 'coral',
    name: 'Coral',
    accent: Color(0xFFFF6B5B),
    onAccent: Color(0xFF1A1110),
    darkBackground: Color(0xFF1A1514),
    darkSurface: Color(0xFF2A2120),
    darkText: Color(0xFFF8EFEC),
    lightBackground: Color(0xFFFBF5F3),
    lightSurface: Color(0xFFF1E4E0),
    lightText: Color(0xFF1A1514),
  ),
  AppPalette(
    id: 'oceano',
    name: 'Océano',
    accent: Color(0xFF38BDF8),
    onAccent: Color(0xFF0B1620),
    darkBackground: Color(0xFF0E151B),
    darkSurface: Color(0xFF1A242D),
    darkText: Color(0xFFEAF2F7),
    lightBackground: Color(0xFFF2F7FA),
    lightSurface: Color(0xFFE1ECF2),
    lightText: Color(0xFF0E151B),
  ),
];

AppPalette paletteById(String? id) =>
    appPalettes.firstWhere((p) => p.id == id, orElse: () => appPalettes.first);
