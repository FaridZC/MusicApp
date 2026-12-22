import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/tv.dart';
import '../data/download_repository.dart';
import '../data/music_providers.dart';
import '../data/music_source.dart';
import '../player/player_controller.dart';
import 'live_voice.dart';
import 'separator.dart';

/// Modelo de IA (Spleeter, 2 pistas: voz y música) de sherpa-onnx.
const karaokeModelUrl =
    'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
    'source-separation-models/sherpa-onnx-spleeter-2stems-fp16.tar.bz2';

/// Tamaño aproximado del modelo, para el aviso.
const karaokeModelMb = 35;

/// Estado del karaoke.
class KaraokeState {
  const KaraokeState({
    this.modelReady = false,
    this.modelProgress,
    this.preparing = const {},
    this.ready = const {},
    this.activeKey,
    this.voice = 0.15,
    this.mixing = false,
    this.warned = false,
  });

  /// El modelo ya está descargado.
  final bool modelReady;

  /// Descargando el modelo (0-1), o null.
  final double? modelProgress;

  /// Canciones separándose ahora, por [Track.key], con su avance (0-1).
  final Map<String, double> preparing;

  /// Canciones ya separadas (voz y música guardadas).
  final Set<String> ready;

  /// Canción que suena en modo karaoke (null = apagado).
  final String? activeKey;

  /// Volumen de la voz en el karaoke (0 = sin voz, 1 = original).
  final double voice;

  /// Preparando la mezcla con el volumen nuevo.
  final bool mixing;

  /// Ya se mostró el aviso de rendimiento y batería.
  final bool warned;

  bool isActive(Track t) => activeKey == t.key;
  bool isReady(Track t) => ready.contains(karaokeKey(t));
  double? progressOf(Track t) => preparing[t.key];

  KaraokeState copyWith({
    bool? modelReady,
    double? Function()? modelProgress,
    Map<String, double>? preparing,
    Set<String>? ready,
    String? Function()? activeKey,
    double? voice,
    bool? mixing,
    bool? warned,
  }) => KaraokeState(
    modelReady: modelReady ?? this.modelReady,
    modelProgress: modelProgress != null ? modelProgress() : this.modelProgress,
    preparing: preparing ?? this.preparing,
    ready: ready ?? this.ready,
    activeKey: activeKey != null ? activeKey() : this.activeKey,
    voice: voice ?? this.voice,
    mixing: mixing ?? this.mixing,
    warned: warned ?? this.warned,
  );
}

/// Cuánto tardó cada paso de la última preparación.
class KaraokeTimes {
  const KaraokeTimes(this.steps);
  final Map<String, Duration> steps;

  Duration get total => steps.values.fold(Duration.zero, (a, b) => a + b);

  static String format(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  /// Detalle corto para el aviso: "leer 0:05 · separar 0:50 · guardar 0:10".
  String get detail =>
      [for (final e in steps.entries) '${e.key} ${format(e.value)}']
          .join(' · ');

  @override
  String toString() => [
    for (final e in steps.entries) '${e.key} ${format(e.value)}',
    'total ${format(total)}',
  ].join(' · ');
}

/// Nombre de carpeta de una canción (sin caracteres raros).
String karaokeKey(Track t) => t.key.replaceAll(RegExp(r'[^\w-]'), '_');

/// Por qué no se puede usar el karaoke con una canción.
enum KaraokeBlock { unsupported, notDownloaded }

final karaokeProvider = NotifierProvider<KaraokeController, KaraokeState>(
  KaraokeController.new,
);

/// Karaoke con IA: separa la voz de las canciones descargadas (una sola
/// vez por canción) y luego suena la música con la voz al volumen elegido.
class KaraokeController extends Notifier<KaraokeState> {
  static const _channel = MethodChannel('musicapp/karaoke');
  static const _warnedKey = 'karaoke.aviso';
  static const _voiceKey = 'karaoke.voz';

  /// Mezcla armada en caché (solo si la voz en vivo no se pudo usar).
  String? _mixPath;
  var _mixCount = 0;

  /// Archivo que suena en el reproductor con el karaoke encendido: la
  /// música sola (voz en vivo) o la mezcla de reserva.
  String? _playPath;

  /// Voz en vivo: el volumen cambia al instante.
  LiveVoice? _live;

  /// Hilos para la IA: 4 en celulares de 6 núcleos o más (la mayoría), 2 en
  /// los demás.
  static int get _threads => Platform.numberOfProcessors >= 6 ? 4 : 2;

