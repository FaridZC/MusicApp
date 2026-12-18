// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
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
    this.postRequests = false,
    http.Client? client,
    super.tag,
  }) : _client = client ?? http.Client();

  final Uri url;
  final int length;
  final Map<String, String>? headers;

  /// Como la app NewPipe: POST con cuerpo `x\0` y número de pedido `rn`.
  final bool postRequests;
  final http.Client _client;
  int _requestNumber = 0;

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
          final req = youtubeRangeRequest(
            url,
            from: pos,
            to: last,
            headers: headers,
            post: postRequests,
            requestNumber: _requestNumber++,
          );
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

/// Pedido de los bytes [from]..[to] (incluidos) de un enlace de YouTube.
/// Con [post], igual que el reproductor de la app NewPipe
/// (`YoutubeHttpDataSource`): POST con cuerpo `x\0`, `&rn=N` en la URL y,
/// para enlaces del cliente WEB, cabeceras de navegador (Origin, Referer…).
http.Request youtubeRangeRequest(
  Uri url, {
  required int from,
  required int to,
  Map<String, String>? headers,
  bool post = false,
  int requestNumber = 0,
}) {
  if (!post) {
    return http.Request('GET', url)
      ..headers.addAll({...?headers, 'Range': 'bytes=$from-$to'});
  }
  final target = url.path.startsWith('/videoplayback')
      ? Uri.parse('$url&rn=$requestNumber')
      : url;
  final web = url.queryParameters['c'] == 'WEB';
  return http.Request('POST', target)
    ..headers.addAll({
      ...?headers,
      'Range': 'bytes=$from-$to',
      if (web) ...{
        'Origin': 'https://www.youtube.com',
        'Referer': 'https://www.youtube.com',
        'Sec-Fetch-Dest': 'empty',
        'Sec-Fetch-Mode': 'cors',
        'Sec-Fetch-Site': 'cross-site',
      },
      'TE': 'trailers',
      'Accept-Encoding': 'identity',
    })
    ..bodyBytes = const [0x78, 0];
}

/// Fuente de audio para un enlace de YouTube: por partes si se puede.
AudioSource youtubeAudioSource(
  Uri url, {
  Map<String, String>? headers,
  bool postRequests = false,
}) {
  // En iPhone/iPad el reproductor (AVPlayer) pide el audio por partes él
  // solo. El mini servidor local de just_audio (necesario para cabeceras y
  // pedazos) muere cuando iOS suspende la app en pausa, y luego nada suena
  // ("(-1004) Could not connect to the server"): ahí se usa el enlace directo.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    return AudioSource.uri(url);
  }
  final length = int.tryParse(url.queryParameters['clen'] ?? '');
  if (length == null || length <= 0 || !url.host.endsWith('googlevideo.com')) {
    return AudioSource.uri(url, headers: headers);
  }
  return YoutubeChunkedSource(
    url,
    length: length,
    headers: headers,
    postRequests: postRequests,
  );
}

/// Baja el audio completo de [url] a [file], por pedazos de [chunk] bytes
/// (como las descargas). Devuelve los bytes guardados.
Future<int> fetchYoutubeAudio(
  http.Client client,
  Uri url,
  File file, {
  Map<String, String>? headers,
  bool post = false,
  int chunk = 1024 * 1024,
  void Function(double)? progress,
}) async {
  final sink = file.openWrite();
  var start = 0;
  var requestNumber = 0;
  int? total;
  try {
    while (total == null || start < total) {
      final req = youtubeRangeRequest(
        url,
        from: start,
        to: start + chunk - 1,
        headers: headers,
        post: post,
        requestNumber: requestNumber++,
      );
      final res = await client.send(req).timeout(const Duration(seconds: 30));
      if (res.statusCode != 206 && res.statusCode != 200) {
        await res.stream.drain<void>();
        throw Exception('HTTP ${res.statusCode}');
      }
      total ??= _totalLength(res) ?? 0;
      var got = 0;
      await for (final part in res.stream) {
        sink.add(part);
        got += part.length;
      }
      start += got;
      if (res.statusCode == 200 || got == 0) break; // vino todo junto
      if (total > 0) progress?.call(start / total);
    }
  } finally {
    await sink.close();
  }
  if (start == 0) throw Exception('archivo vacío');
  return start;
}

int? _totalLength(http.StreamedResponse res) {
  final range = res.headers['content-range']; // bytes 0-1023/123456
  if (range != null && range.contains('/')) {
    return int.tryParse(range.split('/').last);
  }
  return res.contentLength;
}
