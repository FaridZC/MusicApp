import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'wav.dart';

// ───────── Enlaces con sherpa-onnx (C API, separación de fuentes) ─────────
//
// La librería nativa (libsherpa-onnx-c-api.so + onnxruntime) viene en los
// paquetes sherpa_onnx_android_*. Aquí solo se usan las funciones de
// separación (Spleeter 2 pistas: voz y música).

final class _SpleeterConfig extends Struct {
  external Pointer<Utf8> vocals;
  external Pointer<Utf8> accompaniment;
}

final class _UvrConfig extends Struct {
  external Pointer<Utf8> model;
}

final class _ModelConfig extends Struct {
  external _SpleeterConfig spleeter;
  external _UvrConfig uvr;
  @Int32()
  external int numThreads;
  @Int32()
  external int debug;
  external Pointer<Utf8> provider;
}

final class _Config extends Struct {
  external _ModelConfig model;
}

final class _Stem extends Struct {
  external Pointer<Pointer<Float>> samples;
  @Int32()
  external int numChannels;
  @Int32()
  external int n;
}

final class _Output extends Struct {
  external Pointer<_Stem> stems;
  @Int32()
  external int numStems;
  @Int32()
  external int sampleRate;
}

typedef _CreateC = Pointer<Void> Function(Pointer<_Config>);
typedef _DestroyC = Void Function(Pointer<Void>);
typedef _DestroyD = void Function(Pointer<Void>);
typedef _ProcessC = Pointer<_Output> Function(
  Pointer<Void>,
  Pointer<Pointer<Float>>,
  Int32,
  Int32,
  Int32,
);
typedef _ProcessD = Pointer<_Output> Function(
  Pointer<Void>,
  Pointer<Pointer<Float>>,
  int,
  int,
  int,
);
typedef _DestroyOutC = Void Function(Pointer<_Output>);
typedef _DestroyOutD = void Function(Pointer<_Output>);

/// Separa voz y música con el modelo Spleeter de sherpa-onnx.
class Spleeter {
  Spleeter._(this._lib, this._handle);

  final DynamicLibrary _lib;
  final Pointer<Void> _handle;

  /// Carga el modelo. [library] sirve para las pruebas (en Android se busca
  /// la librería por su nombre).
  factory Spleeter.load({
    required String vocalsModel,
    required String accompanimentModel,
    String library = 'libsherpa-onnx-c-api.so',
    int threads = 2,
  }) {
    final lib = DynamicLibrary.open(library);
    final create = lib.lookupFunction<_CreateC, _CreateC>(
      'SherpaOnnxCreateOfflineSourceSeparation',
    );
    final config = calloc<_Config>();
    final vocals = vocalsModel.toNativeUtf8();
    final acc = accompanimentModel.toNativeUtf8();
    final empty = ''.toNativeUtf8();
    final cpu = 'cpu'.toNativeUtf8();
    try {
      config.ref.model.spleeter.vocals = vocals;
      config.ref.model.spleeter.accompaniment = acc;
      config.ref.model.uvr.model = empty;
      config.ref.model.numThreads = threads;
      config.ref.model.debug = 0;
      config.ref.model.provider = cpu;
      final handle = create(config);
      if (handle == nullptr) {
        throw StateError('No se pudo cargar el modelo de karaoke');
      }
      return Spleeter._(lib, handle);
    } finally {
      calloc
        ..free(vocals)
        ..free(acc)
        ..free(empty)
        ..free(cpu)
        ..free(config);
    }
  }

  late final _process = _lib.lookupFunction<_ProcessC, _ProcessD>(
    'SherpaOnnxOfflineSourceSeparationProcess',
  );
  late final _destroyOutput = _lib.lookupFunction<_DestroyOutC, _DestroyOutD>(
    'SherpaOnnxDestroySourceSeparationOutput',
  );
  late final _destroy = _lib.lookupFunction<_DestroyC, _DestroyD>(
    'SherpaOnnxDestroyOfflineSourceSeparation',
  );