  @override
  KaraokeState build() {
    unawaited(_load());
    // Al cambiar de canción, el karaoke se apaga solo.
    ref.listen(playerProvider.select((s) => s.current), (_, t) {
      onTrackChanged(t);
    });
    return const KaraokeState();
  }

  /// Solo en Android con procesador ARM (donde está el motor de IA).
  static final bool supported = _checkSupported();

  static bool _checkSupported() {
    // Usa canciones descargadas: en la TV no hay.
    if (kIsWeb || isTv || !Platform.isAndroid) return false;
    try {
      DynamicLibrary.open('libsherpa-onnx-c-api.so');
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Directory> _root() async {
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/karaoke',
    );
    await dir.create(recursive: true);
    return dir;
  }

  Future<String> _modelDir() async =>
      '${(await _root()).path}/sherpa-onnx-spleeter-2stems-fp16';

  Future<Directory> _trackDir(Track t) async =>
      Directory('${(await _root()).path}/${karaokeKey(t)}');

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final warned = prefs.getBool(_warnedKey) ?? false;
    final voice = prefs.getDouble(_voiceKey) ?? 0.15;
    if (!supported) {
      state = state.copyWith(warned: warned, voice: voice);
      return;
    }
    final model = await _modelDir();
    final modelReady =
        await File('$model/vocals.fp16.onnx').exists() &&
        await File('$model/accompaniment.fp16.onnx').exists();
    final ready = <String>{};
    await for (final e in (await _root()).list()) {
      if (e is Directory &&
          await File('${e.path}/musica.m4a').exists() &&
          await File('${e.path}/voz.m4a').exists()) {
        ready.add(e.path.split('/').last);
      }
    }
    state = state.copyWith(
      modelReady: modelReady,
      warned: warned,
      voice: voice,
      ready: ready, // por karaokeKey
    );
  }

  /// El archivo que debe sonar para [t] (la mezcla del karaoke) o null.
  String? fileFor(Track t) => state.activeKey == t.key ? _playPath : null;

  /// Qué impide usar el karaoke con [t], o null si se puede.
  KaraokeBlock? blockFor(Track t) {
    if (!supported) return KaraokeBlock.unsupported;
    if (ref.read(downloadsProvider.notifier).localAudio(t) == null) {
      return KaraokeBlock.notDownloaded;
    }
    return null;
  }

  Future<void> acceptWarning() async {
    state = state.copyWith(warned: true);
    await (await SharedPreferences.getInstance()).setBool(_warnedKey, true);
  }

  /// Descarga y descomprime el modelo (~35 MB), una sola vez.
  Future<void> downloadModel() async {
    if (state.modelReady || state.modelProgress != null) return;
    state = state.copyWith(modelProgress: () => 0);
    final root = await _root();
    final tmp = File('${root.path}/modelo.tar.bz2');
    final client = http.Client();
    try {
      final res = await client.send(
        http.Request('GET', Uri.parse(karaokeModelUrl)),
      );
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final total = res.contentLength ?? karaokeModelMb * 1024 * 1024;
      final sink = tmp.openWrite();
      var got = 0;
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        state = state.copyWith(
          modelProgress: () => (got / total).clamp(0, 0.95),
        );
      }
      await sink.close();
      await _extractModel(tmp.path, root.path);
      state = state.copyWith(modelReady: true, modelProgress: () => null);
    } catch (_) {
      state = state.copyWith(modelProgress: () => null);
      rethrow;
    } finally {
      client.close();
      await deleteQuietly(tmp.path);
    }
  }

