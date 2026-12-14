import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/features/music/data/music_providers.dart';
import 'package:music_app/features/music/data/music_source.dart';
import 'package:music_app/features/music/player/playback_engine.dart';
import 'package:music_app/features/music/player/player_controller.dart';

import 'fakes.dart';

void main() {
  late FakeEngine engine;
  late List<Track> started;
  late ProviderContainer container;
  final a = track('a'), b = track('b'), c = track('c'), d = track('d');

  ProviderContainer make({List<Track> related = const []}) {
    engine = FakeEngine();
    started = [];
    final c = ProviderContainer(
      overrides: [
        playerDepsProvider.overrideWithValue(
          PlayerDeps(
            engine: engine,
            source: FakeSource(relatedTracks: related),
            onTrackStarted: started.add,
            random: Random(1),
          ),
        ),
      ],
    );
    c.listen(playerProvider, (_, _) {});
    addTearDown(c.dispose);
    return c;
  }

  PlayerController ctrl() => container.read(playerProvider.notifier);
  PlaybackState state() => container.read(playerProvider);

  setUp(() => container = make());

  test('reproduce una lista desde el índice elegido', () async {
    await ctrl().playTracks([a, b, c], startIndex: 1);
    expect(state().current, b);
    await pumpEventQueue();
    expect(state().isPlaying, isTrue);
    expect(engine.loaded, [b]);
    expect(started, [b]);
    expect(state().upNext, [c]);
  });

  test('cerrar detiene todo y vacía la cola', () async {
    await ctrl().playTracks([a, b, c], startIndex: 1);
    await ctrl().close();
    expect(state().current, isNull);
    expect(state().queue, isEmpty);
    expect(engine.closes, 1);
  });

  test('siguiente y anterior', () async {
    await ctrl().playTracks([a, b, c]);
    await ctrl().next();
    expect(state().current, b);
    await ctrl().previous();
    expect(state().current, a);
  });

  test('anterior reinicia la canción si va más de 3 segundos', () async {
    await ctrl().playTracks([a, b]);
    await ctrl().next();
    engine.positionCtrl.add(const Duration(seconds: 10));
    await ctrl().previous();
    expect(state().current, b);
    expect(engine.seeks.last, Duration.zero);
  });

  test(
    'al terminar pasa a la siguiente; sin repetir se detiene al final',
    () async {
      await ctrl().playTracks([a, b]);
      engine.statusCtrl.add(EngineStatus.ended);
      await pumpEventQueue();
      expect(state().current, b);
      engine.statusCtrl.add(EngineStatus.ended);
      await pumpEventQueue();
      expect(state().current, b);
      expect(engine.loaded, [a, b]);
    },
  );

  test('un "terminó" repetido avanza solo una canción', () async {
    await ctrl().playTracks([a, b, c]);
    engine.statusCtrl
      ..add(EngineStatus.ended)
      ..add(EngineStatus.ended);
    await pumpEventQueue();
    expect(state().current, b);
    expect(engine.loaded, [a, b]);
  });

  test('repetir todo vuelve al inicio; repetir una repite la misma', () async {
    await ctrl().playTracks([a, b]);
    ctrl().cycleRepeat(); // todo
    await ctrl().next();
    await ctrl().next();
    expect(state().current, a);

    ctrl().cycleRepeat(); // una
    expect(state().repeat, LoopMode.one);
    engine.statusCtrl.add(EngineStatus.ended);
    await pumpEventQueue();
    expect(state().current, a);
    expect(engine.seeks.last, Duration.zero);
  });

  test(
    'aleatorio mezcla solo lo que viene y luego restaura el orden',
    () async {
      await ctrl().playTracks([a, b, c, d], startIndex: 1);
      ctrl().toggleShuffle();
      expect(state().current, b);
      expect(state().queue.sublist(0, 2), [a, b]);
      expect(state().upNext.toSet(), {c, d});

      ctrl().toggleShuffle();
      expect(state().queue, [a, b, c, d]);
      expect(state().current, b);
    },
  );

  test('una canción suelta llena la cola con parecidas', () async {
    container = make(related: [b, a, c]);
    await ctrl().playTrack(a);
    expect(state().queue, [a, b, c]);
  });

  test('reproducir a continuación y agregar a la cola', () async {
    await ctrl().playTracks([a, b]);
    ctrl().playNext(c);
    ctrl().addToQueue(d);
    expect(state().queue, [a, c, b, d]);
    expect(state().current, a);
  });

  test('temporizador de sueño pausa a los minutos indicados', () {
    fakeAsync((async) {
      ctrl().playTracks([a]);
      async.flushMicrotasks();
      ctrl().setSleepTimer(const Duration(minutes: 15));
      expect(state().hasSleepTimer, isTrue);
      async.elapse(const Duration(minutes: 14));
      expect(engine.pauses, 0);
      async.elapse(const Duration(minutes: 1));
      expect(engine.pauses, 1);
      expect(state().hasSleepTimer, isFalse);
    });
  });

  test('temporizador "fin de la canción" no pasa a la siguiente', () async {
    await ctrl().playTracks([a, b]);
    ctrl().sleepAtEndOfTrack();
    engine.statusCtrl.add(EngineStatus.ended);
    await pumpEventQueue();
    expect(state().current, a);
    expect(state().hasSleepTimer, isFalse);
  });

  test('siguiente/anterior desde la notificación', () async {
    await ctrl().playTracks([a, b, c]);
    engine.skipsCtrl.add(1);
    await pumpEventQueue();
    expect(state().current, b);
    engine.skipsCtrl.add(-1);
    await pumpEventQueue();
    expect(state().current, a);
  });
}
