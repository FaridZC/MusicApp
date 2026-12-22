import 'package:material_ui/material_ui.dart';

import '../core/tv.dart';

/// Pantalla grande (iPad o tablet): su lado más corto mide 700 puntos o
/// más. Los celulares (también acostados) siguen con el diseño de siempre.
/// Una TV mide 960 × 540 puntos, pero también usa este diseño.
bool isTablet(BuildContext context) {
  if (isTv) return true;
  final size = MediaQuery.sizeOf(context);
  return size.shortestSide >= 700;
}

/// Ancho de la barra lateral de la tablet: con textos si la pantalla es
/// ancha (acostada), solo íconos con texto chico si es angosta (de pie).
double tabletSidebarWidth(double screenWidth) => isTv
    ? 212
    : screenWidth >= 1000
    ? 260
    : 96;

/// Ancho del mini reproductor en la tablet (cápsula centrada).
const tabletMiniWidth = 560.0;
