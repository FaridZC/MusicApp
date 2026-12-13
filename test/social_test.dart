import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_app/core/router.dart';
import 'package:music_app/features/music/data/music_providers.dart';
import 'package:music_app/features/music/player/player_controller.dart';
import 'package:music_app/features/social/data/social_models.dart';
import 'package:music_app/features/social/data/social_providers.dart';
import 'package:music_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_social.dart';
import 'fakes.dart';

void main() {
  late FakeSocialRepository social;
  final song = track('luciernagas', artist: 'Milo J');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    social = FakeSocialRepository();
  });

  Future<ProviderContainer> start(
    WidgetTester tester, {
    String at = '/social',
  }) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(FakeEngine()),
          musicSourceProvider.overrideWithValue(
            FakeSource(
              top: [song],
              relatedTracks: [track('nueva', artist: 'Milo J')],
            ),
          ),
          socialRepositoryProvider.overrideWithValue(social),
        ],
        child: const MusicApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );
    container.read(routerProvider).go(at);
    await tester.pumpAndSettle();
    return container;
  }

  test('las sugerencias usan los artistas que más escuchas', () {
    final seeds = pickSuggestionSeeds([
      track('1', artist: 'A'),
      track('2', artist: 'B'),
      track('3', artist: 'B'),
      track('4', artist: 'C'),
    ]);
    expect([for (final s in seeds) s.artist], ['B', 'A']);
  });

  testWidgets('la canción de una publicación se puede reproducir', (
    tester,
  ) async {
    social.follows.add('sis');
    social.posts.add(
      Post(
        id: 'p1',
        author: sister,
        createdAt: DateTime.now(),
        track: song,
        caption: 'Escuchen esto',
      ),
    );
    final c = await start(tester);

    expect(
      find.textContaining('Escuchen esto', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.text('Canción luciernagas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reproducir'));
    await tester.pumpAndSettle();

    expect(c.read(playerProvider).current, song);
  });

  testWidgets('crear una historia con canción y abrirla', (tester) async {
    final c = await start(tester, at: '/social/crear?tipo=historia');

    Future<void> reveal(String text) => tester.scrollUntilVisible(
      find.text(text),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await reveal('Agregar canción');
    await tester.tap(find.text('Agregar canción'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'milo');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Canción luciernagas').last);
    await tester.pumpAndSettle();

    await reveal('Compartir historia');
    await tester.tap(find.text('Compartir historia'));
    await tester.pumpAndSettle();
    expect(social.stories.single.track, song);

    // De vuelta en Social, "Tu historia" abre el visor.
    await tester.tap(find.text('Tu historia'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('farid'), findsOneWidget);

    await tester.tap(find.text('Canción luciernagas'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Reproducir'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(c.read(playerProvider).current, song);
  });

  testWidgets('seguir a alguien y escribirle', (tester) async {
    await start(tester, at: '/social/u/sis');

    await tester.tap(find.text('Seguir'));
    await tester.pumpAndSettle();
    expect(social.follows, contains('sis'));
    expect(find.text('Siguiendo'), findsOneWidget);

    await tester.tap(find.text('Mensaje'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'hola!');
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();
    expect(find.text('hola!'), findsOneWidget);
  });

  testWidgets('el feed muestra sugerencias según lo que escuchas', (
    tester,
  ) async {
    final c = await start(tester, at: '/musica');
    await c.read(playerProvider.notifier).playTracks([song]);
    await tester.pumpAndSettle();
    c.read(routerProvider).go('/social');
    c.invalidate(suggestionsProvider);
    await tester.pumpAndSettle();

    expect(find.text('Sugerido para ti'), findsOneWidget);
    expect(find.text('Porque escuchas a Milo J'), findsOneWidget);
  });

  testWidgets('sin cuenta, Social muestra un aviso', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(FakeEngine()),
          musicSourceProvider.overrideWithValue(FakeSource()),
        ],
        child: const MusicApp(),
      ),
    );
    await tester.pumpAndSettle();
    final c = ProviderScope.containerOf(tester.element(find.byType(MusicApp)));
    c.read(routerProvider).go('/social');
    await tester.pumpAndSettle();
    expect(find.textContaining('necesita una cuenta'), findsOneWidget);
    expect(GoRouter.of(tester.element(find.byType(Scaffold).first)), isNotNull);
  });
}
