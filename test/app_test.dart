import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_app/core/router.dart';
import 'package:music_app/core/theme/app_themes.dart';
import 'package:music_app/features/music/data/music_providers.dart';
import 'package:music_app/features/music/player/player_controller.dart';
import 'package:music_app/features/music/player/player_ui.dart';
import 'package:music_app/features/social/data/social_providers.dart';
import 'package:music_app/main.dart';
import 'package:music_app/shared/glass.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_social.dart';
import 'fakes.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget app() => ProviderScope(
    overrides: [
      playbackEngineProvider.overrideWithValue(FakeEngine()),
      musicSourceProvider.overrideWithValue(FakeSource(top: [track('a')])),
      socialRepositoryProvider.overrideWithValue(FakeSocialRepository()),
    ],
    child: const MusicApp(),
  );

  testWidgets('abre en Música y cambia a Social', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('Rankings'), findsOneWidget);
    expect(find.text('Biblioteca'), findsOneWidget);

    await tester.tap(find.byTooltip('Ir a Social'));
    await tester.pumpAndSettle();

    expect(find.text('Mensajes'), findsOneWidget);
    expect(find.text('Tu historia'), findsOneWidget);
  });

  testWidgets('Ajustes permite cambiar el tema', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Ajustes').first);
    await tester.pumpAndSettle();
    expect(find.text('Violeta'), findsOneWidget); // paleta actual
    await tester.tap(find.text('Color'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Menta'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('palette_id'), 'menta');
  });

  testWidgets('crear una lista desde Biblioteca', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Biblioteca'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nueva lista'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Para estudiar');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(find.text('Para estudiar'), findsOneWidget);
    expect(
      find.text('Lista · 0 canciones'),
      findsNWidgets(2),
    ); // Favoritos + la nueva
  });

  testWidgets('el mini reproductor abre el reproductor completo', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );
    await container.read(playerProvider.notifier).playTracks([
      track('a'),
      track('b'),
    ]);
    await tester.pumpAndSettle();

    expect(find.byTooltip('Pausar'), findsWidgets);
    await tester.tap(find.byType(MiniPlayer));
    await tester.pumpAndSettle();
    expect(find.text('REPRODUCIENDO'), findsOneWidget);

    await tester.tap(find.byTooltip('Siguiente').last);
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).current, track('b'));
  });

  testWidgets('deslizar la portada cambia de canción y el carrusel sigue', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );
    final player = container.read(playerProvider.notifier);
    await player.playTracks([track('a'), track('b'), track('c')]);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MiniPlayer));
    await tester.pumpAndSettle();

    final carousel = find.byKey(const ValueKey('carrusel-portadas'));
    expect(carousel, findsOneWidget);

    // A la izquierda: la siguiente.
    await tester.drag(carousel, const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).current, track('b'));

    // A la derecha: vuelve a la anterior.
    await tester.drag(carousel, const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).current, track('a'));

    // Con el botón Siguiente, el carrusel se mueve solo.
    await tester.tap(find.byTooltip('Siguiente').last);
    await tester.pumpAndSettle();
    final pages = tester.widget<PageView>(carousel).controller!;
    expect(pages.page, 1);

    // Deslizar la portada hacia abajo sigue cerrando el reproductor.
    await tester.fling(carousel, const Offset(0, 500), 1500);
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).expanded, isFalse);
  });

  testWidgets('el mini reproductor se cierra con la X, sin aviso', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );
    await container.read(playerProvider.notifier).playTracks([track('a')]);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Cerrar reproductor'));
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).current, isNull);
    expect(find.byType(MiniPlayer), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('en un chat se esconden el mini y su portada', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );
    await container.read(playerProvider.notifier).playTracks([track('a')]);
    await tester.pumpAndSettle();

    double opacityOf(Finder f) => tester
        .widgetList<AnimatedOpacity>(
          find.ancestor(of: f, matching: find.byType(AnimatedOpacity)),
        )
        .first
        .opacity;
    final art = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_AlbumArt',
    );
    expect(opacityOf(find.byType(MiniPlayer)), 1);
    expect(opacityOf(art), 1);

    container.read(routerProvider).go('/social/mensajes/abc');
    await tester.pumpAndSettle();
    expect(opacityOf(find.byType(MiniPlayer)), 0);
    expect(opacityOf(art), 0);
  });

  testWidgets('la portada se esconde en el chat aunque se haya abierto el '
      'reproductor', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );
    final player = container.read(playerProvider.notifier);
    await player.playTracks([track('a')]);
    await tester.pumpAndSettle();

    // Abrir y cerrar el reproductor completo (el resorte no termina justo
    // en 0).
    await tester.tap(find.byType(MiniPlayer));
    await tester.pumpAndSettle();
    player.collapse();
    await tester.pumpAndSettle();

    container.read(routerProvider).go('/social/mensajes/abc');
    await tester.pumpAndSettle();
    final art = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_AlbumArt',
    );
    final opacity = tester
        .widgetList<AnimatedOpacity>(
          find.ancestor(of: art, matching: find.byType(AnimatedOpacity)),
        )
        .first
        .opacity;
    expect(opacity, 0);
  });

  testWidgets('el corazón del reproductor completo agrega a Favoritos', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );
    await container.read(playerProvider.notifier).playTracks([track('a')]);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MiniPlayer));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Agregar a Favoritos').hitTestable().last);
    await tester.pumpAndSettle();
    expect(container.read(isFavoriteProvider(track('a'))).value, isTrue);
  });

  testWidgets('deslizar el mini reproductor hacia abajo lo cierra', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );
    await container.read(playerProvider.notifier).playTracks([track('a')]);
    await tester.pumpAndSettle();

    await tester.drag(find.byType(MiniPlayer), const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).current, isNull);
  });

  testWidgets('la búsqueda se actualiza sola y guarda las recientes', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'canc');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(container.read(searchQueryProvider), 'canc');
    expect(find.text('Canción a'), findsWidgets);

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(container.read(recentSearchesProvider), ['canc']);
  });

  testWidgets('tablet acostada: con el teclado Buscar no queda vacío', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280 * 2, 960 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();

    // Teclado de media pantalla: la lista ocupa lo que queda arriba (antes se
    // restaba dos veces y no quedaba nada).
    tester.view.viewInsets = const FakeViewPadding(bottom: 480 * 2);
    await tester.pumpAndSettle();
    final list = tester.getRect(find.byType(ListView).last);
    expect(list.bottom, closeTo(480, 1));
    expect(list.height, greaterThan(300));
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
  });

  testWidgets('el menú de una canción sale centrado y encima de la barra', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );
    await container.read(playerProvider.notifier).playTracks([track('b')]);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rankings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Opciones').hitTestable().first);
    await tester.pumpAndSettle();

    // Centrado en la pantalla y no tapado por la barra ni el mini reproductor.
    final screen = tester.getSize(find.byType(MaterialApp));
    final menu = tester.getRect(find.text('Agregar a la cola'));
    expect(menu.center.dy, lessThan(screen.height * 0.75));
    await tester.tap(find.text('Agregar a la cola'));
    await tester.pumpAndSettle();
    expect(find.text('Agregar a la cola'), findsNothing);
    expect(container.read(playerProvider).queue.length, 2);
  });

  testWidgets('modo oscuro con negro puro (OLED)', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Ajustes').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tema y apariencia'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oscuro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Negro puro (OLED)'));
    await tester.pumpAndSettle();

    final theme = Theme.of(
      tester.element(find.text('Tema y apariencia').first),
    );
    expect(theme.brightness, Brightness.dark);
    expect(theme.scaffoldBackgroundColor, const Color(0xFF000000));
    expect(theme.colorScheme.primary, appPalettes.first.accent);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme_mode'), 'dark');
    expect(prefs.getBool('pure_black'), isTrue);
  });

  test('el mini reproductor se esconde solo dentro de un chat', () {
    expect(hidesMiniPlayer('/social/mensajes/abc'), isTrue);
    expect(hidesMiniPlayer('/social/mensajes'), isFalse);
    expect(hidesMiniPlayer('/social'), isFalse);
    expect(hidesMiniPlayer('/musica'), isFalse);
  });

  test('Negro puro también funciona en estilo Cristal', () {
    final theme = appPalettes.first.toTheme(
      Brightness.dark,
      pureBlack: true,
      glass: const GlassTheme(enabled: true),
    );
    final glass = theme.extension<GlassTheme>()!;
    expect(glass.pureBlack, isTrue);
    expect(theme.colorScheme.surface, const Color(0xFF000000));
    // Las tarjetas son vidrio negro translúcido, no gris.
    expect(theme.cardTheme.color, Colors.black.withValues(alpha: 0.55));

    // En claro no hay negro puro aunque esté marcado.
    final light = appPalettes.first.toTheme(
      Brightness.light,
      pureBlack: true,
      glass: const GlassTheme(enabled: true),
    );
    expect(light.extension<GlassTheme>()!.pureBlack, isFalse);
  });

  testWidgets('estilo Cristal: vidrio en la barra, el reproductor y Ajustes', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.byType(GlassSurface), findsNothing); // Clásico por defecto

    await tester.tap(find.byTooltip('Ajustes').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tema y apariencia'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('estilo-cristal')));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('ui_glass'), isTrue);
    // La ventana de Ajustes ya es de vidrio y desenfoca lo de atrás.
    expect(find.byType(BackdropFilter), findsWidgets);
    final glass = GlassTheme.of(
      tester.element(find.text('Tema y apariencia').first),
    );
    expect(glass.enabled, isTrue);

    // Reducir transparencia: sin desenfoque.
    await tester.tap(find.text('Reducir transparencia'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('reduce_transparency'), isTrue);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(GlassSurface), findsWidgets);

    await tester.tap(find.byTooltip('Cerrar').last);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    // La barra de abajo y el reproductor también son de vidrio.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );
    await container.read(playerProvider.notifier).playTracks([
      track('a'),
      track('b'),
    ]);
    await tester.pumpAndSettle();
    expect(
      find.ancestor(
        of: find.byType(NavigationBar),
        matching: find.byType(GlassSurface),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.byType(GlassSurface),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byType(MiniPlayer));
    await tester.pumpAndSettle();
    expect(find.text('REPRODUCIENDO'), findsOneWidget);
    await tester.tap(find.byTooltip('Siguiente').last);
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).current, track('b'));
  });

  test('los colores viejos guardados pasan al más parecido', () {
    expect(appPalettes.length, 6);
    expect(paletteById('lavanda').id, 'violeta');
    expect(paletteById('oceano').id, 'azul');
    expect(paletteById('coral').id, 'naranja');
    expect(paletteById('acid_olive').id, 'menta');
    expect(paletteById('menta').id, 'menta');
    expect(paletteById(null).id, 'violeta');
    expect(neonPalettes.length, 6);
    expect(neonPaletteById('nada').id, 'neon_laser');
  });

  test('en modo claro el fondo lleva color (no casi blanco)', () {
    for (final p in appPalettes) {
      final bg = p.toTheme(Brightness.light).colorScheme.surface;
      // Más oscuro que el blanco casi puro de antes (#F5F3FA).
      expect(bg.computeLuminance(), lessThan(0.86), reason: p.name);
    }
  });

  testWidgets('tema Neón: solo con Cristal, siempre oscuro y con su color', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Ajustes').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tema y apariencia'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Claro'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('estilo-neon')));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('ui_glass'), isTrue);
    expect(prefs.getBool('ui_neon'), isTrue);
    var theme = Theme.of(tester.element(find.text('Tema y apariencia').first));
    expect(theme.brightness, Brightness.dark); // aunque se eligió Claro
    expect(theme.extension<GlassTheme>()!.neon, isTrue);
    expect(theme.colorScheme.primary, neonPalettes.first.accent);
    expect(find.textContaining('Neón siempre es oscuro'), findsOneWidget);

    // El color se elige entre los neón, sin tocar el color normal.
    await tester.tap(find.byTooltip('Cerrar').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Color'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('color-neon_plasma')));
    await tester.pumpAndSettle();
    expect(prefs.getString('neon_palette_id'), 'neon_plasma');
    expect(prefs.getString('palette_id'), isNull);
    theme = Theme.of(tester.element(find.text('Color').first));
    expect(theme.colorScheme.primary, neonPalettes[4].accent);

    // Volver a Clásico: vuelve el modo claro y el color normal.
    await tester.tap(find.byTooltip('Cerrar').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tema y apariencia'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('estilo-clasico')));
    await tester.pumpAndSettle();
    theme = Theme.of(tester.element(find.text('Tema y apariencia').first));
    expect(theme.brightness, Brightness.light);
    expect(theme.extension<GlassTheme>()!.neon, isFalse);
    expect(theme.colorScheme.primary, appPalettes.first.lightAccent);
  });
}
