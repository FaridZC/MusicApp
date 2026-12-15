import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'artwork.dart';
import 'music_source.dart';

/// Una línea de la letra y el momento en que empieza a cantarse.
class LyricLine {
  const LyricLine(this.time, this.text);
  final Duration time;

  /// Vacía = pausa instrumental (se dibuja con puntitos).
  final String text;
}

/// Letra de una canción. [synced] = con tiempos por línea (se mueve sola).
class Lyrics {
  const Lyrics({required this.lines, required this.synced});
  final List<LyricLine> lines;
  final bool synced;

  /// Índice de la línea que suena en [position] (-1 = antes de la primera).
  int lineAt(Duration position) {
    if (!synced) return -1;
    var lo = 0;
    var hi = lines.length - 1;
    var found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) ~/ 2;
      if (lines[mid].time <= position) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return found;
  }
}

/// Lee una letra en formato LRC (`[01:02.34] texto`). Una línea puede tener
/// varias marcas de tiempo; se ignoran las etiquetas como `[ar:…]`.
List<LyricLine> parseLrc(String lrc) {
  final stamp = RegExp(r'\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\]');
  final lines = <LyricLine>[];
  for (final raw in const LineSplitter().convert(lrc)) {
    final stamps = stamp.allMatches(raw).toList();
    if (stamps.isEmpty) continue;
    final text = raw.substring(stamps.last.end).trim();
    for (final m in stamps) {
      final fraction = m.group(3) ?? '0';
      final ms = int.parse(fraction.padRight(3, '0'));
      lines.add(
        LyricLine(
          Duration(
            minutes: int.parse(m.group(1)!),
            seconds: int.parse(m.group(2)!),
            milliseconds: ms,
          ),
          text,
        ),
      );
    }
  }
  lines.sort((a, b) => a.time.compareTo(b.time));
  // Varias pausas seguidas cuentan como una sola.
  return [
    for (var i = 0; i < lines.length; i++)
      if (lines[i].text.isNotEmpty || i == 0 || lines[i - 1].text.isNotEmpty)
        lines[i],
  ];
}

/// Busca letras en LRCLIB (gratis, sin clave; letras con tiempos por línea).
class LyricsService {
  LyricsService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static const _host = 'lrclib.net';
  static const _headers = {
    'User-Agent': 'MusicApp (https://github.com/FaridZC/MusicApp)',
  };

  /// La letra de [track], o null si no hay. Prefiere la versión con tiempos.
  Future<Lyrics?> find(Track track) async {
    final artist = track.artist;
    final title = track.title;
    final secs = track.duration?.inSeconds;

    // 1) Búsqueda exacta por canción, artista y duración.
    if (secs != null) {
      final exact = await _get('/api/get', {
        'track_name': title,
        'artist_name': artist,
        'duration': '$secs',
      });
      final lyrics = exact is Map<String, dynamic> ? _fromJson(exact) : null;
      if (lyrics != null) return lyrics;
    }

    // 2) Búsqueda libre: el resultado del mismo artista y duración parecida.
    final results = await _get('/api/search', {
      'track_name': title,
      'artist_name': artist,
    });
    if (results is! List) return null;
    final candidates = results.whereType<Map<String, dynamic>>().where((r) {
      if (!sameSong(title, artist, '${r['trackName']}', '${r['artistName']}')) {
        return false;
      }
      final d = (r['duration'] as num?)?.round();
      return secs == null || d == null || (d - secs).abs() <= 4;
    }).toList();
    // Primero las que traen tiempos.
    candidates.sort(
      (a, b) => (b['syncedLyrics'] != null ? 1 : 0).compareTo(
        a['syncedLyrics'] != null ? 1 : 0,
      ),
    );
    for (final r in candidates) {
      final lyrics = _fromJson(r);
      if (lyrics != null) return lyrics;
    }
    return null;
  }

  Future<Object?> _get(String path, Map<String, String> query) async {
    try {
      final res = await _client
          .get(Uri.https(_host, path, query), headers: _headers)
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      return jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  static Lyrics? _fromJson(Map<String, dynamic> r) {
    if (r['instrumental'] == true) return null;
    final synced = r['syncedLyrics'] as String?;
    if (synced != null && synced.trim().isNotEmpty) {
      final lines = parseLrc(synced);
      if (lines.isNotEmpty) return Lyrics(lines: lines, synced: true);
    }
    final plain = r['plainLyrics'] as String?;
    if (plain == null || plain.trim().isEmpty) return null;
    return Lyrics(
      lines: [
        for (final l in const LineSplitter().convert(plain.trim()))
          LyricLine(Duration.zero, l.trim()),
      ],
      synced: false,
    );
  }
}

final lyricsServiceProvider = Provider<LyricsService>((ref) => LyricsService());

/// Letra de una canción (se busca una vez y queda guardada mientras se usa).
final lyricsProvider = FutureProvider.family<Lyrics?, Track>(
  (ref, track) => ref.watch(lyricsServiceProvider).find(track),
);
