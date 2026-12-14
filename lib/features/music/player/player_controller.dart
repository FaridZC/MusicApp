import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/music_providers.dart';
import '../data/music_source.dart';
import 'playback_engine.dart';

enum LoopMode { off, all, one }

class PlaybackState {
  const PlaybackState({
    this.queue = const [],
    this.index = -1,
    this.isPlaying = false,
    this.isBuffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.shuffle = false,
    this.repeat = LoopMode.off,
    this.sleepAt,
    this.sleepTotal,
    this.sleepAtEndOfTrack = false,
    this.expanded = false,
  });

  final List<Track> queue;
  final int index;
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration duration;
  final bool shuffle;
  final LoopMode repeat;
  final DateTime? sleepAt;

  /// Duración elegida para el temporizador (para dibujar el anillo).
  final Duration? sleepTotal;
  final bool sleepAtEndOfTrack;
  final bool expanded;

  Track? get current =>
      index >= 0 && index < queue.length ? queue[index] : null;
  List<Track> get upNext => index < 0 ? queue : queue.sublist(index + 1);
  bool get hasSleepTimer => sleepAt != null || sleepAtEndOfTrack;

  PlaybackState copyWith({
    List<Track>? queue,
    int? index,
    bool? isPlaying,
    bool? isBuffering,
    Duration? position,
    Duration? duration,
    bool? shuffle,
    LoopMode? repeat,
    DateTime? Function()? sleepAt,
    Duration? Function()? sleepTotal,
    bool? sleepAtEndOfTrack,
    bool? expanded,
  }) => PlaybackState(
    queue: queue ?? this.queue,
    index: index ?? this.index,
    isPlaying: isPlaying ?? this.isPlaying,
    isBuffering: isBuffering ?? this.isBuffering,
    position: position ?? this.position,
    duration: duration ?? this.duration,
    shuffle: shuffle ?? this.shuffle,
    repeat: repeat ?? this.repeat,
    sleepAt: sleepAt == null ? this.sleepAt : sleepAt(),
    sleepTotal: sleepTotal == null ? this.sleepTotal : sleepTotal(),
    sleepAtEndOfTrack: sleepAtEndOfTrack ?? this.sleepAtEndOfTrack,
    expanded: expanded ?? this.expanded,
  );
}

/// Cola, aleatorio, repetir y temporizador de sueño, sin importar la fuente.
class PlayerController extends Notifier<PlaybackState> {
  late PlayerDeps _deps;
  late Random _random;
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _sleepTimer;

  /// Orden original de la cola, para restaurarlo al quitar el aleatorio.
  List<Track>? _unshuffled;

  @override
  PlaybackState build() {
    _deps = ref.watch(playerDepsProvider);
    _random = _deps.random ?? Random();
    final engine = _deps.engine;
    _subs
      ..add(engine.status.listen(_onStatus))
      ..add(engine.position.listen((p) => state = state.copyWith(position: p)))
      ..add(
        engine.duration.listen((d) {
          if (state.current?.duration == null) {
            state = state.copyWith(duration: d);
          }
        }),
      );
    if (engine case final RemoteControls remote) {
      _subs
        ..add(remote.remoteSkips.listen((d) => d > 0 ? next() : previous()))
        ..add(
          remote.remoteFavorite.listen((_) async {
            final t = state.current;
            if (t != null) await _deps.toggleFavorite?.call(t);
          }),
        );
    }
    ref.onDispose(() {
      for (final s in _subs) {
        s.cancel();
      }
      _sleepTimer?.cancel();
    });
    return const PlaybackState();
  }

  // ───────── Reproducir ─────────

  /// Reproduce una lista empezando por [startIndex].
  Future<void> playTracks(List<Track> tracks, {int startIndex = 0}) async {
    if (tracks.isEmpty) return;
    _closed = null;
    _unshuffled = null;
    var queue = List<Track>.of(tracks);
    var index = startIndex;
    if (state.shuffle) {
      _unshuffled = List.of(queue);
      final first = queue.removeAt(startIndex);
      queue.shuffle(_random);
      queue = [first, ...queue];
      index = 0;
    }
    state = state.copyWith(queue: queue, index: index);
    await _loadCurrent();
  }

  /// Reproduce una canción suelta y llena la cola con canciones parecidas.
  Future<void> playTrack(Track track) async {
    await playTracks([track]);
    try {
      final related = await _deps.source.related(track, limit: 15);
      if (state.current != track) return;
      final known = state.queue.toSet();
      state = state.copyWith(
        queue: [...state.queue, ...related.where(known.add)],
      );
    } catch (_) {
      // Sin sugerencias no pasa nada: la canción ya está sonando.
    }
  }

  void playNext(Track track) {
    if (state.current == null) {
      playTrack(track);
      return;
    }
    final queue = List.of(state.queue)..remove(track);
    final at = queue.indexOf(state.current!) + 1;
    queue.insert(at, track);
    state = state.copyWith(queue: queue, index: at - 1);
  }

  void addToQueue(Track track) {
    if (state.current == null) {
      playTrack(track);
      return;
    }
    if (state.queue.contains(track)) return;
    state = state.copyWith(queue: [...state.queue, track]);
  }

  Future<void> jumpTo(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    state = state.copyWith(index: index);
    await _loadCurrent();
  }

  Future<void> togglePlay() async {
    if (state.current == null) return;
    state.isPlaying ? await _deps.engine.pause() : await _deps.engine.play();
  }

