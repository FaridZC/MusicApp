import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'music_source.dart';

/// Pide la portada al tamaño justo cuando el servidor lo permite (YouTube
/// Music, Apple, Deezer). Así las listas cargan rápido y el reproductor se
/// ve nítido. Los tamaños se agrupan para aprovechar la caché.
String sizedArtwork(String url, int px) {
  final size = px <= 120
      ? 120
      : px <= 226
      ? 226
      : px <= 544
      ? 544
      : 1000;
  // YouTube Music: ...=w120-h120-l90-rj
  if (url.contains('googleusercontent.com') || url.contains('ggpht.com')) {
    final base = url.replaceFirst(RegExp(r'=[wsh]\d[^/]*$'), '');
    return '$base=w$size-h$size-l90-rj';
  }
  // Apple: .../100x100bb.jpg
  if (url.contains('mzstatic.com')) {
    return url.replaceFirst(RegExp(r'/\d+x\d+bb\.'), '/${size}x${size}bb.');
  }
  // Deezer: .../1000x1000-000000-80-0-0.jpg
  if (url.contains('dzcdn.net')) {
    return url.replaceFirst(RegExp(r'/\d+x\d+-'), '/${size}x$size-');
  }
  return url;
}

/// Portada de una canción de YouTube a partir de su id. Las subidas de solo
/// audio ("Artista - Topic") tienen la portada del álbum en el centro de la
/// miniatura 16:9; `mqdefault` no trae franjas negras, así que al recortarla
/// en cuadrado queda solo la portada.
String youtubeSongArt(String videoId) =>
    'https://i.ytimg.com/vi/$videoId/mqdefault.jpg';

/// Quita tildes, signos y lo que va entre paréntesis para comparar nombres.
String normalizeName(String s) {
  const from = 'áàäâãéèëêíìïîóòöôõúùüûñç';
  const to = 'aaaaaeeeeiiiiooooouuuunc';
  var out = s.toLowerCase();
  for (var i = 0; i < from.length; i++) {
    out = out.replaceAll(from[i], to[i]);
  }
  return out
      .replaceAll(RegExp(r'[\(\[][^\)\]]*[\)\]]'), ' ')
      .replaceAll(RegExp(r'\b(feat|ft|con|with|prod)\b.*$'), ' ')
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// ¿El resultado de otra fuente es la misma canción?
bool sameSong(
  String title,
  String artist,
  String otherTitle,
  String otherArtist,
) {
  final a = normalizeName(artist);
  final oa = normalizeName(otherArtist);
  final t = normalizeName(title);
  final ot = normalizeName(otherTitle);
  if (a.isEmpty || oa.isEmpty || ot.isEmpty) return false;
  // En títulos de video el artista suele venir dentro del título.
  final artistOk = a.contains(oa) || oa.contains(a) || t.contains(oa);
  if (!artistOk) return false;
  final words = ot.split(' ').toSet();
  final have = t.split(' ').toSet();
  final common = words.where(have.contains).length;
  return common / words.length >= 0.75;
}

/// Busca la portada en alta calidad en Deezer (1000 px) y, si no está, en
/// Apple (iTunes). Ninguna pide clave.
class CoverArtService {
  CoverArtService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  /// Null si ninguna fuente tiene la canción. Lanza un error si no se pudo
  /// consultar ninguna (sin internet), para volver a intentarlo otro día.
  Future<String?> find(Track t) async {
    Object? error;
    var asked = false;
    for (final lookup in [_deezer, _itunes]) {
      try {
        final url = await lookup(t).timeout(const Duration(seconds: 8));
        asked = true;
        if (url != null) return url;
      } catch (e) {
        error = e; // Probamos la siguiente fuente.
      }
    }
    if (!asked && error != null) throw error;
    return null;
  }

  Future<Map<String, dynamic>> _json(Uri uri) async {
    final res = await _client.get(uri);
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<String?> _deezer(Track t) async {
    final data = await _json(
      Uri.https('api.deezer.com', '/search', {
        'q': '${t.artist} ${normalizeName(t.title)}',
        'limit': '5',
      }),
    );
    for (final r in (data['data'] as List? ?? const []).cast<Map>()) {
      final title = r['title'] as String? ?? '';
      final artist = (r['artist'] as Map?)?['name'] as String? ?? '';
      final cover = (r['album'] as Map?)?['cover_xl'] as String?;
      if (cover != null && sameSong(t.title, t.artist, title, artist)) {
        return cover;
      }
    }
    return null;
  }

  Future<String?> _itunes(Track t) async {
    final data = await _json(
      Uri.https('itunes.apple.com', '/search', {
        'term': '${t.artist} ${normalizeName(t.title)}',
        'entity': 'song',
        'limit': '5',
      }),
    );
    for (final r in (data['results'] as List? ?? const []).cast<Map>()) {
      final title = r['trackName'] as String? ?? '';
      final artist = r['artistName'] as String? ?? '';
      final art = r['artworkUrl100'] as String?;
      if (art != null && sameSong(t.title, t.artist, title, artist)) {
        return sizedArtwork(art, 1000);
      }
    }
    return null;
  }
}

final coverArtServiceProvider = Provider<CoverArtService>(
  (ref) => CoverArtService(),
);

/// Portadas mejores encontradas para canciones ya conocidas (por
/// [Track.key]). Se guardan en el celular: así las canciones viejas de
/// favoritos y listas se ven con la portada del álbum después de sonar una
/// vez. Un texto vacío significa "ya se buscó y no hay".
class ArtworkOverrides extends Notifier<Map<String, String>> {
  static const _key = 'artwork_overrides';

  @override
  Map<String, String> build() {
    unawaited(_load());
    return const {};
  }

  Future<void> _load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return;
      final saved = (jsonDecode(raw) as Map).cast<String, String>();
      state = {...saved, ...state};
    } catch (_) {
      // Sin portadas guardadas no pasa nada.
    }
  }

  bool known(Track t) => state.containsKey(t.key);

  Future<void> set(Track t, String? url) async {
    state = {...state, t.key: url ?? ''};
    try {
      final prefs = await SharedPreferences.getInstance();
      // Solo las últimas 2000, para no crecer sin fin.
      final entries = state.entries.toList();
      final kept = Map.fromEntries(
        entries.skip(entries.length > 2000 ? entries.length - 2000 : 0),
      );
      await prefs.setString(_key, jsonEncode(kept));
    } catch (_) {
      // Si no se pudo guardar, igual se usa mientras la app esté abierta.
    }
  }
}

final artworkOverridesProvider =
    NotifierProvider<ArtworkOverrides, Map<String, String>>(
      ArtworkOverrides.new,
    );

/// La mejor portada conocida de una canción.
final trackArtworkProvider = Provider.family<String?, Track>((ref, t) {
  final better = ref.watch(artworkOverridesProvider.select((m) => m[t.key]));
  return (better == null || better.isEmpty) ? t.artworkUrl : better;
});
