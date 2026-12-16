import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/features/music/player/youtube_stream_source.dart';

void main() {
  final url = Uri.parse(
    'https://rr1.googlevideo.com/videoplayback?c=WEB&itag=251&clen=100',
  );

  test('GET normal con Range', () {
    final req = youtubeRangeRequest(url, from: 0, to: 9);
    expect(req.method, 'GET');
    expect(req.headers['Range'], 'bytes=0-9');
    expect(req.url, url);
  });

  test('como NewPipe: POST x\\0, rn y cabeceras de navegador en WEB', () {
    final req = youtubeRangeRequest(
      url,
      from: 10,
      to: 19,
      post: true,
      requestNumber: 3,
    );
    expect(req.method, 'POST');
    expect(req.bodyBytes, [0x78, 0]);
    expect(req.url.queryParameters['rn'], '3');
    expect(req.headers['Range'], 'bytes=10-19');
    expect(req.headers['Origin'], 'https://www.youtube.com');
  });
}
