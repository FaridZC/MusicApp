import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_app/features/music/data/music_providers.dart';
import 'package:music_app/features/music/data/music_source.dart';
import 'package:music_app/features/music/data/youtube_direct_source.dart';
import 'package:music_app/features/music/player/player_controller.dart';
import 'package:music_app/features/music/presentation/album_screens.dart';
import 'package:music_app/features/music/presentation/music_widgets.dart';
import 'package:music_app/features/social/data/social_providers.dart';
import 'package:music_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_social.dart';
import 'fakes.dart';

const album = Album(
  id: 'OLAK5uy_album',
  title: 'Parachutes',
  artist: 'Coldplay',
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('lee un álbum de NewPipe', () {
    final a = albumFromMap({
      'type': 'album',
      'id': 'OLAK5uy_x',
      'title': 'Parachutes',
      'artist': 'Coldplay - Topic',
      'thumb': '//lh3.googleusercontent.com/abc=w120-h120-l90-rj',
      'count': 10,
    })!;
    expect(a.title, 'Parachutes');
    expect(a.trackCount, 10);
    expect(a.artworkUrl, startsWith('https://lh3.googleusercontent.com/abc='));
    expect(albumFromMap({'id': 'x'}), isNull);
  });

  Widget app() => ProviderScope(
    overrides: [
      playbackEngineProvider.overrideWithValue(FakeEngine()),
      musicSourceProvider.overrideWithValue(
        FakeAlbumSource(
          top: [track('a')],
          album: album,
          albumSongs: [track('a'), track('b')],
        ),
      ),
      socialRepositoryProvider.overrideWithValue(FakeSocialRepository()),
    ],
    child: const MusicApp(),
  );

  testWidgets('"Ir al álbum" abre el álbum y se puede reproducir', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MusicApp)),
    );

    // Menú de una canción: "Ir al álbum". Los accesos a Favoritos y listas
    // empujan las canciones hacia abajo: primero se desplaza hasta la canción.
    await tester.scrollUntilVisible(
      find.byType(TrackTile).first,
      300,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.drag(
      find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(TrackTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ir al álbum'));
    await tester.pumpAndSettle();

    expect(find.byType(AlbumScreen), findsOneWidget);
    expect(find.text('Parachutes'), findsOneWidget);
    expect(find.text('2 canciones · 6:00'), findsOneWidget);

    await tester.tap(find.text('Reproducir'));
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).queue, [track('a'), track('b')]);
  });

  testWidgets('la búsqueda muestra la sección Álbumes', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'parachutes');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Álbumes'),
      200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    expect(find.text('Álbumes'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('album-OLAK5uy_album')));
    await tester.pumpAndSettle();
    expect(find.byType(AlbumScreen), findsOneWidget);
  });
}
