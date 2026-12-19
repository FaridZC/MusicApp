import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Repositorio público donde GitHub Actions publica cada APK e IPA ("build-N").
const updatesRepo = 'FaridZC/MusicApp';

/// Una versión publicada en GitHub Releases.
class AppRelease {
  const AppRelease({
    required this.build,
    required this.fileUrl,
    required this.notes,
    required this.publishedAt,
    this.pageUrl,
  });

  /// Número de "build-N": es el mismo número de versión del APK y del IPA.
  final int build;

  /// Enlace de descarga del archivo de este sistema (.apk o .ipa).
  final String fileUrl;

  /// Página de la versión en GitHub (en iPhone se abre para bajar el IPA).
  final String? pageUrl;

  /// Qué cambió (líneas útiles del mensaje del commit).
  final List<String> notes;
  final DateTime? publishedAt;

  /// Las notas separadas en Nuevas funciones, Mejoras, Correcciones y otras.
  List<ReleaseNote> get groupedNotes => [
    for (final kind in NoteKind.values)
      for (final line in notes)
        if (ReleaseNote.parse(line) case final note when note.kind == kind)
          note,
  ];
}

/// Todos los cambios de varias versiones juntos en un solo resumen (sin
/// separar por versión), agrupados por tipo y sin repetidos. Las líneas sin
/// etiqueta (mensajes técnicos de versiones viejas) solo se usan si ninguna
/// versión trae cambios con etiqueta.
List<ReleaseNote> combinedNotes(List<AppRelease> releases) {
  final all = [for (final r in releases) ...r.groupedNotes];
  final labeled = all.where((n) => n.kind != NoteKind.other).toList();
  final source = labeled.isEmpty ? all : labeled;
  final seen = <String>{};
  return [
    for (final kind in NoteKind.values)
      for (final n in source)
        if (n.kind == kind && seen.add(n.text.toLowerCase().trim())) n,
  ];
}

/// Tipo de cambio, según la etiqueta con la que empieza la línea.
enum NoteKind {
  feature('Nuevas funciones'),
  improvement('Mejoras'),
  fix('Correcciones'),
  other('');

  const NoteKind(this.title);

  /// Título del grupo en la ventana ('' = sin título).
  final String title;
}

/// Sistema al que va dirigido un cambio.
enum NotePlatform { android, ios }

/// Sistema de este celular para filtrar las notas (null en web/escritorio).
NotePlatform? get currentNotePlatform => kIsWeb
    ? null
    : switch (defaultTargetPlatform) {
        TargetPlatform.android => NotePlatform.android,
        TargetPlatform.iOS => NotePlatform.ios,
        _ => null,
      };

/// Una línea de las notas: "Nuevo: …", "Mejora: …", "Corrección: …" o sin
/// etiqueta (versiones viejas). Con "(iPhone)" o "(Android)" antes de los dos
/// puntos ("Corrección (iPhone): …") el cambio es solo para ese sistema.
class ReleaseNote {
  const ReleaseNote(this.kind, this.text, {this.platform});
  final NoteKind kind;
  final String text;

  /// Solo para este sistema; null = para todos.
  final NotePlatform? platform;

  /// ¿Le sirve este cambio a [target]? (null = se muestra todo).
  bool appliesTo(NotePlatform? target) =>
      platform == null || target == null || platform == target;

  static final _label = RegExp(
    r'^(nuevo|nueva|nueva función|novedad|mejora|corrección|correccion|arreglo)'
    r'\s*(?:\((iphone|ios|android)\))?\s*:\s*',
    caseSensitive: false,
  );

  static ReleaseNote parse(String line) {
    final match = _label.firstMatch(line);
    if (match == null) return ReleaseNote(NoteKind.other, line);
    final text = line.substring(match.end);
    final kind = switch (match.group(1)!.toLowerCase()) {
      'mejora' => NoteKind.improvement,
      'corrección' || 'correccion' || 'arreglo' => NoteKind.fix,
      _ => NoteKind.feature,
    };
    final platform = switch (match.group(2)?.toLowerCase()) {
      'android' => NotePlatform.android,
      'iphone' || 'ios' => NotePlatform.ios,
      _ => null,
    };
    return ReleaseNote(kind, text, platform: platform);
  }
}

/// Archivo de instalación de este sistema: '.ipa' en iPhone, '.apk' en el resto.
String get updateFileSuffix =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS ? '.ipa' : '.apk';

/// Lee la respuesta de `GET /repos/{repo}/releases` y devuelve la versión
/// más nueva que trae un archivo [suffix] (.apk o .ipa), o null si no hay.
AppRelease? newestRelease(
  List<dynamic> releases, {
  String suffix = '.apk',
  NotePlatform? platform,
}) =>
    newerReleases(releases, 0, suffix: suffix, platform: platform).firstOrNull;

