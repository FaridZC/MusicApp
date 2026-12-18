import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'music_source.dart';

class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    this.trackCount = 0,
    this.covers = const [],
  });
  final String id;
  final String name;
  final int trackCount;

  /// Hasta 4 portadas para el mosaico.
  final List<String> covers;
}

/// Favoritos, listas e historial del usuario.
abstract class LibraryRepository {
  Future<List<Track>> favorites();
  Future<bool> isFavorite(Track track);
  Future<void> setFavorite(Track track, bool value);

  Future<List<Playlist>> playlists();
  Future<Playlist> createPlaylist(String name);
  Future<void> renamePlaylist(String id, String name);
  Future<void> deletePlaylist(String id);
  Future<List<Track>> playlistTracks(String id);
  Future<void> addToPlaylist(String id, Track track);
  Future<void> removeFromPlaylist(String id, Track track);

  Future<void> recordPlay(Track track);

  /// Canciones escuchadas, la más reciente primero y sin repetir.
  Future<List<Track>> recentlyPlayed({int limit = 20});

  /// Canciones que descargaste (en cualquier celular con tu cuenta), para
  /// volver a bajarlas en otro. Sin cuenta, la lista está vacía.
  Future<List<Track>> savedDownloads();
  Future<void> setSavedDownload(Track track, bool value);

  /// "No me interesa": canciones que no se usan para recomendar.
  Future<List<Track>> notInterested();

  /// Marca [track] como "No me interesa": la quita del historial y la guarda
  /// en la lista. Devuelve lo necesario para deshacerlo.
  Future<NotInterestedUndo> markNotInterested(Track track);

  /// Deshace [markNotInterested]: vuelve al historial como estaba.
  Future<void> undoNotInterested(NotInterestedUndo undo);
}

/// Lo que se quitó al marcar "No me interesa", para poder deshacerlo.
class NotInterestedUndo {
  const NotInterestedUndo(this.track, [this.data]);
  final Track track;

  /// Datos propios de cada repositorio (horas de escucha o posiciones).
  final Object? data;
}

/// Guarda la canción en la tabla `tracks` (si no estaba) y devuelve su id.
Future<String> upsertTrackId(SupabaseClient db, Track t) async {
  // Antes se usaba upsert, pero cuando la canción ya existía (por ejemplo,
  // porque ya se había escuchado) Supabase intentaba *actualizarla* y los
  // permisos (RLS) solo dejan agregar canciones, no editarlas. Por eso
  // favoritos y listas fallaban sin avisar. Ahora: buscar y, si no está,
  // agregar.
  Future<String?> find() async {
    final row = await db
        .from('tracks')
        .select('id')
        .eq('source', t.source)
        .eq('source_id', t.sourceId)
        .maybeSingle();
    return row?['id'] as String?;
  }

  final existing = await find();
  if (existing != null) return existing;
  try {
    final row = await db
        .from('tracks')
        .insert(t.toJson())
        .select('id')
        .single();
    return row['id'] as String;
  } on PostgrestException {
    // Otro dispositivo la agregó justo antes (clave repetida).
    final again = await find();
    if (again != null) return again;
    rethrow;
  }
}

/// Columnas de `tracks` que forman un [Track].
const trackColumns =
    'source, source_id, title, artist, artwork_url, duration_seconds';

/// Guarda todo en Supabase (una cuenta, varios dispositivos).
class SupabaseLibraryRepository implements LibraryRepository {
  SupabaseLibraryRepository(this._db);
  final SupabaseClient _db;

  String get _uid => _db.auth.currentUser!.id;

  static const _trackCols =
      'source, source_id, title, artist, artwork_url, duration_seconds';

  Future<String> _trackId(Track t) => upsertTrackId(_db, t);

  Future<String?> _existingTrackId(Track t) async {
    final row = await _db
        .from('tracks')
        .select('id')
        .eq('source', t.source)
        .eq('source_id', t.sourceId)
        .maybeSingle();
    return row?['id'] as String?;
  }

