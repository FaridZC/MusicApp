import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ota_update/ota_update.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/messenger.dart';
import '../../core/updater.dart';
import '../../shared/app_sheet.dart';

/// Ventana "Buscar actualizaciones": revisa GitHub Releases y, si hay una
/// versión nueva, la descarga y abre el instalador de Android. En iPhone
/// abre la descarga del IPA para instalarlo otra vez con Sideloadly.
Future<void> checkForUpdates(BuildContext context, {UpdateCheck? known}) =>
    showAppSheet<void>(
      context: context,
      builder: (_) => _UpdateSheet(known: known),
    );

/// Al abrir la app: la primera vez que hay una versión nueva sale la ventana
/// flotante con sus cambios; después, como máximo una vez al día, un aviso
/// discreto con el botón "Ver".
Future<void> checkForUpdatesOnStart(WidgetRef ref, GoRouter router) async {
  final result = await ref.read(updaterProvider).checkOnStart();
  if (result == null) return;
  void open() {
    final context = router.routerDelegate.navigatorKey.currentContext;
    if (context != null && context.mounted) {
      checkForUpdates(context, known: result.check);
    }
  }

  if (result.popup) return open();
  showAppMessage(
    'Hay una versión nueva de la app',
    actionLabel: 'Ver',
    onAction: open,
  );
}

class _UpdateSheet extends ConsumerStatefulWidget {
  const _UpdateSheet({this.known});
  final UpdateCheck? known;

  @override
  ConsumerState<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends ConsumerState<_UpdateSheet> {
  UpdateCheck? _check;
  String? _error;

  /// Progreso de la descarga (0-1) mientras se baja el APK.
  double? _progress;
  bool _installing = false;
  StreamSubscription<OtaEvent>? _sub;

  @override
  void initState() {
    super.initState();
    _check = widget.known;
    if (_check == null) _load();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _check = null;
    });
    try {
      final check = await ref.read(updaterProvider).check();
      if (mounted) setState(() => _check = check);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudo revisar. ¿Tienes internet?');
      }
    }
  }

  /// iPhone: la app no puede instalarse sola; abre la versión en GitHub
  /// para bajar el IPA.
  Future<void> _openDownload(AppRelease release) async {
    final url = Uri.parse(release.pageUrl ?? release.fileUrl);
    final ok = await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      setState(() => _error = 'No se pudo abrir la descarga.');
    }
  }

  void _install(AppRelease release) {
    if (!selfInstallSupported) {
      _openDownload(release);
      return;
    }
    setState(() {
      _progress = 0;
      _error = null;
    });
    _sub = ref
        .read(updaterProvider)
        .install(release)
        .listen(
          (e) {
            if (!mounted) return;
            setState(() {
              switch (e.status) {
                case OtaStatus.DOWNLOADING:
                  _progress = (double.tryParse(e.value ?? '') ?? 0) / 100;
                case OtaStatus.INSTALLING:
                case OtaStatus.INSTALLATION_DONE:
                  _progress = 1;
                  _installing = true;
                case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
                  _progress = null;
                  _error =
                      'Permite "Instalar apps desconocidas" para Music App '
                      'en los ajustes del celular y vuelve a intentarlo.';
                case OtaStatus.CANCELED:
                  _progress = null;
                default:
                  _progress = null;
                  _error = 'No se pudo actualizar. Intenta de nuevo.';
              }
            });
          },
          onError: (_) {
            if (mounted) {
              setState(() {
                _progress = null;
                _error = 'No se pudo descargar. Intenta de nuevo.';
              });
            }
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    final check = _check;
    final release = check?.release;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    final Widget body;
    if (check == null && _error == null) {
      body = const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (check == null || !check.available) {
      body = Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Text(
          _error ?? 'Ya tienes la última versión (${check!.installed}).',
          style: text.bodyLarge,
        ),
      );
    } else {
      final missed = check.missed.isEmpty ? [release!] : check.missed;
      body = Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Versión ${release!.build} disponible',
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            Text(
              missed.length > 1
                  ? 'Tienes la ${check.installed}. Esto es lo nuevo desde '
                        'entonces (${missed.length} versiones):'
                  : 'Tienes la ${check.installed}.',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            // Un solo resumen de todo lo que falta, corto al principio.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.42,
              ),
              child: SingleChildScrollView(
                child: _NotesSummary(notes: combinedNotes(missed)),
              ),
            ),
            const SizedBox(height: 12),
            if (_progress != null) ...[
              LinearProgressIndicator(value: _progress),
              const SizedBox(height: 8),
              Text(
                _installing
                    ? 'Abriendo el instalador… toca "Instalar".'
                    : 'Descargando ${(_progress! * 100).round()} %',
              ),
            ] else ...[
              if (_error != null) ...[
                Text(_error!, style: TextStyle(color: scheme.error)),
                const SizedBox(height: 12),
              ],
              if (!selfInstallSupported) ...[
                Text(
                  'En iPhone la app no puede actualizarse sola: descarga el '
                  'archivo .ipa e instálalo otra vez con Sideloadly desde tu '
                  'computadora. Tus datos se conservan.',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.download_rounded),
                  label: Text(
                    selfInstallSupported ? 'Actualizar' : 'Descargar .ipa',
                  ),
                  onPressed: () => _install(release),
                ),
              ),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Más tarde'),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SheetHeader(
          title: check?.available == true
              ? 'Actualización disponible'
              : 'Actualizaciones',
          icon: Icons.system_update_outlined,
        ),
        body,
        if (_error != null && check == null)
          TextButton(onPressed: _load, child: const Text('Reintentar')),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Resumen de cambios: primero solo lo nuevo (hasta [_preview] líneas) y
/// cuántas mejoras y correcciones hay; "Ver todos los cambios" despliega
/// la lista completa, agrupada en Nuevas funciones, Mejoras y Correcciones.
class _NotesSummary extends StatefulWidget {
  const _NotesSummary({required this.notes});
  final List<ReleaseNote> notes;

  @override
  State<_NotesSummary> createState() => _NotesSummaryState();
}

class _NotesSummaryState extends State<_NotesSummary> {
  static const _preview = 4;
  var _all = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final notes = widget.notes;
    if (notes.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          'Mejoras generales.',
          style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
      );
    }
    int count(NoteKind k) => notes.where((n) => n.kind == k).length;
    // Lo que se ve de entrada: lo nuevo primero; si no hay, lo que haya.
    final features = notes.where((n) => n.kind == NoteKind.feature).toList();
    final shown = _all
        ? notes
        : (features.isNotEmpty ? features : notes).take(_preview).toList();
    final hidden = notes.length - shown.length;
    final improvements = count(NoteKind.improvement);
    final fixes = count(NoteKind.fix);
    final rest = [
      if (!_all && features.isNotEmpty && improvements > 0)
        '$improvements ${improvements == 1 ? 'mejora' : 'mejoras'}',
      if (!_all && features.isNotEmpty && fixes > 0)
        '$fixes ${fixes == 1 ? 'corrección' : 'correcciones'}',
    ];

    NoteKind? group;
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final note in shown) ...[
            if (note.kind != group && note.kind.title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 2),
                child: Text(
                  (group = note.kind).title,
                  style: text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('• ${note.text}'),
            ),
          ],
          if (rest.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Y además ${rest.join(' y ')}.',
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          if (hidden > 0)
            TextButton.icon(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              icon: const Icon(Icons.expand_more_rounded),
              label: const Text('Ver todos los cambios'),
              onPressed: () => setState(() => _all = true),
            ),
        ],
      ),
    );
  }
}
