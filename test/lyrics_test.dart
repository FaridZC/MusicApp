import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_app/features/music/data/lyrics.dart';
import 'package:music_app/features/music/data/music_providers.dart';
import 'package:music_app/features/music/data/music_source.dart';
import 'package:music_app/features/music/player/lyrics_screen.dart';
import 'package:music_app/features/music/player/lyrics_share.dart';
import 'package:music_app/features/social/presentation/create_screen.dart';
import 'package:music_app/features/music/player/player_controller.dart';
import 'package:music_app/features/social/data/social_providers.dart';
import 'package:music_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_social.dart';
import 'fakes.dart';

const song = Track(
  source: 'youtube',
  sourceId: 'x',
  title: 'Yellow',
  artist: 'Coldplay',
  duration: Duration(seconds: 269),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('lee letras LRC con varias marcas y pausas', () {
    final lines = parseLrc(
      '[ar:Coldplay]\n'
      '[00:12.50]Look at the stars\n'
      '[00:17.2]Look how they shine for you\n'
      '[00:30.00][01:10.00]And everything you do\n'
      '[00:40.00]\n'
      '[00:41.00]\n'
      '[00:45.123]Yeah',
    );
    expect(
      [for (final l in lines) l.text],
      [
        'Look at the stars',
        'Look how they shine for you',
        'And everything you do',
        '',
        'Yeah',
        'And everything you do',
      ],
    );
    expect(lines[1].time, const Duration(seconds: 17, milliseconds: 200));
    expect(lines[4].time, const Duration(seconds: 45, milliseconds: 123));
  });

  test('sabe qué línea suena', () {
    final l = Lyrics(lines: parseLrc('[00:10.00]a\n[00:20.00]b'), synced: true);
    expect(l.lineAt(const Duration(seconds: 5)), -1);
    expect(l.lineAt(const Duration(seconds: 10)), 0);
    expect(l.lineAt(const Duration(seconds: 25)), 1);
  });

  test('busca en LRCLIB: exacta y, si no, la búsqueda libre', () async {
    final asked = <String>[];
    final client = MockClient((req) async {
      asked.add(req.url.path);
      if (req.url.path == '/api/get') return http.Response('', 404);
      return http.Response(
        jsonEncode([
          {
            'trackName': 'Yellow',
            'artistName': 'Otro',
            'duration': 269,
            'syncedLyrics': '[00:01.00]no',
          },
          {
            'trackName': 'Yellow',
            'artistName': 'Coldplay',
            'duration': 268,
            'plainLyrics': 'solo texto',
          },
          {
            'trackName': 'Yellow (Live)',
            'artistName': 'Coldplay',
            'duration': 270,
            'syncedLyrics': '[00:01.00]Look at the stars',
          },
        ]),
        200,
      );
    });
    final lyrics = await LyricsService(client: client).find(song);
    expect(asked, ['/api/get', '/api/search']);
    expect(lyrics?.synced, isTrue);
    expect(lyrics?.lines.single.text, 'Look at the stars');
  });

  testWidgets('el botón Letra abre la letra sincronizada', (tester) async {
    final lyrics = Lyrics(
      lines: parseLrc('[00:00.00]Primera línea\n[00:05.00]Segunda línea'),
      synced: true,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(FakeEngine()),
          musicSourceProvider.overrideWithValue(FakeSource(top: [song])),
          socialRepositoryProvider.overrideWithValue(FakeSocialRepository()),
          lyricsProvider.overrideWith((ref, t) async => lyrics),
        ],
        child: const MusicApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );
    await container.read(playerProvider.notifier).playTracks([song]);
    container.read(playerProvider.notifier).expand();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Letra'));
    await tester.pumpAndSettle();
    expect(find.byType(LyricsScreen), findsOneWidget);
    expect(find.text('Primera línea'), findsOneWidget);

    // Tocar una línea salta a esa parte de la canción.
    await tester.tap(find.text('Segunda línea'));
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).position, const Duration(seconds: 5));

    // Compartir: se eligen líneas y se arma la tarjeta.
    await tester.tap(find.byTooltip('Compartir letra'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Segunda línea'));
    await tester.pump();
    await tester.tap(find.text('Compartir (1/5)'));
    await tester.pumpAndSettle();
    expect(find.byType(LyricsCard), findsOneWidget);
    expect(find.text('Aplicación externa'), findsOneWidget);
    // La tarjeta se convierte en imagen (trabajo real, fuera del reloj falso).
    await tester.tap(find.text('Dentro de la app'));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byType(CreatePostScreen).evaluate().isNotEmpty) break;
    }
    await tester.pump(const Duration(milliseconds: 500));
    final create = tester.widget<CreatePostScreen>(
      find.byType(CreatePostScreen),
    );
    expect(create.startWithStory, isTrue);
    expect(create.initialImage?.ext, 'png');
    expect(create.initialImage!.bytes, isNotEmpty);
  });

  testWidgets('se puede cerrar la letra', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(FakeEngine()),
          musicSourceProvider.overrideWithValue(FakeSource(top: [song])),
          socialRepositoryProvider.overrideWithValue(FakeSocialRepository()),
          lyricsProvider.overrideWith((ref, t) async => null),
        ],
        child: const MusicApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );
    await container.read(playerProvider.notifier).playTracks([song]);
    container.read(playerProvider.notifier).expand();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Letra'));
    await tester.pumpAndSettle();
    expect(find.text('Letra no disponible'), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar letra'));
    await tester.pumpAndSettle();
    expect(find.byType(LyricsScreen), findsNothing);
  });
}
