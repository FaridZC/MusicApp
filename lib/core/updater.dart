import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Repositorio público donde GitHub Actions publica cada APK ("build-N").
const updatesRepo = 'FaridZC/MusicApp';

/// Una versión publicada en GitHub Releases.
class AppRelease {
  const AppRelease({
    required this.build,
    required this.apkUrl,
    required this.notes,
    required this.publishedAt,
  });

  /// Número de "build-N": es el mismo número de versión del APK.
  final int build;
  final String apkUrl;

  /// Qué cambió (líneas útiles del mensaje del commit).
  final List<String> notes;
  final DateTime? publishedAt;
}

/// Lee la respuesta de `GET /repos/{repo}/releases` y devuelve la versión
/// más nueva que trae un APK, o null si no hay ninguna.
AppRelease? newestRelease(List<dynamic> releases) {
  AppRelease? best;
  for (final r in releases.whereType<Map<String, dynamic>>()) {
    if (r['draft'] == true) continue;
    final match = RegExp(r'^build-(\d+)$').firstMatch('${r['tag_name']}');
    if (match == null) continue;
    final build = int.parse(match.group(1)!);
    final apk = (r['assets'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where((a) => '${a['name']}'.endsWith('.apk'))
        .firstOrNull;
    if (apk == null) continue;
    if (best != null && best.build >= build) continue;
    best = AppRelease(
      build: build,
      apkUrl: apk['browser_download_url'] as String,
      notes: releaseNotes(r['body'] as String?),
      publishedAt: DateTime.tryParse('${r['published_at']}'),
    );
  }
  return best;
}

/// Quita del mensaje del commit lo técnico ("Merge pull request…", firmas,
/// enlaces de sesión) y deja las líneas que describen el cambio.
List<String> releaseNotes(String? body) {
  if (body == null) return const [];
  return [
    for (final raw in const LineSplitter().convert(body))
      if (raw.trim() case final line
          when line.isNotEmpty &&
              !line.startsWith('Merge pull request') &&
              !line.startsWith('Co-Authored-By') &&
              !line.startsWith('Claude-Session') &&
              !line.startsWith('APK generado') &&
              !line.startsWith('http'))
        line.replaceFirst(RegExp(r'^[-*•]\s*'), ''),
  ];
}

/// Busca actualizaciones solo en el APK de Android (en la web no hace falta).
bool get updatesSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class UpdateCheck {
  const UpdateCheck({required this.installed, this.release});

  /// Número de versión instalado (1 = APK antiguo, anterior a la firma fija).
  final int installed;
  final AppRelease? release;

  bool get available => release != null && release!.build > installed;
}

class Updater {
  Updater({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  Future<int> installedBuild() async =>
      int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;

  Future<UpdateCheck> check() async {
    final installed = await installedBuild();
    final res = await _client
        .get(
          Uri.https('api.github.com', '/repos/$updatesRepo/releases', {
            'per_page': '15',
          }),
          headers: {'Accept': 'application/vnd.github+json'},
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('GitHub respondió ${res.statusCode}');
    }
    final release = newestRelease(jsonDecode(res.body) as List<dynamic>);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastCheckKey, DateTime.now().millisecondsSinceEpoch);
    return UpdateCheck(installed: installed, release: release);
  }

  /// Revisa sola como máximo una vez al día (al abrir la app).
  Future<UpdateCheck?> checkDaily() async {
    if (!updatesSupported) return null;
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getInt(_lastCheckKey) ?? 0;
    final elapsed = DateTime.now().millisecondsSinceEpoch - last;
    if (elapsed < const Duration(hours: 20).inMilliseconds) return null;
    try {
      return await check();
    } catch (_) {
      return null; // Sin internet: ya lo intentará mañana.
    }
  }

  /// Descarga el APK y abre el instalador de Android.
  Stream<OtaEvent> install(AppRelease release) => OtaUpdate().execute(
    release.apkUrl,
    destinationFilename: 'music-app-${release.build}.apk',
  );

  static const _lastCheckKey = 'updates.lastCheck';
}

final updaterProvider = Provider<Updater>((ref) => Updater());

/// Versión instalada, para mostrarla en Ajustes.
final installedVersionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return 'Versión ${info.buildNumber}';
});
