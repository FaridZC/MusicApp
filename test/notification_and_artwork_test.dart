import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/features/music/data/artwork.dart';
import 'package:music_app/features/music/data/music_providers.dart';
import 'package:music_app/features/music/data/music_source.dart';
import 'package:music_app/features/music/player/player_controller.dart';

import 'fakes.dart';

void main() {
  group('portadas', () {
    test('pide la portada de YouTube Music al tamaño justo', () {
      expect(
        sizedArtwork(
          'https://lh3.googleusercontent.com/abc=w60-h60-l90-rj',
          500,
        ),
        'https://lh3.googleusercontent.com/abc=w544-h544-l90-rj',
      );
    });

    test('pide la portada de Apple y Deezer al tamaño justo', () {
      expect(
        sizedArtwork(
          'https://is1-ssl.mzstatic.com/image/thumb/x/100x100bb.jpg',
          1000,
        ),
        'https://is1-ssl.mzstatic.com/image/thumb/x/1000x1000bb.jpg',
      );
      expect(
        sizedArtwork(
          'https://e-cdns-images.dzcdn.net/images/cover/h/1000x1000-000000-80-0-0.jpg',
          100,
        ),
        'https://e-cdns-images.dzcdn.net/images/cover/h/120x120-000000-80-0-0.jpg',
      );
    });

    test('no toca otras direcciones', () {
      const url = 'https://i.ytimg.com/vi/x/mqdefault.jpg';
      expect(sizedArtwork(url, 200), url);
    });

    test('reconoce la misma canción aunque cambien tildes y paréntesis', () {
      expect(
        sameSong(
          'Algo Mejor Que Hacer (Remasterizado)',
          'El Cuarteto De Nos',
          'Algo mejor que hacer',
          'El Cuarteto de Nos',
        ),
        isTrue,
      );
      expect(sameSong('Gil', 'Milo J, Trueno', 'Gil', 'Milo j'), isTrue);
      expect(sameSong('Gil', 'Milo J', 'Otra canción', 'Milo J'), isFalse);
      expect(sameSong('Gil', 'Milo J', 'Gil', 'Otro artista'), isFalse);
    });

    test('quita tildes al comparar', () {
      expect(normalizeName('Canción  Ñandú (Live)'), 'cancion nandu');
    });
  });

  group('corazón de la notificación', () {
    late FakeEngine engine;
    late Set<Track> favorites;
    late ProviderContainer container;

    setUp(() {
      engine = FakeEngine();
      favorites = {};
      container = ProviderContainer(
        overrides: [
          playerDepsProvider.overrideWithValue(
            PlayerDeps(
              engine: engine,
              source: FakeSource(),
              isFavorite: (t) async => favorites.contains(t),
              toggleFavorite: (t) async =>
                  favorites.remove(t) || favorites.add(t),
            ),
          ),
        ],
      );
      container.listen(playerProvider, (_, _) {});
      addTearDown(container.dispose);
    });

    test('se pinta según la canción que suena', () async {
      final a = track('a'), b = track('b');
      favorites.add(b);
      final player = container.read(playerProvider.notifier);
      await player.playTracks([a, b]);
      await pumpEventQueue();
      expect(engine.shownFavorite, isFalse);
      await player.next();
      await pumpEventQueue();
      expect(engine.shownFavorite, isTrue);
    });

    test('tocarlo guarda la canción en Favoritos', () async {
      final a = track('a');
      final player = container.read(playerProvider.notifier);
      await player.playTracks([a]);
      engine.favoriteCtrl.add(null);
      await pumpEventQueue();
      expect(favorites, contains(a));
    });
  });

  test('el temporizador recuerda la duración elegida (para el anillo)', () {
    final container = ProviderContainer(
      overrides: [
        playerDepsProvider.overrideWithValue(
          PlayerDeps(engine: FakeEngine(), source: FakeSource()),
        ),
      ],
    );
    addTearDown(container.dispose);
    final player = container.read(playerProvider.notifier);
    player.setSleepTimer(const Duration(minutes: 30));
    expect(
      container.read(playerProvider).sleepTotal,
      const Duration(minutes: 30),
    );
    player.cancelSleepTimer();
    expect(container.read(playerProvider).sleepTotal, isNull);
  });
}
