import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../player/youtube_stream_source.dart';

import '../../../core/messenger.dart';
import 'music_providers.dart';
import 'music_source.dart';
import 'newpipe_streams.dart';
import 'youtube_direct_source.dart';

/// Una canción guardada en el celular para escucharla sin internet.
class DownloadedTrack {
  const DownloadedTrack({
    required this.track,
    required this.audioPath,
    required this.bytes,
    this.artPath,
  });

  final Track track;
  final String audioPath;
  final String? artPath;
  final int bytes;

  Map<String, dynamic> toJson() => {
    'track': track.toJson(),
    'audio': audioPath,
    'art': artPath,
    'bytes': bytes,
  };

  factory DownloadedTrack.fromJson(Map<String, dynamic> j) => DownloadedTrack(
    track: Track.fromJson(j['track'] as Map<String, dynamic>),
    audioPath: j['audio'] as String,
    artPath: j['art'] as String?,
    bytes: j['bytes'] as int? ?? 0,
  );
}

/// Archivos de las descargas, en la carpeta privada de la app (no se ven en
/// la galería ni en otras apps). Un índice en JSON guarda qué hay.
class DownloadRepository {
  DownloadRepository({
    Future<Directory> Function()? baseDir,
    http.Client? client,
  }) : _baseDir = baseDir ?? getApplicationSupportDirectory,
       _client = client ?? http.Client();

  final Future<Directory> Function() _baseDir;
  final http.Client _client;

  /// YouTube frena las descargas de un solo golpe; por partes va rápido
  /// (lo mismo que hace NewPipe).
  static const _chunk = 1024 * 1024;

  Future<Directory> _dir() async {
    final d = Directory('${(await _baseDir()).path}/descargas');
    if (!d.existsSync()) await d.create(recursive: true);
    return d;
  }

  Future<File> _index() async => File('${(await _dir()).path}/indice.json');

