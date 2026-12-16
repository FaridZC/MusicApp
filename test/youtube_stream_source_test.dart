// ignore_for_file: experimental_member_use
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:music_app/features/music/player/youtube_stream_source.dart';

void main() {
  test('pide el audio por pedazos con Range y arma los bytes justos', () async {
    final data = Uint8List.fromList(
      List.generate(youtubeChunkBytes * 2 + 1234, (i) => i % 251),
    );
    final ranges = <String>[];
    var cutOnce = true;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((req) async {
      final range = req.headers.value('range')!;
      ranges.add(range);
      final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range)!;
      final a = int.parse(m[1]!);
      var b = int.parse(m[2]!);
      // El primer pedazo se corta a medias: debe seguir desde ahí.
      if (cutOnce && a > 0) {
        cutOnce = false;
        b = a + 99;
      }
      req.response.statusCode = 206;
      req.response.add(data.sublist(a, b + 1));
      await req.response.close();
    });
    final url = Uri.parse(
      'http://127.0.0.1:${server.port}/videoplayback?mime=audio%2Fwebm'
      '&clen=${data.length}',
    );
    final source = YoutubeChunkedSource(url, length: data.length);
    expect(source.contentType, 'audio/webm');

    final all = await source.request();
    final bytes = await all.stream.expand((b) => b).toList();
    expect(all.sourceLength, data.length);
    expect(bytes, data);
    expect(ranges.length, greaterThan(3));

    final part = await source.request(1000, 2000);
    expect(part.offset, 1000);
    expect(
      await part.stream.expand((b) => b).toList(),
      data.sublist(1000, 2000),
    );
  });

  test('solo los enlaces de googlevideo con tamaño van por pedazos', () {
    expect(
      youtubeAudioSource(
        Uri.parse('https://r1.googlevideo.com/videoplayback?clen=10'),
      ),
      isA<YoutubeChunkedSource>(),
    );
    expect(
      youtubeAudioSource(Uri.parse('https://example.com/a.m4a')),
      isA<UriAudioSource>(),
    );
  });
}