  Future<void> next() async {
    if (state.queue.isEmpty) return;
    final last = state.index >= state.queue.length - 1;
    if (last) {
      if (state.repeat == LoopMode.off) return;
      state = state.copyWith(index: 0);
    } else {
      state = state.copyWith(index: state.index + 1);
    }
    await _loadCurrent();
  }

  /// Si la canción va más de 3 segundos, vuelve al inicio; si no, a la anterior.
  Future<void> previous() async {
    if (state.current == null) return;
    if (state.position > const Duration(seconds: 3) || state.index == 0) {
      await seek(Duration.zero);
      return;
    }
    state = state.copyWith(index: state.index - 1);
    await _loadCurrent();
  }

  Future<void> seek(Duration position) async {
    state = state.copyWith(position: position);
    await _deps.engine.seek(position);
  }

  // ───────── Modos ─────────

  void toggleShuffle() {
    final current = state.current;
    if (!state.shuffle) {
      _unshuffled = List.of(state.queue);
      if (current == null) {
        state = state.copyWith(shuffle: true);
        return;
      }
      final rest = state.upNext..shuffle(_random);
      final before = state.queue.sublist(0, state.index + 1);
      state = state.copyWith(shuffle: true, queue: [...before, ...rest]);
    } else {
      final original = _unshuffled ?? state.queue;
      // Las canciones agregadas mientras estaba en aleatorio van al final.
      final restored = [
        ...original.where(state.queue.contains),
        ...state.queue.where((t) => !original.contains(t)),
      ];
      _unshuffled = null;
      state = state.copyWith(
        shuffle: false,
        queue: restored,
        index: current == null ? state.index : restored.indexOf(current),
      );
    }
  }

  void cycleRepeat() {
    state = state.copyWith(
      repeat:
          LoopMode.values[(state.repeat.index + 1) % LoopMode.values.length],
    );
  }

  // ───────── Temporizador de sueño ─────────

  void setSleepTimer(Duration duration) {
    _sleepTimer?.cancel();
    _sleepTimer = Timer(duration, _sleep);
    state = state.copyWith(
      sleepAt: () => DateTime.now().add(duration),
      sleepTotal: () => duration,
      sleepAtEndOfTrack: false,
    );
  }

  void sleepAtEndOfTrack() {
    _sleepTimer?.cancel();
    state = state.copyWith(
      sleepAt: () => null,
      sleepTotal: () => null,
      sleepAtEndOfTrack: true,
    );
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    state = state.copyWith(
      sleepAt: () => null,
      sleepTotal: () => null,
      sleepAtEndOfTrack: false,
    );
  }

  void _sleep() {
    _deps.engine.pause();
    cancelSleepTimer();
  }

  /// Pinta el corazón de la notificación según la canción actual.
  Future<void> syncFavorite() async {
    final t = state.current;
    final engine = _deps.engine;
    final check = _deps.isFavorite;
    if (t == null || check == null || engine is! RemoteControls) return;
    try {
      final fav = await check(t);
      if (state.current == t) (engine as RemoteControls).showFavorite(fav);
    } catch (_) {
      // Sin datos de favoritos el corazón queda como estaba.
    }
  }

  // ───────── Cerrar ─────────

  /// Lo que sonaba antes de cerrar, para "Deshacer".
  PlaybackState? _closed;

  /// Detiene la música, vacía la cola y quita la notificación. La barrita
  /// desaparece porque ya no hay canción actual.
  Future<void> close() async {
    if (state.current == null) return;
    _closed = state;
    _sleepTimer?.cancel();
    state = PlaybackState(shuffle: state.shuffle, repeat: state.repeat);
    await _deps.engine.close();
  }

  /// Vuelve a poner lo que sonaba antes de [close], en el mismo punto.
  Future<void> undoClose() async {
    final saved = _closed;
    if (saved == null || state.current != null) return;
    _closed = null;
    state = saved.copyWith(
      isPlaying: false,
      expanded: false,
      sleepAt: () => null,
      sleepTotal: () => null,
      sleepAtEndOfTrack: false,
    );
    await _loadCurrent();
    if (saved.position > Duration.zero) await seek(saved.position);
  }

  // ───────── Vista ─────────

  void expand() => state = state.copyWith(expanded: true);
  void collapse() => state = state.copyWith(expanded: false);

  // ───────── Interno ─────────

  Future<void> _loadCurrent() async {
    final track = state.current;
    if (track == null) return;
    state = state.copyWith(
      position: Duration.zero,
      duration: track.duration ?? Duration.zero,
      isBuffering: true,
    );
    _deps.onTrackStarted?.call(track);
    unawaited(syncFavorite());
    await _deps.engine.load(track);
  }

  void _onStatus(EngineStatus s) {
    state = state.copyWith(
      isPlaying: s == EngineStatus.playing,
      isBuffering: s == EngineStatus.buffering,
    );
    if (s == EngineStatus.ended) _onEnded();
  }

  Future<void> _onEnded() async {
    if (state.sleepAtEndOfTrack) {
      cancelSleepTimer();
      return;
    }
    if (state.repeat == LoopMode.one) {
      await seek(Duration.zero);
      await _deps.engine.play();
      return;
    }
    await next();
  }
}

final playerProvider = NotifierProvider<PlayerController, PlaybackState>(
  PlayerController.new,
);