/// Todas las versiones con archivo [suffix] más nuevas que [installed], de la
/// más nueva a la más vieja (las que el usuario se saltó también, con sus
/// cambios). Las versiones sin IPA no cuentan en iPhone, y viceversa. Con
/// [platform], las notas del otro sistema se quitan y una versión cuyos
/// cambios eran todos para el otro sistema no cuenta como actualización.
List<AppRelease> newerReleases(
  List<dynamic> releases,
  int installed, {
  String suffix = '.apk',
  NotePlatform? platform,
}) {
  final found = <int, AppRelease>{};
  for (final r in releases.whereType<Map<String, dynamic>>()) {
    if (r['draft'] == true) continue;
    final match = RegExp(r'^build-(\d+)$').firstMatch('${r['tag_name']}');
    if (match == null) continue;
    final build = int.parse(match.group(1)!);
    final file = (r['assets'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where((a) => '${a['name']}'.endsWith(suffix))
        .firstOrNull;
    if (file == null || build <= installed) continue;
    final all = releaseNotes(r['body'] as String?);
    final notes = [
      for (final line in all)
        if (ReleaseNote.parse(line).appliesTo(platform)) line,
    ];
    if (all.isNotEmpty && notes.isEmpty) continue; // Solo era para el otro.
    found[build] = AppRelease(
      build: build,
      fileUrl: file['browser_download_url'] as String,
      pageUrl: r['html_url'] as String?,
      notes: notes,
      publishedAt: DateTime.tryParse('${r['published_at']}'),
    );
  }
  return found.values.toList()..sort((a, b) => b.build.compareTo(a.build));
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

/// Busca actualizaciones en Android (APK) y en iPhone (IPA para Sideloadly).
/// En la web no hace falta.
bool get updatesSupported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// En iPhone una app no puede instalarse sola: solo avisa y abre la descarga
/// del IPA, que se vuelve a instalar con Sideloadly desde la computadora.
bool get selfInstallSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class UpdateCheck {
  const UpdateCheck({
    required this.installed,
    this.release,
    this.missed = const [],
  });

  /// Número de versión instalado (1 = APK antiguo, anterior a la firma fija).
  final int installed;

  /// La versión más nueva publicada.
  final AppRelease? release;

  /// Versiones más nuevas que la instalada, de la más nueva a la más vieja.
  final List<AppRelease> missed;

  bool get available => release != null && release!.build > installed;
}

/// Qué hacer al abrir la app si hay una versión nueva.
class StartupUpdate {
  const StartupUpdate(this.check, {required this.popup});
  final UpdateCheck check;

  /// true: ventana flotante; false: aviso pequeño abajo.
  final bool popup;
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
    final releases = jsonDecode(res.body) as List<dynamic>;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastCheckKey, DateTime.now().millisecondsSinceEpoch);
    final suffix = updateFileSuffix;
    return UpdateCheck(
      installed: installed,
      release: newestRelease(
        releases,
        suffix: suffix,
        platform: currentNotePlatform,
      ),
      missed: newerReleases(
        releases,
        installed,
        suffix: suffix,
        platform: currentNotePlatform,
      ),
    );
  }

  /// Revisa al abrir la app. Devuelve qué mostrar: la ventana flotante la
  /// primera vez que se ve una versión nueva, y después solo un aviso
  /// pequeño, como máximo una vez al día.
  Future<StartupUpdate?> checkOnStart() async {
    if (!updatesSupported) return null;
    // La app ya se abrió con la versión nueva: los APK bajados sobran.
    await removeDownloadedApks();
    final prefs = await SharedPreferences.getInstance();
    try {
      final last = prefs.getInt(_lastCheckKey) ?? 0;
      final result = await check();
      if (!result.available) return null;
      final build = result.release!.build;
      if (prefs.getInt(_announcedKey) != build) {
        await prefs.setInt(_announcedKey, build);
        return StartupUpdate(result, popup: true);
      }
      final elapsed = DateTime.now().millisecondsSinceEpoch - last;
      if (elapsed < const Duration(hours: 20).inMilliseconds) return null;
      return StartupUpdate(result, popup: false);
    } catch (_) {
      return null; // Sin internet: ya lo intentará la próxima vez.
    }
  }

  /// Descarga el APK y abre el instalador de Android.
  Stream<OtaEvent> install(AppRelease release) async* {
    await removeDownloadedApks();
    yield* OtaUpdate().execute(
      release.fileUrl,
      destinationFilename: 'music-app-${release.build}.apk',
    );
  }

  /// Borra los APK que ota_update dejó en `files/ota_update` (unos 130 MB
  /// cada uno). El paquete nunca los borra, y como cada versión tiene otro
  /// nombre, se iban sumando en "Otros datos" con cada actualización.
  static Future<void> removeDownloadedApks() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final dir = Directory(
        '${(await getApplicationSupportDirectory()).path}/ota_update',
      );
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  static const _lastCheckKey = 'updates.lastCheck';

  /// Última versión que ya se anunció con la ventana flotante.
  static const _announcedKey = 'updates.announced';
}

final updaterProvider = Provider<Updater>((ref) => Updater());

/// Versión instalada, para mostrarla en Ajustes.
final installedVersionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return 'Versión ${info.buildNumber}';
});