  @override
  Future<List<Track>> favorites() async {
    final rows = await _db
        .from('favorites')
        .select('tracks($_trackCols)')
        .eq('user_id', _uid)
        .order('created_at', ascending: false);
    return [
      for (final r in rows) Track.fromJson(r['tracks'] as Map<String, dynamic>),
    ];
  }

  @override
  Future<bool> isFavorite(Track track) async {
    final id = await _existingTrackId(track);
    if (id == null) return false;
    final row = await _db
        .from('favorites')
        .select('track_id')
        .eq('user_id', _uid)
        .eq('track_id', id)
        .maybeSingle();
    return row != null;
  }

  @override
  Future<void> setFavorite(Track track, bool value) async {
    final id = await _trackId(track);
    if (value) {
      await _db.from('favorites').upsert({'user_id': _uid, 'track_id': id});
    } else {
      await _db
          .from('favorites')
          .delete()
          .eq('user_id', _uid)
          .eq('track_id', id);
    }
  }

  @override
  Future<List<Playlist>> playlists() async {
    final rows = await _db
        .from('playlists')
        .select('id, name, playlist_tracks(position, tracks(artwork_url))')
        .eq('owner_id', _uid)
        .order('created_at');
    return [
      for (final r in rows)
        () {
          final items =
              (r['playlist_tracks'] as List).cast<Map<String, dynamic>>()..sort(
                (a, b) =>
                    (a['position'] as int).compareTo(b['position'] as int),
              );
          return Playlist(
            id: r['id'] as String,
            name: r['name'] as String,
            trackCount: items.length,
            covers: [
              for (final i in items.take(4))
                if ((i['tracks'] as Map)['artwork_url'] case final String url)
                  url,
            ],
          );
        }(),
    ];
  }

  @override
  Future<Playlist> createPlaylist(String name) async {
    final row = await _db
        .from('playlists')
        .insert({'owner_id': _uid, 'name': name})
        .select('id, name')
        .single();
    return Playlist(id: row['id'] as String, name: row['name'] as String);
  }

  @override
  Future<void> renamePlaylist(String id, String name) =>
      _db.from('playlists').update({'name': name}).eq('id', id);

  @override
  Future<void> deletePlaylist(String id) =>
      _db.from('playlists').delete().eq('id', id);

  @override
  Future<List<Track>> playlistTracks(String id) async {
    final rows = await _db
        .from('playlist_tracks')
        .select('tracks($_trackCols)')
        .eq('playlist_id', id)
        .order('position');
    return [
      for (final r in rows) Track.fromJson(r['tracks'] as Map<String, dynamic>),
    ];
  }

  @override
  Future<void> addToPlaylist(String id, Track track) async {
    final trackId = await _trackId(track);
    final last = await _db
        .from('playlist_tracks')
        .select('position')
        .eq('playlist_id', id)
        .order('position', ascending: false)
        .limit(1)
        .maybeSingle();
    await _db
        .from('playlist_tracks')
        .upsert(
          {
            'playlist_id': id,
            'track_id': trackId,
            'position': ((last?['position'] as int?) ?? -1) + 1,
          },
          onConflict: 'playlist_id,track_id',
          ignoreDuplicates: true,
        );
  }

  @override
  Future<void> removeFromPlaylist(String id, Track track) async {
    final trackId = await _existingTrackId(track);
    if (trackId == null) return;
    await _db
        .from('playlist_tracks')
        .delete()
        .eq('playlist_id', id)
        .eq('track_id', trackId);
  }

  @override
  Future<void> recordPlay(Track track) async {
    final id = await _trackId(track);
    await _db.from('listening_history').insert({
      'user_id': _uid,
      'track_id': id,
    });
  }

