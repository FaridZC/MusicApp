// ignore_for_file: experimental_member_use

import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

/// Tamaño de cada pedazo que se pide a YouTube. Los servidores de YouTube
/// cortan (error 403 o "Source error") las descargas largas de un solo
/// tirón; pidiendo por partes, como hace la app NewPipe, no lo hacen.
const youtubeChunkBytes = 512 * 1024;

/// Audio de YouTube servido por partes (cabecera `Range` por pedazos).
///
/// Solo para enlaces de googlevideo que traen su tamaño (`clen`); para los
/// demás, [youtubeAudioSource] usa el enlace tal cual.
class YoutubeChunkedSource extends StreamAudioSource {
  YoutubeChunkedSource(
    this.url, {
    required this.length,
    this.headers,
    http.Client? client,
    super.tag,
  }) : _client = client ?? http.Client();

  final Uri url;
  final int length;
  final Map<String, String>? headers;
  final http.Client _client;

  /// Tipo de audio según el enlace (`mime=audio/webm`).
  String get contentType => url.queryParameters['mime'] ?? 'audio/mp4';

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final from = start ?? 0;
    final to = (end ?? length).clamp(from, length);
    return StreamAudioResponse(
      sourceLength: length,
      contentLength: to - from,
      offset: from,
      contentType: contentType,
      stream: readRange(from, to),
    );
  }

  /// Bytes de [from] (incluido) a [to] (sin incluir), pedazo a pedazo.
  /// Cada pedazo se reintenta un par de veces si falla.
  Stream<List<int>> readRange(int from, int to) async* {
    var pos = from;
    while (pos < to) {
      final last = (pos + youtubeChunkBytes).clamp(0, to) - 1;
      var attempt = 0;
      // Si un pedazo se corta a medias, se vuelve a pedir desde donde quedó.
      while (pos <= last) {
        try {
          // Igual que las descargas (que sí funcionan): cabecera Range con
          // un pedazo pequeño, en vez de pedir todo el archivo de una vez.
          final req = http.Request('GET', url)
            ..headers.addAll({...?headers, 'Range': 'bytes=$pos-$last'});
          final res = await _client.send(req);
          if (res.statusCode == 200 && pos > 0) {
            // No respetó el pedazo: no sirve para seguir desde [pos].
            await res.stream.drain<void>();
            throw http.ClientException('sin partes', req.url);
          }
          if (res.statusCode >= 400) {
            await res.stream.drain<void>();
            throw http.ClientException('HTTP ${res.statusCode}', req.url);
          }
          final before = pos;
          await for (final bytes in res.stream) {
            final room = last + 1 - pos;
            if (room <= 0) break;
            final part = bytes.length > room ? bytes.sublist(0, room) : bytes;
            pos += part.length;
            yield part;
          }
          if (pos == before) throw http.ClientException('vacío', req.url);
        } catch (_) {
          if (++attempt >= 3) rethrow;
          await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
        }
      }
    }
  }
}

/// Fuente de audio para un enlace de YouTube: por partes si se puede.
AudioSource youtubeAudioSource(Uri url, {Map<String, String>? headers}) {
  final length = int.tryParse(url.queryParameters['clen'] ?? '');
  if (length == null || length <= 0 || !url.host.endsWith('googlevideo.com')) {
    return AudioSource.uri(url, headers: headers);
  }
  return YoutubeChunkedSource(url, length: length, headers: headers);
}
