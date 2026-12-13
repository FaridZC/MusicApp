import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

const _channel = MethodChannel('musicapp/crash');

/// Si la app se cerró de golpe la última vez (Android), muestra el error
/// guardado con un botón para copiarlo y enviarlo.
Future<void> showLastCrash(GoRouter router) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  String? report;
  try {
    report = await _channel.invokeMethod<String>('last');
  } catch (_) {
    return;
  }
  final context = router.routerDelegate.navigatorKey.currentContext;
  if (report == null || context == null || !context.mounted) return;
  final text = report;
  await showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      icon: const Icon(Icons.bug_report_outlined),
      title: const Text('La app se cerró la última vez'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Copia este detalle y envíalo para poder arreglarlo:'),
              const SizedBox(height: 12),
              SelectableText(
                text,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(),
          child: const Text('Cerrar'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.copy_rounded),
          label: const Text('Copiar'),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: text));
            Navigator.of(dialog).pop();
          },
        ),
      ],
    ),
  );
}