  @override
  Future<List<Track>> recentlyPlayed({int limit = 20}) async {
    final rows = await _db
        .from('listening_history')
        .select('tracks($_trackCols)')
        .eq('user_id', _uid)
        .order('played_at', ascending: false)
        .limit(limit * 4);
    final seen = <String>{};
    return [
      for (final r in rows)
        if (Track.fromJson(r['tracks'] as Map<String, dynamic>) case final t
            when seen.add(t.key))
          t,
    ].take(limit).toList();
  }

  @override
  Future<List<Track>> savedDownloads() async {
    final rows = await _db
        .from('user_downloads')
        .select('tracks($_trackCols)')
        .eq('user_id', _uid)
        .order('created_at', ascending: false);
    return [
      for (final r in rows) Track.fromJson(r['tracks'] as Map<String, dynamic>),
    ];
  }

  @override
  Future<void> setSavedDownload(Track track, bool value) async {
    if (value) {
      await _db.from('user_downloads').upsert({
        'user_id': _uid,
        'track_id': await _trackId(track),
      });
    } else {
      final id = await _existingTrackId(track);
      if (id == null) return;
      await _db
          .from('user_downloads')
          .delete()
          .eq('user_id', _uid)
          .eq('track_id', id);
    }
  }

  @override
  Future<List<Track>> notInterested() async {
    try {
      final rows = await _db
          .from('not_interested')
          .select('tracks($_trackCols)')
          .eq('user_id', _uid);
      return [
        for (final r in rows)
          Track.fromJson(r['tracks'] as Map<String, dynamic>),
      ];
    } catch (_) {
      // Sin la tabla (falta correr el SQL) no hay lista.
      return const [];
    }
  }

  @override
  Future<NotInterestedUndo> markNotInterested(Track track) async {
    final id = await _trackId(track);
    final rows = await _db
        .from('listening_history')
        .delete()
        .eq('user_id', _uid)
        .eq('track_id', id)
        .select('played_at');
    try {
      await _db.from('not_interested').upsert({
        'user_id': _uid,
        'track_id': id,
      });
    } catch (_) {
      // Sin la tabla, al menos sale del historial.
    }
    return NotInterestedUndo(track, [
      for (final r in rows) r['played_at'] as String,
    ]);
  }

  @override
  Future<void> undoNotInterested(NotInterestedUndo undo) async {
    final id = await _trackId(undo.track);
    try {
      await _db
          .from('not_interested')
          .delete()
          .eq('user_id', _uid)
          .eq('track_id', id);
    } catch (_) {}
    final plays = (undo.data as List?)?.cast<String>() ?? const <String>[];
    if (plays.isEmpty) return;
    await _db.from('listening_history').insert([
      for (final at in plays)
        {'user_id': _uid, 'track_id': id, 'played_at': at},
    ]);
  }
}

/// Guarda todo en el dispositivo. Se usa cuando no hay Supabase configurado.
class LocalLibraryRepository implements LibraryRepository {
  static const _favKey = 'lib_favorites';
  static const _plKey = 'lib_playlists';
  static const _histKey = 'lib_history';
  static const _hiddenKey = 'lib_not_interested';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<List<Track>> _tracks(String key) async {
    final raw = (await _prefs).getString(key);
    if (raw == null) return [];
    return [
      for (final j in jsonDecode(raw) as List)
        Track.fromJson(j as Map<String, dynamic>),
    ];
  }

  Future<void> _saveTracks(String key, List<Track> tracks) async =>
      (await _prefs).setString(
        key,
        jsonEncode([for (final t in tracks) t.toJson()]),
      );