  /// Separa la voz de [t] (que debe estar descargada). Tarda según el
  /// celular: de uno a varios minutos.
  Future<void> prepare(Track t) async {
    final key = karaokeKey(t);
    if (state.ready.contains(key) || state.preparing.containsKey(t.key)) return;
    final local = ref.read(downloadsProvider.notifier).localAudio(t);
    if (local == null) throw StateError('La canción no está descargada');
    if (!state.modelReady) await downloadModel();
    state = state.copyWith(preparing: {...state.preparing, t.key: 0});
    final dir = await _trackDir(t);
    await dir.create(recursive: true);
    final cache = (await getTemporaryDirectory()).path;
    final wav = '$cache/karaoke_${key}_original.wav';
    final vozWav = '$cache/karaoke_${key}_voz.wav';
    final musicaWav = '$cache/karaoke_${key}_musica.wav';
    final model = await _modelDir();
    void progress(double p) {
      if (!state.preparing.containsKey(t.key)) return;
      state = state.copyWith(preparing: {...state.preparing, t.key: p});
    }

    final clock = Stopwatch()..start();
    final times = <String, Duration>{};
    void lap(String name) {
      times[name] = clock.elapsed;
      clock.reset();
    }

    try {
      // Se lee (Kotlin) y se separa (Dart) a la vez: la separación va
      // tomando lo que ya está leído.
      await deleteQuietly('$wav.done');
      await File(wav).writeAsBytes(const []);
      var readTime = Duration.zero;
      final reading = _channel
          .invokeMethod('decode', {'input': local, 'output': wav})
          .then((_) => readTime = clock.elapsed);
      // Si la lectura falla, Kotlin borra el WAV y la separación se corta;
      // el error de verdad es el de la lectura.
      Object? readError;
      reading.catchError((Object e) {
        readError = e;
        return Duration.zero;
      });
      final separating = separateInBackground(
        SeparationJob(
          input: wav,
          vocalsOut: vozWav,
          musicOut: musicaWav,
          vocalsModel: '$model/vocals.fp16.onnx',
          accompanimentModel: '$model/accompaniment.fp16.onnx',
          threads: _threads,
          growing: true,
          expectedSeconds: t.duration?.inSeconds,
        ),
        onProgress: (p) => progress(p * 0.9),
      );
      try {
        await separating;
      } catch (_) {
        if (readError != null) throw readError!;
        rethrow;
      }
      await reading;
      // "leer" = hasta que Kotlin terminó; "separar" = lo que siguió después.
      times['leer'] = readTime;
      lap('separar');
      times['separar'] = times['separar']! - readTime;
      // La voz y la música se guardan a la vez (dos hilos en Kotlin).
      await Future.wait([
        _channel.invokeMethod('encode', {
          'input': vozWav,
          'output': '${dir.path}/voz.m4a',
        }),
        _channel.invokeMethod('encode', {
          'input': musicaWav,
          'output': '${dir.path}/musica.m4a',
        }),
      ]);
      lap('guardar');
      lastPrepare = KaraokeTimes(times);
      debugPrint('Karaoke ${t.key}: $lastPrepare (hilos: $_threads)');
      state = state.copyWith(ready: {...state.ready, key});
    } catch (_) {
      await dir.delete(recursive: true).catchError((_) => dir);
      rethrow;
    } finally {
      state = state.copyWith(preparing: {...state.preparing}..remove(t.key));
      for (final f in [wav, '$wav.done', vozWav, musicaWav]) {
        await deleteQuietly(f);
      }
    }
  }

  /// Arma la mezcla con la voz a [voice] y la deja lista para sonar.
  Future<void> _mix(Track t, double voice) async {
    final dir = await _trackDir(t);
    final cache = (await getTemporaryDirectory()).path;
    final key = karaokeKey(t);
    final vozWav = '$cache/karaoke_${key}_v.wav';
    final musicaWav = '$cache/karaoke_${key}_m.wav';
    final out = '$cache/karaoke_mezcla_${_mixCount++}.wav';
    try {
      await _channel.invokeMethod('decode', {
        'input': '${dir.path}/voz.m4a',
        'output': vozWav,
      });
      await _channel.invokeMethod('decode', {
        'input': '${dir.path}/musica.m4a',
        'output': musicaWav,
      });
      await mixInBackground(
        vocalsWav: vozWav,
        musicWav: musicaWav,
        voice: voice,
        out: out,
      );
    } finally {
      await deleteQuietly(vozWav);
      await deleteQuietly(musicaWav);
    }
    final old = _mixPath;
    _mixPath = out;
    if (old != null) unawaited(_deleteLater(old));
  }

  Future<void> _deleteLater(String path) async {
    // Espera a que el reproductor suelte el archivo anterior.
    await Future<void>.delayed(const Duration(seconds: 5));
    await deleteQuietly(path);
  }

  /// Tiempos de la última preparación (para saber qué tarda más).
  KaraokeTimes? lastPrepare;

