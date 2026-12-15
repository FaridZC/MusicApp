import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ota_update/ota_update.dart';

import '../../core/messenger.dart';
import '../../core/updater.dart';
import '../../shared/app_sheet.dart';

/// Ventana "Buscar actualizaciones": revisa GitHub Releases y, si hay una
/// versión nueva, la descarga y abre el instalador de Android.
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

  void _install(AppRelease release) {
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
                  ? 'Tienes la ${check.installed}. Te faltan '
                        '${missed.length} versiones; estos son sus cambios:'
                  : 'Tienes la ${check.installed}.',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            // Cambios de todas las versiones que faltan, la más nueva arriba.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.42,
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final r in missed)
                      _ReleaseNotes(release: r, showTitle: missed.length > 1),
                  ],
                ),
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
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Actualizar'),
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

/// Cambios de una versión, agrupados en Nuevas funciones, Mejoras y
/// Correcciones (las líneas sin etiqueta van al final, sin título).
class _ReleaseNotes extends StatelessWidget {
  const _ReleaseNotes({required this.release, required this.showTitle});
  final AppRelease release;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final notes = release.groupedNotes;
    NoteKind? group;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showTitle)
            Text(
              'Versión ${release.build}',
              style: text.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.primary,
              ),
            ),
          if (notes.isEmpty)
            Text(
              'Mejoras generales.',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          for (final note in notes) ...[
            if (note.kind != group && note.kind.title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 2),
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
        ],
      ),
    );
  }
}
