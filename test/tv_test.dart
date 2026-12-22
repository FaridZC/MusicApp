import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_app/core/router.dart';
import 'package:music_app/core/tv.dart';
import 'package:music_app/features/music/data/download_repository.dart';
import 'package:music_app/features/music/data/music_providers.dart';
import 'package:music_app/features/music/player/player_controller.dart';
import 'package:music_app/features/music/presentation/music_widgets.dart';
import 'package:music_app/features/social/data/social_providers.dart';
import 'package:music_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugIsTv = true;
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() {
    debugIsTv = false;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });

  /// La app en una TV de 1080p: 960 × 540 puntos.
  Future<ProviderContainer> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(FakeEngine()),
          musicSourceProvider.overrideWithValue(
            FakeSource(top: [for (final id in 'abcdefgh'.split('')) track(id)]),
          ),
        ],
        child: const MusicApp(),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(MusicApp)));
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key, platform: 'android');
    await tester.pumpAndSettle();
  }

  bool focusIn(Finder f) {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null) return false;
    final target = f.evaluate().single;
    var found = focused == target;
    focused.visitAncestorElements((e) {
      if (e == target) found = true;
      return !found;
    });
    target.visitAncestorElements((e) {
      if (e == focused) found = true;
      return !found;
    });
    return found;
  }

  testWidgets('en la TV hay barra lateral, sin Social ni descargas', (
    tester,
  ) async {
    final container = await open(tester);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Rankings'), findsOneWidget);
    expect(find.text('Social'), findsNothing);
    expect(find.byTooltip('Ir a Social'), findsNothing);
    expect(container.read(socialRepositoryProvider), isNull);
    expect(container.read(downloadsSupportedProvider), isFalse);

    container.read(routerProvider).go('/social');
    await tester.pumpAndSettle();
    expect(container.read(routerProvider).state.uri.path, '/musica');
  });

  testWidgets('las flechas y OK cambian de pestaña', (tester) async {
    final container = await open(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(container.read(routerProvider).state.uri.path, '/musica/rankings');
    // A la derecha: de la barra a las canciones, y OK reproduce.
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusIn(find.text('Rankings').first), isFalse);
    for (var i = 0; i < 12; i++) {
      if (find
          .byType(TrackTile)
          .evaluate()
          .any((e) => focusIn(find.byWidget(e.widget)))) {
        break;
      }
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    await press(tester, LogicalKeyboardKey.select);
    expect(container.read(playerProvider).current, isNotNull);
  });

  testWidgets('el reproductor completo se maneja con el control', (
    tester,
  ) async {
    final container = await open(tester);
    final player = container.read(playerProvider.notifier);
    await player.playTracks([track('a'), track('b')]);
    await tester.pumpAndSettle();

    // Se abre desde la barra lateral.
    for (var i = 0; i < 4; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(focusIn(find.text('Sonando')), isTrue);
    await press(tester, LogicalKeyboardKey.select);
    expect(container.read(playerProvider).expanded, isTrue);
    expect(container.read(playerProvider).isPlaying, isTrue);
    await press(tester, LogicalKeyboardKey.select);
    expect(container.read(playerProvider).isPlaying, isFalse);

    // Las flechas no salen del reproductor.
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(container.read(playerProvider).current, track('b'));

    // Atrás lo cierra y la selección vuelve a la barra lateral.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).expanded, isFalse);
    expect(focusIn(find.text('Sonando')), isTrue);

    // De la barra al contenido y de vuelta.
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusIn(find.text('Sonando')), isFalse);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusIn(find.text('Sonando')), isTrue);
  });

  testWidgets('en Buscar, las flechas salen de la caja de texto', (
    tester,
  ) async {
    final container = await open(tester);
    container.read(routerProvider).go('/musica/buscar');
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'a');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(focusIn(find.byType(EditableText)), isTrue);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusIn(find.byType(EditableText)), isFalse);
  });
}
