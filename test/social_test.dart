import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_app/core/router.dart';
import 'package:music_app/features/music/data/music_providers.dart';
import 'package:music_app/features/music/player/player_controller.dart';
import 'package:music_app/features/social/data/social_models.dart';
import 'package:music_app/features/social/data/social_providers.dart';
import 'package:music_app/features/social/data/social_repository.dart';
import 'package:music_app/features/social/presentation/messages_screens.dart';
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

  test('buscar personas: sin @ y primero la coincidencia exacta', () {
    expect(cleanPeopleQuery('  @maby200 '), 'maby200');
    expect(cleanPeopleQuery('a%b,(c)'), 'abc');
    final sorted = sortPeopleResults(const [
      Profile(id: '1', username: 'xmaby2000'),
      Profile(id: '2', username: 'maby2001'),
      Profile(id: '3', username: 'maby200'),
    ], 'maby200');
    expect([for (final p in sorted) p.id], ['3', '2', '1']);
  });

  test('las historias sin ver van antes que las vistas', () {
    Story s(String author, {bool seen = false}) => Story(
      id: author,
      author: Profile(id: author, username: author),
      createdAt: DateTime(2026),
      seen: seen,
    );
    final groups = sortStoryGroups([
      [s('vista', seen: true)],
      [s('nueva')],
      [s('me')],
    ], 'me');
    expect(
      [for (final g in groups) g.first.author.id],
      ['me', 'nueva', 'vista'],
    );
  });

  test('ruta de una foto a partir de su enlace público', () {
    expect(
      mediaPathFromUrl(
        'https://x.supabase.co/storage/v1/object/public/media/u1/story_1.jpg',
      ),
      'u1/story_1.jpg',
    );
    expect(mediaPathFromUrl(null), isNull);
  });

  test('las capas de una historia se guardan y se leen igual', () {
    const layer = StoryLayer(
      type: 'text',
      text: 'Hola',
      x: 0.3,
      y: 0.7,
      scale: 1.5,
      rotation: 0.2,
      color: '#FFD54F',
      style: 1,
      font: 2,
    );
    final back = StoryLayer.listFrom([layer.toJson()]).single;
    expect(back.text, 'Hola');
    expect(back.x, 0.3);
    expect(back.scale, 1.5);
    expect(back.style, 1);
    expect(back.font, 2);
  });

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
    final c = await start(tester, at: '/crear?tipo=historia');

    Future<void> reveal(String text) => tester.scrollUntilVisible(
      find.text(text),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byTooltip('Agregar canción'));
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
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();
    expect(find.text('hola!'), findsOneWidget);
    expect(find.text('Enviado'), findsOneWidget);
    expect(social.readConversations, isNotEmpty);

    // Doble toque: ❤️
    await tester.tap(find.text('hola!'));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.text('hola!'));
    await tester.pumpAndSettle();
    expect(social.reactionsList.single.emoji, '❤️');
  });

  testWidgets('el ⋮ del chat muestra los archivos enviados', (tester) async {
    social.messagesByConv['c-sis'] = [
      Message(
        id: 'a',
        senderId: 'sis',
        createdAt: DateTime.now(),
        body: 'hola',
      ),
      Message(
        id: 'b',
        senderId: 'me',
        createdAt: DateTime.now(),
        kind: MessageKind.file,
        mediaPath: 'c-sis/tarea.pdf',
        fileName: 'tarea.pdf',
        fileSize: 2048,
      ),
    ];
    await start(tester, at: '/social/u/sis');
    await tester.tap(find.text('Mensaje'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Escuchar juntos'), findsNothing);

    await tester.tap(find.byTooltip('Info del chat'));
    await tester.pumpAndSettle();
    expect(find.text('@hermana'), findsOneWidget);
    expect(find.text('Fotos (0)'), findsOneWidget);
    await tester.tap(find.text('Archivos (1)'));
    await tester.pumpAndSettle();
    expect(find.text('tarea.pdf'), findsOneWidget);
  });

  test('multimedia del chat: sin lo eliminado ni lo vencido', () {
    final old = DateTime.now().subtract(const Duration(days: 40));
    final media = chatMedia([
      Message(
        id: '1',
        senderId: 'me',
        createdAt: DateTime.now(),
        kind: MessageKind.image,
        mediaPath: 'a.jpg',
      ),
      Message(
        id: '2',
        senderId: 'me',
        createdAt: old,
        kind: MessageKind.image,
        mediaPath: 'b.jpg',
      ),
      Message(
        id: '3',
        senderId: 'me',
        createdAt: DateTime.now(),
        kind: MessageKind.voice,
        mediaPath: 'c.m4a',
        deleted: true,
      ),
    ]);
    expect([for (final m in media.photos) m.id], ['1']);
    expect(media.voices, isEmpty);
  });

  testWidgets('Crear abre el editor a pantalla completa, sin barra', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.text('Crear'));
    await tester.pumpAndSettle();
    expect(find.text('Nueva publicación'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Tu historia'), findsOneWidget);
  });

  testWidgets('"Escuchando ahora" en el perfil y se avisa al reproducir', (
    tester,
  ) async {
    social.nowPlayingOf['sis'] = song;
    final c = await start(tester, at: '/social/u/sis');
    expect(find.text('Escuchando ahora'), findsOneWidget);
    expect(find.text('Canción luciernagas · Milo J'), findsOneWidget);

    await c.read(playerProvider.notifier).playTracks([song]);
    await tester.pump(const Duration(seconds: 4));
    expect(social.nowPlayingOf['me'], song);
  });

  test('"Escuchando ahora" caduca si no se actualiza', () {
    final now = DateTime.utc(2026, 12, 14, 12);
    final row = {
      'now_playing': song.toJson(),
      'now_playing_at': now
          .subtract(const Duration(minutes: 5))
          .toIso8601String(),
    };
    expect(nowPlayingFrom(row, now), song);
    expect(nowPlayingFrom(row, now.add(const Duration(minutes: 20))), isNull);
    expect(nowPlayingFrom({'now_playing': null}, now), isNull);
  });

  testWidgets('la campana muestra la Actividad y la marca como vista', (
    tester,
  ) async {
    social.activity.add(
      AppNotification(
        id: 'n1',
        kind: 'follow',
        actor: sister,
        createdAt: DateTime.now(),
      ),
    );
    await start(tester);
    expect(find.text('1'), findsOneWidget); // puntito de la campana
    await tester.tap(find.byTooltip('Actividad'));
    await tester.pumpAndSettle();
    expect(find.textContaining('empezó a seguirte'), findsOneWidget);
    expect(social.activityRead, isTrue);

    await tester.tap(find.textContaining('empezó a seguirte'));
    await tester.pumpAndSettle();
    expect(find.text('@hermana'), findsWidgets);
  });

  testWidgets('silenciar un chat desde Info del chat', (tester) async {
    await start(tester, at: '/social/u/sis');
    await tester.tap(find.text('Mensaje'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Info del chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Silenciar chat'));
    await tester.pumpAndSettle();
    expect(social.mutedChats, {'c-sis'});
  });

  testWidgets('Ajustes > Cuenta > Notificaciones apaga un tipo de aviso', (
    tester,
  ) async {
    await start(tester, at: '/ajustes');
    await tester.tap(find.text('Cuenta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notificaciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Me gusta'));
    await tester.pumpAndSettle();
    expect(social.prefs['like'], isFalse);
    expect(social.prefs['follow'], isTrue);
  });

  testWidgets('ver seguidores desde el perfil y la marca "Te sigue"', (
    tester,
  ) async {
    social.follows.add('sis');
    await start(tester, at: '/social/u/sis');
    await tester.tap(find.text('seguidores'));
    await tester.pumpAndSettle();
    expect(find.text('Seguidores'), findsOneWidget);
    expect(find.text('@farid'), findsOneWidget);
  });

  for (final width in [360.0, 300.0]) {
    testWidgets('los números del perfil no se parten a ${width.toInt()} px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width * 2, 1400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await start(tester, at: '/social/u/sis');
      final label = find.text('publicaciones');
      expect(label, findsOneWidget);
      // Una sola línea: la altura es la de un renglón.
      expect(tester.getSize(label).height, lessThan(30));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('doble toque en una publicación da me gusta', (tester) async {
    social.posts.add(
      Post(
        id: 'p1',
        author: me,
        createdAt: DateTime.now(),
        overlays: const [StoryLayer(type: 'text', text: 'Hola')],
      ),
    );
    await start(tester);
    final image = find.text('Hola');
    await tester.tap(image);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(image);
    await tester.pumpAndSettle();
    expect(social.liked, contains('p1'));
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