  /// Separa un trozo estéreo. Devuelve (voz, música, frecuencia de salida),
  /// cada una con una lista por canal.
  (List<Float32List>, List<Float32List>, int) process(
    List<Float32List> channels,
    int sampleRate,
  ) {
    // Spleeter necesita 2 canales: si es mono, se duplica.
    final input = channels.length >= 2
        ? channels.sublist(0, 2)
        : [channels.first, channels.first];
    final n = input.first.length;
    final ptrs = calloc<Pointer<Float>>(2);
    final buffers = <Pointer<Float>>[];
    try {
      for (var c = 0; c < 2; c++) {
        final buf = calloc<Float>(n);
        buf.asTypedList(n).setAll(0, input[c]);
        buffers.add(buf);
        ptrs[c] = buf;
      }
      final out = _process(_handle, ptrs, 2, n, sampleRate);
      if (out == nullptr) throw StateError('Falló la separación');
      try {
        List<Float32List> stem(int i) {
          final s = out.ref.stems[i];
          return [
            for (var c = 0; c < s.numChannels; c++)
              Float32List.fromList(s.samples[c].asTypedList(s.n)),
          ];
        }

        // Orden de Spleeter: 0 = voz, 1 = acompañamiento.
        return (stem(0), stem(1), out.ref.sampleRate);
      } finally {
        _destroyOutput(out);
      }
    } finally {
      for (final b in buffers) {
        calloc.free(b);
      }
      calloc.free(ptrs);
    }
  }

  void dispose() => _destroy(_handle);
}

/// Pedido para separar un archivo en un isolate aparte.
class SeparationJob {
  const SeparationJob({
    required this.input,
    required this.vocalsOut,
    required this.musicOut,
    required this.vocalsModel,
    required this.accompanimentModel,
    this.library = 'libsherpa-onnx-c-api.so',
    this.threads = 2,
    this.growing = false,
    this.expectedSeconds,
  });

  /// [input] todavía se está escribiendo (Kotlin lo decodifica a la vez):
  /// se separa lo que ya está y se espera el resto. Termina cuando aparece
  /// `<input>.done`; si el archivo desaparece, la lectura falló.
  final bool growing;

  /// Duración aproximada de la canción, para el avance mientras se lee.
  final int? expectedSeconds;

  /// WAV de 16 bits de la canción original.
  final String input;

  /// WAV de salida: solo la voz y solo la música.
  final String vocalsOut;
  final String musicOut;
  final String vocalsModel;
  final String accompanimentModel;
  final String library;
  final int threads;
}

/// Trozo de audio que se separa cada vez (segundos) y cuánto se solapan los
/// trozos para que no se noten los cortes.
const _chunkSeconds = 20;
const _overlapSeconds = 1;