  /// Enciende el karaoke en la canción que suena: la música sola en el
  /// reproductor y la voz en vivo encima. Si la voz en vivo falla, arma la
  /// mezcla como antes.
  Future<void> enable(Track t) async {
    state = state.copyWith(mixing: true);
    try {
      final dir = await _trackDir(t);
      final main = ref.read(backgroundAudioProvider)?.player;
      if (main != null) {
        _playPath = '${dir.path}/musica.m4a';
        state = state.copyWith(activeKey: () => t.key);
        await ref.read(playerProvider.notifier).reloadCurrent();
        try {
          final live = _live ??= LiveVoice(main);
          await live.start('${dir.path}/voz.m4a', state.voice);
          return;
        } catch (e) {
          debugPrint('Karaoke: sin voz en vivo ($e), se arma la mezcla');
          await _stopLive();
        }
      }
      await _mix(t, state.voice);
      _playPath = _mixPath;
      state = state.copyWith(activeKey: () => t.key);
      await ref.read(playerProvider.notifier).reloadCurrent();
    } finally {
      state = state.copyWith(mixing: false);
    }
  }

  /// Cambia el volumen de la voz. Con la voz en vivo se oye al instante
  /// (sirve mientras se arrastra el control); con la mezcla de reserva la
  /// vuelve a armar. [save] lo guarda para la próxima vez.
  Future<void> setVoice(double voice, {bool save = true}) async {
    state = state.copyWith(voice: voice);
    if (save) {
      unawaited(
        SharedPreferences.getInstance().then(
          (p) => p.setDouble(_voiceKey, voice),
        ),
      );
    }
    final key = state.activeKey;
    final current = ref.read(playerProvider).current;
    if (key == null || current == null || current.key != key) return;
    final live = _live;
    if (live != null && live.running) {
      await live.setVolume(voice);
      return;
    }
    if (!save) return; // Mezcla de reserva: solo al soltar el control.
    state = state.copyWith(mixing: true);
    try {
      await _mix(current, voice);
      _playPath = _mixPath;
      await ref.read(playerProvider.notifier).reloadCurrent();
    } finally {
      state = state.copyWith(mixing: false);
    }
  }

  /// La voz en vivo está sonando (el control cambia el volumen al instante).
  bool get liveVoice => _live?.running ?? false;

  Future<void> _stopLive() async {
    final live = _live;
    _live = null;
    await live?.stop();
  }

  /// Apaga el karaoke y vuelve a la canción original.
  Future<void> disable() async {
    if (state.activeKey == null) return;
    state = state.copyWith(activeKey: () => null);
    await _stopLive();
    _playPath = null;
    await ref.read(playerProvider.notifier).reloadCurrent();
    final old = _mixPath;
    _mixPath = null;
    if (old != null) unawaited(_deleteLater(old));
  }

  /// Mezcla que suena ahora (para no borrarla al vaciar la caché).
  String? get mixPath => _mixPath;

  /// Carpeta del karaoke (modelo + una carpeta por canción separada).
  Future<Directory> folder() => _root();

  /// Ruta de la carpeta del modelo.
  Future<String> modelFolder() => _modelDir();

  /// Borra las pistas separadas de una canción (por [karaokeKey]).
  Future<void> removeTrack(String key) async {
    final current = ref.read(playerProvider).current;
    if (current != null && karaokeKey(current) == key) await disable();
    final dir = Directory('${(await _root()).path}/$key');
    if (await dir.exists()) await dir.delete(recursive: true);
    state = state.copyWith(ready: {...state.ready}..remove(key));
  }

  /// Borra el modelo de IA (se vuelve a descargar al usar el karaoke).
  Future<void> removeModel() async {
    await disable();
    final dir = Directory(await _modelDir());
    if (await dir.exists()) await dir.delete(recursive: true);
    state = state.copyWith(modelReady: false);
  }

  /// Borra todo lo del karaoke: modelo y canciones separadas.
  Future<void> removeAll() async {
    await disable();
    final root = await _root();
    if (await root.exists()) await root.delete(recursive: true);
    state = state.copyWith(modelReady: false, ready: {});
  }

  /// Si cambió la canción, el karaoke se apaga solo.
  void onTrackChanged(Track? t) {
    if (state.activeKey != null && t?.key != state.activeKey) {
      state = state.copyWith(activeKey: () => null);
      _playPath = null;
      unawaited(_stopLive());
      final old = _mixPath;
      _mixPath = null;
      if (old != null) unawaited(_deleteLater(old));
    }
  }
}

/// Descomprime el modelo en otro isolate. Es una función aparte para que al
/// otro isolate solo vayan las dos rutas (no el controlador).
Future<void> _extractModel(String path, String out) => Isolate.run(() {
  final tar = BZip2Decoder().decodeBytes(File(path).readAsBytesSync());
  for (final f in TarDecoder().decodeBytes(tar)) {
    if (!f.isFile) continue;
    final file = File('$out/${f.name}')..createSync(recursive: true);
    file.writeAsBytesSync(f.content);
  }
});
