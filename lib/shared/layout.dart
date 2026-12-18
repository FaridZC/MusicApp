import 'package:material_ui/material_ui.dart';

/// Pantalla grande (iPad o tablet): su lado más corto mide 700 puntos o
/// más. Los celulares (también acostados) siguen con el diseño de siempre.
bool isTablet(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.shortestSide >= 700;
}

/// Ancho de la barra lateral de la tablet: con textos si la pantalla es
/// ancha (acostada), solo íconos con texto chico si es angosta (de pie).
double tabletSidebarWidth(double screenWidth) => screenWidth >= 1000 ? 260 : 96;

/// Ancho del mini reproductor en la tablet (cápsula centrada).
const tabletMiniWidth = 560.0;
