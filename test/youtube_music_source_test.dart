import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_app/features/music/data/youtube_music_source.dart';

void main() {
  test('parseIsoDuration', () {
    expect(
      parseIsoDuration('PT3M45S'),
      const Duration(minutes: 3, seconds: 45),
    );
    expect(parseIsoDuration('PT1H2S'), const Duration(hours: 1, seconds: 2));
    expect(parseIsoDuration('bad'), isNull);
  });

  test('search devuelve canciones limpias y usa caché', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      if (req.url.path.endsWith('/search')) {
        expect(req.url.queryParameters['q'], 'milo j');
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': {'videoId': 'abc'},
              },
            ],
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'items': [
            {
              'id': 'abc',
              'snippet': {
                'title': 'Luciérnagas (Video Oficial)',
                'channelTitle': 'Milo J - Topic',
                'thumbnails': {
                  'high': {'url': 'https://img/high.jpg'},
                },
              },
              'contentDetails': {'duration': 'PT3M10S'},
            },
          ],
        }),
        200,
      );
    });

    final source = YoutubeMusicSource(apiKey: 'k', client: client);
    final tracks = await source.search('milo j');
    expect(tracks, hasLength(1));
    final t = tracks.single;
    expect(t.key, 'youtube:abc');
    expect(t.title, 'Luciérnagas');
    expect(t.artist, 'Milo J');
    expect(t.artworkUrl, 'https://img/high.jpg');
    expect(t.duration, const Duration(minutes: 3, seconds: 10));

    await source.search('milo j');
    expect(calls, 2, reason: 'la segunda búsqueda sale de la caché');
  });

  test('error de la API se reporta', () async {
    final source = YoutubeMusicSource(
      apiKey: 'k',
      client: MockClient((_) async => http.Response('quota', 403)),
    );
    expect(
      source.topTracks(region: 'PE'),
      throwsA(isA<MusicSourceException>()),
    );
  });
}
