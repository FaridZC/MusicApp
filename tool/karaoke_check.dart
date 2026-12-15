// ignore_for_file: avoid_print
// Prueba manual (no es parte de la app): separa un WAV con la librería de
// sherpa-onnx de escritorio. Uso:
//   dart run tool/karaoke_check.dart <lib.so> <modelos> <entrada.wav> <salida>
import 'package:music_app/features/music/karaoke/separator.dart';
import 'package:music_app/features/music/karaoke/wav.dart';

Future<void> main(List<String> args) async {
  final sw = Stopwatch()..start();
  await separateInBackground(
    SeparationJob(
      input: args[2],
      vocalsOut: '${args[3]}/voz.wav',
      musicOut: '${args[3]}/musica.wav',
      vocalsModel: '${args[1]}/vocals.fp16.onnx',
      accompanimentModel: '${args[1]}/accompaniment.fp16.onnx',
      library: args[0],
    ),
    onProgress: (p) => print('avance ${(p * 100).round()} %'),
  );
  print('separado en ${sw.elapsed}');
  await mixInBackground(
    vocalsWav: '${args[3]}/voz.wav',
    musicWav: '${args[3]}/musica.wav',
    voice: 0.2,
    out: '${args[3]}/mezcla.wav',
  );
  for (final f in ['voz', 'musica', 'mezcla']) {
    final r = await WavReader.open('${args[3]}/$f.wav');
    print(
      '$f: ${r.sampleRate} Hz, ${r.channels} canales, ${r.frames / r.sampleRate} s',
    );
    await r.close();
  }
}