  Future<List<DownloadedTrack>> list() async {
    final dir = await _dir();
    final f = await _index();
    if (!f.existsSync()) return [];
    // En iPhone la carpeta de la app cambia de ruta con cada actualización:
    // los archivos se buscan por su nombre dentro de la carpeta actual.
    String here(String path) => '${dir.path}/${path.split('/').last}';
    try {
      return [
        for (final j in jsonDecode(await f.readAsString()) as List)
          if (DownloadedTrack.fromJson(j as Map<String, dynamic>) case final d)
            DownloadedTrack(
              track: d.track,
              audioPath: here(d.audioPath),
              artPath: d.artPath == null ? null : here(d.artPath!),
              bytes: d.bytes,
            ),
      ].where((d) => File(d.audioPath).existsSync()).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _save(List<DownloadedTrack> all) async => (await _index())
      .writeAsString(jsonEncode([for (final d in all) d.toJson()]));

  static String _safe(String key) =>
      key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  /// Descarga el audio (por partes) y la portada. [progress] va de 0 a 1.
  Future<DownloadedTrack> download(
    Track track,
    Stream<MediaLink> links, {
    void Function(double)? progress,
  }) async {
    final dir = await _dir();
    final name = _safe(track.key);
    final errors = <String>[];
    await for (final link in links) {
      // Las listas HLS (iPhone) son para escuchar en línea, no un archivo.
      if (link.url.path.endsWith('.m3u8')) continue;
      final ext = link.url.query.contains('webm') ? 'webm' : 'm4a';
      // El iPhone no reproduce webm: solo se guarda m4a (AAC).
      if (ext == 'webm' && defaultTargetPlatform == TargetPlatform.iOS) {
        continue;
      }
      final file = File('${dir.path}/$name.$ext');
      try {
        final bytes = await _fetch(link, file, progress);
        final art = await _art(track, dir, name);
        final entry = DownloadedTrack(
          track: track,
          audioPath: file.path,
          artPath: art,
          bytes: bytes,
        );
        final all = (await list())..removeWhere((d) => d.track == track);
        await _save([entry, ...all]);
        return entry;
      } catch (e) {
        errors.add('${link.label}: $e');
        if (file.existsSync()) await file.delete();
      }
    }
    throw Exception(
      errors.isEmpty ? 'YouTube no devolvió audio' : errors.take(2).join(' · '),
    );
  }

  Future<int> _fetch(
    MediaLink link,
    File file,
    void Function(double)? progress,
  ) async {
    final sink = file.openWrite();
    var start = 0;
    var requestNumber = 0;
    int? total;
    try {
      while (total == null || start < total) {
        final req = youtubeRangeRequest(
          link.url,
          from: start,
          to: start + _chunk - 1,
          headers: link.headers,
          post: link.postRequests,
          requestNumber: requestNumber++,
        );
        final res = await _client
            .send(req)
            .timeout(const Duration(seconds: 30));
        if (res.statusCode != 206 && res.statusCode != 200) {
          throw Exception('HTTP ${res.statusCode}');
        }
        total ??= _total(res) ?? 0;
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

  static int? _total(http.StreamedResponse res) {
    final range = res.headers['content-range']; // bytes 0-1023/123456
    if (range != null && range.contains('/')) {
      return int.tryParse(range.split('/').last);
    }
    return res.contentLength;
  }

  Future<String?> _art(Track track, Directory dir, String name) async {
    final url = track.artworkUrl;
    if (url == null) return null;
    try {
      final res = await _client
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return null;
      final f = File('${dir.path}/$name.jpg');
      await f.writeAsBytes(res.bodyBytes);
      return f.path;
    } catch (_) {
      return null;
    }
  }

  Future<void> delete(Track track) async {
    final all = await list();
    for (final d in all.where((d) => d.track == track)) {
      for (final p in [d.audioPath, d.artPath]) {
        if (p != null && File(p).existsSync()) await File(p).delete();
      }
    }
    await _save(all.where((d) => d.track != track).toList());
  }
}

/// Estado de las descargas: las listas y el avance de las que están en curso.
class DownloadsState {
  const DownloadsState({this.items = const {}, this.progress = const {}});

  /// Descargadas, por [Track.key].
  final Map<String, DownloadedTrack> items;

  /// En curso, por [Track.key], de 0 a 1.
  final Map<String, double> progress;

  bool has(Track t) => items.containsKey(t.key);
  double? progressOf(Track t) => progress[t.key];
  int get totalBytes => items.values.fold(0, (a, d) => a + d.bytes);
  List<Track> get tracks => [for (final d in items.values) d.track];
}

/// Descargas en Android y en iPhone/iPad (en la web y la computadora, no).
final downloadsSupportedProvider = Provider<bool>(
  (ref) =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS),
);

final downloadRepositoryProvider = Provider<DownloadRepository>(
  (ref) => DownloadRepository(),
);

/// Canciones que descargaste en otro celular (con tu cuenta) y que aquí
/// todavía no están.
final missingDownloadsProvider = FutureProvider<List<Track>>((ref) async {
  if (!ref.watch(downloadsSupportedProvider)) return const [];
  ref.watch(downloadsProvider.select((d) => d.items.length));
  final local = ref.read(downloadsProvider);
  try {
    final saved = await ref.watch(libraryRepositoryProvider).savedDownloads();
    return saved.where((t) => !local.has(t)).toList();
  } catch (_) {
    return const [];
  }
});

class DownloadController extends Notifier<DownloadsState> {
  @override
  DownloadsState build() {
    if (ref.watch(downloadsSupportedProvider)) unawaited(_load());
    return const DownloadsState();
  }

  DownloadRepository get _repo => ref.read(downloadRepositoryProvider);

  Future<void> _load() async {
    final List<DownloadedTrack> all;
    try {
      all = await _repo.list();
    } catch (_) {
      return; // Sin carpeta de descargas: la app sigue igual.
    }
    state = DownloadsState(
      items: {for (final d in all) d.track.key: d},
      progress: state.progress,
    );
  }

  /// Archivo local de la canción, si está descargada.
  String? localAudio(Track t) => state.items[t.key]?.audioPath;

  Future<void> download(Track track, {bool quiet = false}) async {
    if (state.has(track) || state.progress.containsKey(track.key)) return;
    final source = ref.read(musicSourceProvider);
    if (source is! YoutubeDirectSource) return;
    _setProgress(track, 0);
    try {
      final d = await _repo.download(
        track,
        source.audioLinks(track.sourceId),
        progress: (p) => _setProgress(track, p),
      );
      state = DownloadsState(
        items: {track.key: d, ...state.items},
        progress: {...state.progress}..remove(track.key),
      );
      _remember(track, true);
      if (!quiet) showAppMessage('Descargada: ${track.title}');
    } catch (e) {
      state = DownloadsState(
        items: state.items,
        progress: {...state.progress}..remove(track.key),
      );
      showAppMessage('No se pudo descargar "${track.title}": $e');
    }
  }

  /// Descarga una lista completa, de a una canción para no saturar.
  Future<void> downloadAll(List<Track> tracks, {String? name}) async {
    final pending = tracks.where((t) => !state.has(t)).toList();
    if (pending.isEmpty) {
      showAppMessage('Ya está todo descargado');
      return;
    }
    showAppMessage(
      'Descargando ${pending.length} canciones${name == null ? '' : ' de "$name"'}…',
    );
    for (final t in pending) {
      await download(t, quiet: true);
    }
    showAppMessage('Descarga terminada');
  }

  /// Anota la descarga en tu cuenta, para poder repetirla en otro celular.
  void _remember(Track track, bool value) {
    unawaited(
      ref
          .read(libraryRepositoryProvider)
          .setSavedDownload(track, value)
          .catchError((Object _) {}),
    );
  }

  Future<void> remove(Track track) async {
    _remember(track, false);
    await _repo.delete(track);
    state = DownloadsState(
      items: {...state.items}..remove(track.key),
      progress: state.progress,
    );
  }

  void _setProgress(Track t, double p) {
    state = DownloadsState(
      items: state.items,
      progress: {...state.progress, t.key: p.clamp(0, 1).toDouble()},
    );
  }
}

final downloadsProvider = NotifierProvider<DownloadController, DownloadsState>(
  DownloadController.new,
);

/// Tamaño legible, p. ej. "12,4 MB".
String formatBytes(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
}

@visibleForTesting
String safeFileName(String key) => DownloadRepository._safe(key);