  Future<List<Map<String, dynamic>>> _rawPlaylists() async {
    final raw = (await _prefs).getString(_plKey);
    if (raw == null) return [];
    return (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
  }

  Future<void> _savePlaylists(List<Map<String, dynamic>> p) async =>
      (await _prefs).setString(_plKey, jsonEncode(p));

  @override
  Future<List<Track>> favorites() => _tracks(_favKey);

  @override
  Future<bool> isFavorite(Track track) async =>
      (await favorites()).contains(track);

  @override
  Future<void> setFavorite(Track track, bool value) async {
    final list = (await favorites())..remove(track);
    if (value) list.insert(0, track);
    await _saveTracks(_favKey, list);
  }

  @override
  Future<List<Playlist>> playlists() async => [
    for (final p in await _rawPlaylists())
      () {
        final tracks = [
          for (final j in p['tracks'] as List)
            Track.fromJson(j as Map<String, dynamic>),
        ];
        return Playlist(
          id: p['id'] as String,
          name: p['name'] as String,
          trackCount: tracks.length,
          covers: [
            for (final t in tracks.take(4))
              if (t.artworkUrl case final String url) url,
          ],
        );
      }(),
  ];

  @override
  Future<Playlist> createPlaylist(String name) async {
    final all = await _rawPlaylists();
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    all.add({'id': id, 'name': name, 'tracks': <dynamic>[]});
    await _savePlaylists(all);
    return Playlist(id: id, name: name);
  }

  Future<void> _editPlaylist(
    String id,
    void Function(Map<String, dynamic>) edit,
  ) async {
    final all = await _rawPlaylists();
    for (final p in all) {
      if (p['id'] == id) edit(p);
    }
    await _savePlaylists(all);
  }

  @override
  Future<void> renamePlaylist(String id, String name) =>
      _editPlaylist(id, (p) => p['name'] = name);

  @override
  Future<void> deletePlaylist(String id) async {
    final all = await _rawPlaylists()
      ..removeWhere((p) => p['id'] == id);
    await _savePlaylists(all);
  }

  @override
  Future<List<Track>> playlistTracks(String id) async {
    final p = (await _rawPlaylists()).where((p) => p['id'] == id).firstOrNull;
    if (p == null) return [];
    return [
      for (final j in p['tracks'] as List)
        Track.fromJson(j as Map<String, dynamic>),
    ];
  }

  @override
  Future<void> addToPlaylist(String id, Track track) => _editPlaylist(id, (p) {
    final tracks = p['tracks'] as List;
    if (!tracks.any(
      (j) => Track.fromJson(j as Map<String, dynamic>) == track,
    )) {
      tracks.add(track.toJson());
    }
  });

  @override
  Future<void> removeFromPlaylist(String id, Track track) =>
      _editPlaylist(id, (p) {
        (p['tracks'] as List).removeWhere(
          (j) => Track.fromJson(j as Map<String, dynamic>) == track,
        );
      });

  @override
  Future<void> recordPlay(Track track) async {
    final list = (await _tracks(_histKey))..remove(track);
    list.insert(0, track);
    await _saveTracks(_histKey, list.take(100).toList());
  }

  @override
  Future<List<Track>> recentlyPlayed({int limit = 20}) async =>
      (await _tracks(_histKey)).take(limit).toList();

  @override
  Future<List<Track>> savedDownloads() async => const [];

  @override
  Future<void> setSavedDownload(Track track, bool value) async {}

  @override
  Future<List<Track>> notInterested() => _tracks(_hiddenKey);

  @override
  Future<NotInterestedUndo> markNotInterested(Track track) async {
    final history = await _tracks(_histKey);
    final at = history.indexOf(track);
    if (at >= 0) {
      history.removeAt(at);
      await _saveTracks(_histKey, history);
    }
    final hidden = (await notInterested())
      ..remove(track)
      ..insert(0, track);
    await _saveTracks(_hiddenKey, hidden);
    return NotInterestedUndo(track, at);
  }

  @override
  Future<void> undoNotInterested(NotInterestedUndo undo) async {
    await _saveTracks(_hiddenKey, (await notInterested())..remove(undo.track));
    final at = undo.data as int?;
    if (at == null || at < 0) return;
    final history = (await _tracks(_histKey))..remove(undo.track);
    history.insert(at.clamp(0, history.length), undo.track);
    await _saveTracks(_histKey, history);
  }
}
