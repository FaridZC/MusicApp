// Prueba temporal: qué cliente de YouTube da audio reproducible.
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

const ids = ['wz9w9sWT_y0', 'C2SUgmpWPXA', 'dQw4w9WgXcQ'];

final clients = <String, YoutubeApiClient>{
  'androidSdkless': YoutubeApiClient.androidSdkless,
  'ios': YoutubeApiClient.ios,
  'androidVr': YoutubeApiClient.androidVr,
  'android': YoutubeApiClient.android,
  'androidMusic': YoutubeApiClient.androidMusic,
  'mweb': YoutubeApiClient.mweb,
  'tv': YoutubeApiClient.tv,
  'mediaConnect': YoutubeApiClient.mediaConnect,
  'safari': YoutubeApiClient.safari,
};

Future<String> probeUrl(Uri url, Map<String, String> headers) async {
  try {
    final r = await http.get(url, headers: {...headers, 'Range': 'bytes=0-65535'});
    return '${r.statusCode} ${r.bodyBytes.length}B';
  } catch (e) {
    return 'ERR $e'.split('\n').first;
  }
}

Future<void> raw(String id, String name, YoutubeApiClient c) async {
  final client = (c.payload['context'] as Map)['client'] as Map;
  final ua = client['userAgent'] as String? ?? 'Mozilla/5.0';
  final body = jsonEncode({...c.payload, 'videoId': id});
  try {
    final r = await http.post(Uri.parse(c.apiUrl),
        headers: {'Content-Type': 'application/json', 'User-Agent': ua, ...c.headers.cast<String, String>()},
        body: body);
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final ps = j['playabilityStatus'] as Map?;
    final sd = j['streamingData'] as Map?;
    final adaptive = (sd?['adaptiveFormats'] as List?) ?? const [];
    final withUrl = adaptive.where((f) => f['url'] != null).toList();
    final audio = withUrl.where((f) => '${f['mimeType']}'.startsWith('audio/mp4')).toList();
    final hls = sd?['hlsManifestUrl'] as String?;
    var line = '  RAW $name: ${r.statusCode} ${ps?['status']} ${ps?['reason'] ?? ''} adaptive=${adaptive.length} conUrl=${withUrl.length} m4a=${audio.length} hls=${hls != null}';
    if (audio.isNotEmpty) {
      line += ' m4aGET=${await probeUrl(Uri.parse(audio.first['url']), {'User-Agent': ua})}';
    }
    if (hls != null) {
      final m = await http.get(Uri.parse(hls), headers: {'User-Agent': ua});
      final lines = m.body.split('\n');
      final variants = lines.where((l) => l.startsWith('#EXT-X-STREAM-INF') || l.startsWith('#EXT-X-MEDIA')).toList();
      line += ' hlsGET=${m.statusCode} variants=${variants.length}';
      for (final v in variants.take(4)) {
        line += '\n      $v';
      }
      final firstUri = lines.firstWhere((l) => l.startsWith('http'), orElse: () => '');
      if (firstUri.isNotEmpty) {
        final pl = await http.get(Uri.parse(firstUri), headers: {'User-Agent': ua});
        final seg = pl.body.split('\n').firstWhere((l) => l.startsWith('http'), orElse: () => '');
        line += '\n      playlist=${pl.statusCode} seg=${seg.isEmpty ? '-' : await probeUrl(Uri.parse(seg), {'User-Agent': ua})}';
      }
    }
    print(line);
  } catch (e) {
    print('  RAW $name: ERR ${'$e'.split('\n').first}');
  }
}

Future<void> main() async {
  final yt = YoutubeExplode();
  for (final id in ids) {
    print('== $id');
    for (final e in clients.entries) {
      await raw(id, e.key, e.value);
      try {
        final m = await yt.videos.streams.getManifest(id, ytClients: [e.value]);
        final a = m.audioOnly.where((s) => s.container == StreamContainer.mp4).toList();
        final res = a.isEmpty ? '-' : await probeUrl(a.first.url, {'User-Agent': 'Mozilla/5.0'});
        print('  LIB ${e.key}: streams=${m.streams.length} m4a=${a.length} GET=$res');
      } catch (err) {
        print('  LIB ${e.key}: ERR ${'$err'.split('\n').first}');
      }
    }
  }
  yt.close();
}