/// Separa [job.input] en voz y música, por trozos (poca memoria). Avisa el
/// avance (0-1) con [onProgress]. Pensado para correr en un isolate.
Future<void> separateFile(
  SeparationJob job, {
  void Function(double progress)? onProgress,
}) async {
  final reader = job.growing
      ? await _openGrowing(job.input)
      : await WavReader.open(job.input);
  // Total de muestras: se sabe al terminar de leer (enseguida si no crece).
  int? total = job.growing ? null : reader.frames;
  final done = File('${job.input}.done');

  /// Espera hasta que haya [want] muestras escritas (o se termine de leer)
  /// y devuelve hasta dónde se puede leer.
  Future<int> readyUpTo(int want) async {
    while (true) {
      if (total != null) return min(want, total!);
      if (await done.exists()) {
        total = await reader.available();
        continue;
      }
      if (!await File(job.input).exists()) {
        throw StateError('No se pudo leer la canción');
      }
      if (await reader.available() >= want) return want;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }

  final spleeter = Spleeter.load(
    vocalsModel: job.vocalsModel,
    accompanimentModel: job.accompanimentModel,
    library: job.library,
    threads: job.threads,
  );
  WavWriter? vocals;
  WavWriter? music;
  try {
    final rate = reader.sampleRate;
    final chunk = _chunkSeconds * rate;
    final overlap = _overlapSeconds * rate;
    // Cola del trozo anterior (ya separada) para mezclarla con el inicio
    // del siguiente.
    List<Float32List>? tailV;
    List<Float32List>? tailM;
    var start = 0;
    final guess = (job.expectedSeconds ?? 0) * rate;
    while (true) {
      final end = await readyUpTo(start + chunk + overlap);
      final take = end - start;
      if (take <= 0) break;
      final data = await reader.read(start, take);
      final (v, m, outRate) = spleeter.process(data, rate);
      vocals ??= await WavWriter.create(
        job.vocalsOut,
        sampleRate: outRate,
        channels: v.length,
      );
      music ??= await WavWriter.create(
        job.musicOut,
        sampleRate: outRate,
        channels: m.length,
      );
      // Equivalencias en la frecuencia de salida.
      final ratio = outRate / rate;
      final outOverlap = (overlap * ratio).round();
      final last = total != null && start + take >= total!;
      final keepEnd = last ? v.first.length : v.first.length - outOverlap;

      // Funde la cola anterior con el inicio de este trozo, en el mismo
      // arreglo (sin copias ni listas intermedias).
      List<Float32List> blend(List<Float32List> cur, List<Float32List>? tail) {
        if (tail == null) return cur;
        final fade = min(tail.first.length, cur.first.length);
        for (var c = 0; c < cur.length; c++) {
          final t = tail[min(c, tail.length - 1)];
          final x = cur[c];
          for (var i = 0; i < fade; i++) {
            final k = i / fade;
            x[i] = t[i] * (1 - k) + x[i] * k;
          }
        }
        return cur;
      }

      // Las colas se copian antes de fundir (el fundido cambia el arreglo).
      final nextV = last ? null : [for (final c in v) c.sublist(keepEnd)];
      final nextM = last ? null : [for (final c in m) c.sublist(keepEnd)];
      final bv = blend(v, tailV);
      final bm = blend(m, tailM);
      await vocals.write([
        for (final c in bv) Float32List.sublistView(c, 0, max(0, keepEnd)),
      ]);
      await music.write([
        for (final c in bm) Float32List.sublistView(c, 0, max(0, keepEnd)),
      ]);
      tailV = nextV;
      tailM = nextM;
      start += last ? take : chunk;
      final of = total ?? max(guess, start + chunk);
      onProgress?.call(min(1, start / of));
      if (last) break;
    }
  } finally {
    spleeter.dispose();
    await reader.close();
    await vocals?.close();
    await music?.close();
  }
}

/// Abre un WAV que Kotlin está escribiendo: espera a que tenga cabecera.
Future<WavReader> _openGrowing(String path) async {
  while (true) {
    if (!await File(path).exists()) {
      throw StateError('No se pudo leer la canción');
    }
    if (await File(path).length() >= 44) {
      try {
        return await WavReader.open(path);
      } on FormatException {
        // Todavía sin cabecera: Kotlin la escribe con el primer audio.
        if (await File('$path.done').exists()) rethrow;
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// Corre [separateFile] en otro isolate (no traba la app). [onProgress]
/// recibe el avance (0-1).
Future<void> separateInBackground(
  SeparationJob job, {
  void Function(double progress)? onProgress,
}) async {
  final port = ReceivePort();
  final sub = port.listen((m) {
    if (m is double) onProgress?.call(m);
  });
  try {
    await _separateIsolated(job, port.sendPort);
  } finally {
    await sub.cancel();
    port.close();
  }
}

// Aparte a propósito: lo que se manda al otro isolate es todo lo que la
// función "ve". Dentro de [separateInBackground] también vería el aviso de
// avance, que guarda el controlador entero y no se puede mandar.
Future<void> _separateIsolated(SeparationJob job, SendPort send) =>
    Isolate.run(() => separateFile(job, onProgress: send.send));

/// Mezcla la voz ([vocalsWav]) a un volumen [voice] (0-1) con la música
/// ([musicWav]) y lo guarda en [out]. Corre en otro isolate.
Future<void> mixInBackground({
  required String vocalsWav,
  required String musicWav,
  required double voice,
  required String out,
}) => Isolate.run(() async {
  final v = await WavReader.open(vocalsWav);
  final m = await WavReader.open(musicWav);
  final w = await WavWriter.create(
    out,
    sampleRate: m.sampleRate,
    channels: m.channels,
  );
  try {
    final step = 10 * m.sampleRate;
    final frames = min(v.frames, m.frames);
    for (var start = 0; start < frames; start += step) {
      final vs = await v.read(start, step);
      final ms = await m.read(start, step);
      for (var c = 0; c < ms.length; c++) {
        final vc = vs[min(c, vs.length - 1)];
        final mc = ms[c];
        for (var i = 0; i < mc.length && i < vc.length; i++) {
          mc[i] += vc[i] * voice;
        }
      }
      await w.write(ms);
    }
  } finally {
    await v.close();
    await m.close();
    await w.close();
  }
});

/// Borra un archivo si existe (sin errores).
Future<void> deleteQuietly(String path) async {
  try {
    final f = File(path);
    if (await f.exists()) await f.delete();
  } catch (_) {}
}
