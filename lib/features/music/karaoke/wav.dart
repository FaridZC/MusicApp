import 'dart:io';
import 'dart:typed_data';

/// Lector de WAV PCM de 16 bits por partes, para no cargar la canción entera
/// en memoria (una canción de 4 min en estéreo son ~40 MB).
class WavReader {
  WavReader._(
    this._file,
    this.sampleRate,
    this.channels,
    this._dataStart,
    this.frames,
  );

  final RandomAccessFile _file;
  final int sampleRate;
  final int channels;
  final int _dataStart;

  /// Muestras por canal.
  final int frames;

  static Future<WavReader> open(String path) async {
    final file = await File(path).open();
    final header = await file.read(12);
    if (header.length < 12 ||
        String.fromCharCodes(header.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(header.sublist(8, 12)) != 'WAVE') {
      await file.close();
      throw const FormatException('No es un WAV');
    }
    int? rate;
    int? channels;
    var pos = 12;
    while (true) {
      await file.setPosition(pos);
      final chunk = await file.read(8);
      if (chunk.length < 8) break;
      final c = ByteData.sublistView(chunk);
      final id = String.fromCharCodes(chunk.sublist(0, 4));
      final size = c.getUint32(4, Endian.little);
      if (id == 'fmt ') {
        final fmt = ByteData.sublistView(await file.read(16));
        final format = fmt.getUint16(0, Endian.little);
        channels = fmt.getUint16(2, Endian.little);
        rate = fmt.getUint32(4, Endian.little);
        final bits = fmt.getUint16(14, Endian.little);
        if (format != 1 || bits != 16) {
          await file.close();
          throw const FormatException('Solo WAV PCM de 16 bits');
        }
      } else if (id == 'data' && rate != null && channels != null) {
        final frames = size ~/ (2 * channels);
        return WavReader._(file, rate, channels, pos + 8, frames);
      }
      pos += 8 + size + (size.isOdd ? 1 : 0);
    }
    await file.close();
    throw const FormatException('WAV sin datos');
  }

  /// Lee [count] muestras por canal desde [start], separadas por canal y
  /// en el rango [-1, 1].
  Future<List<Float32List>> read(int start, int count) async {
    // Con frames = 0 la cabecera aún no tiene el tamaño (el archivo está
    // creciendo): se lee lo que haya.
    final max = frames > 0 ? (frames - start).clamp(0, count) : count;
    await _file.setPosition(_dataStart + start * 2 * channels);
    final bytes = await _file.read(max * 2 * channels);
    final n = bytes.length ~/ (2 * channels);
    final pcm = Int16List.sublistView(
      Uint8List.fromList(bytes.sublist(0, n * 2 * channels)),
    ); // copia alineada
    final out = List.generate(channels, (_) => Float32List(n));
    for (var i = 0; i < n; i++) {
      for (var c = 0; c < channels; c++) {
        out[c][i] = pcm[i * channels + c] / 32768;
      }
    }
    return out;
  }

  /// Muestras por canal escritas hasta ahora (el archivo puede estar
  /// creciendo: lo escribe Kotlin mientras se separa).
  Future<int> available() async =>
      (await _file.length() - _dataStart) ~/ (2 * channels);

  Future<void> close() => _file.close();
}

/// Escritor de WAV PCM de 16 bits que va agregando partes; la cabecera se
/// completa al cerrar.
class WavWriter {
  WavWriter._(this._file, this.sampleRate, this.channels);

  final RandomAccessFile _file;
  final int sampleRate;
  final int channels;
  int _frames = 0;

  static Future<WavWriter> create(
    String path, {
    required int sampleRate,
    required int channels,
  }) async {
    final file = await File(path).open(mode: FileMode.write);
    final w = WavWriter._(file, sampleRate, channels);
    await file.writeFrom(w._header());
    return w;
  }

  /// Agrega muestras (una lista por canal, en [-1, 1]).
  Future<void> write(List<Float32List> data) async {
    final n = data.first.length;
    final pcm = Int16List(n * channels);
    for (var i = 0; i < n; i++) {
      for (var c = 0; c < channels; c++) {
        final v = data[c < data.length ? c : 0][i];
        pcm[i * channels + c] = (v.clamp(-1.0, 1.0) * 32767).round();
      }
    }
    await _file.writeFrom(pcm.buffer.asUint8List());
    _frames += n;
  }

  Future<void> close() async {
    await _file.setPosition(0);
    await _file.writeFrom(_header());
    await _file.close();
  }

  Uint8List _header() {
    final dataSize = _frames * 2 * channels;
    final b = ByteData(44);
    void str(int at, String s) {
      for (var i = 0; i < 4; i++) {
        b.setUint8(at + i, s.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    b.setUint32(4, 36 + dataSize, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    b.setUint32(16, 16, Endian.little);
    b.setUint16(20, 1, Endian.little);
    b.setUint16(22, channels, Endian.little);
    b.setUint32(24, sampleRate, Endian.little);
    b.setUint32(28, sampleRate * channels * 2, Endian.little);
    b.setUint16(32, channels * 2, Endian.little);
    b.setUint16(34, 16, Endian.little);
    str(36, 'data');
    b.setUint32(40, dataSize, Endian.little);
    return b.buffer.asUint8List();
  }
}
