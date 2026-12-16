// Prueba temporal: HLS y m4a del cliente iOS.
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

Future<void> main() async {
  final c = YoutubeApiClient.ios;
  final info = (c.payload['context'] as Map)['client'] as Map;
  final ua = {'User-Agent': info['userAgent'] as String};
  final r = await http.post(Uri.parse(c.apiUrl),
      headers: {...ua, 'Content-Type': 'application/json'},
      body: jsonEncode({...c.payload, 'videoId': 'dQw4w9WgXcQ'}));
  final sd = jsonDecode(r.body)['streamingData'] as Map;
  final f = (sd['adaptiveFormats'] as List).firstWhere((f) => f['itag'] == 140);
  final url = Uri.parse(f['url']);
  print('clen=${url.queryParameters['clen']}');
  for (final range in ['0-524287', '524288-1048575', '1048576-1572863', '2097152-2621439']) {
    final g = await http.get(url, headers: {...ua, 'Range': 'bytes=$range'});
    print('m4a $range -> ${g.statusCode} ${g.bodyBytes.length}');
  }
  final master = await http.get(Uri.parse(sd['hlsManifestUrl']), headers: ua);
  final m = RegExp(r'URI="([^"]+itag/234[^"]+)"').firstMatch(master.body)!;
  final pl = await http.get(Uri.parse(m.group(1)!), headers: ua);
  final lines = pl.body.split('\n');
  print('--- media playlist (${lines.length} líneas)');
  for (final l in lines.where((l) => l.startsWith('#')).take(14)) {
    print(l.length > 160 ? l.substring(0, 160) : l);
  }
  print('ENDLIST=${pl.body.contains('#EXT-X-ENDLIST')} MAP=${pl.body.contains('#EXT-X-MAP')}');
  final segs = lines.where((l) => l.startsWith('http')).toList();
  print('segmentos=${segs.length}');
  for (final i in [0, segs.length ~/ 2, segs.length - 1]) {
    final s = await http.get(Uri.parse(segs[i]), headers: ua);
    final b = s.bodyBytes;
    print('seg $i -> ${s.statusCode} ${b.length}B primeros=${b.take(8).toList()}');
  }
}
