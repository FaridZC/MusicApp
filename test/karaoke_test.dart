import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/features/music/karaoke/karaoke_controller.dart';
import 'package:music_app/features/music/karaoke/separator.dart';
import 'package:music_app/features/music/karaoke/wav.dart';

import 'fakes.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('karaoke'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> writeWav(String path, double left, double right, int n) async {
    final w = await WavWriter.create(path, sampleRate: 8000, channels: 2);
    // En dos partes, como lo hace la separación.
    await w.write([
      Float32List(n ~/ 2)..fillRange(0, n ~/ 2, left),
      Float32List(n ~/ 2)..fillRange(0, n ~/ 2, right),
    ]);
    await w.write([
      Float32List(n - n ~/ 2)..fillRange(0, n - n ~/ 2, left),
      Float32List(n - n ~/ 2)..fillRange(0, n - n ~/ 2, right),
    ]);
    await w.close();
  }

  test('separar en segundo plano no se rompe si el aviso de avance guarda '
      'cosas que no pasan a otro isolate (como el controlador)', () async {
    // Un ReceivePort no se puede mandar a otro isolate: si la separación
    // arrastrara el aviso de avance, fallaría antes de empezar.
    final unsendable = ReceivePort();
    addTearDown(unsendable.close);
    final dir = await Directory.systemTemp.createTemp('karaoke');
    addTearDown(() => dir.delete(recursive: true));
    final job = SeparationJob(
      input: '${dir.path}/no_existe.wav',
      vocalsOut: '${dir.path}/v.wav',
      musicOut: '${dir.path}/m.wav',
      vocalsModel: 'v.onnx',
      accompanimentModel: 'a.onnx',
      library: '${dir.path}/no_existe.so',
    );
    Object? error;
    try {
      await separateInBackground(
        job,
        onProgress: (p) => unsendable.sendPort.send(p),
      );
    } catch (e) {
      error = e;
    }
    expect(error, isNotNull);
    expect('$error', isNot(contains('isolate message')));
  });

  test('WAV: se escribe por partes y se lee por partes', () async {
    final path = '${dir.path}/a.wav';
    await writeWav(path, 0.5, -0.25, 1000);
    final r = await WavReader.open(path);
    expect(r.sampleRate, 8000);
    expect(r.channels, 2);
    expect(r.frames, 1000);
    final part = await r.read(990, 50); // pide de más al final
    expect(part.first.length, 10);
    expect(part[0].first, closeTo(0.5, 0.001));
    expect(part[1].first, closeTo(-0.25, 0.001));
    await r.close();
  });

  test('la mezcla baja la voz al volumen elegido', () async {
    final voz = '${dir.path}/voz.wav';
    final musica = '${dir.path}/musica.wav';
    final out = '${dir.path}/mezcla.wav';
    await writeWav(voz, 0.4, 0.4, 20000);
    await writeWav(musica, 0.2, 0.1, 20000);
    await mixInBackground(
      vocalsWav: voz,
      musicWav: musica,
      voice: 0.25,
      out: out,
    );
    final r = await WavReader.open(out);
    expect(r.frames, 20000);
    final s = await r.read(15000, 1);
    expect(s[0].first, closeTo(0.2 + 0.4 * 0.25, 0.001));
    expect(s[1].first, closeTo(0.1 + 0.4 * 0.25, 0.001));
    await r.close();
  });

  test('cada canción tiene su carpeta sin caracteres raros', () {
    expect(karaokeKey(track('a b/c')), 'fake_a_b_c');
  });

  test('fuera de Android el karaoke no aparece', () {
    expect(KaraokeController.supported, isFalse);
  });

  test('los tiempos de preparación se muestran en minutos', () {
    const t = KaraokeTimes({
      'leer': Duration(seconds: 4),
      'separar': Duration(seconds: 75),
      'guardar': Duration(seconds: 9),
    });
    expect(t.total, const Duration(seconds: 88));
    expect(KaraokeTimes.format(t.total), '1:28');
    expect(
      t.toString(),
      'leer 0:04 · separar 1:15 · guardar 0:09 · total 1:28',
    );
    expect(t.detail, 'leer 0:04 · separar 1:15 · guardar 0:09');
  });
}
