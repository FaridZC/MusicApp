import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/messenger.dart';
import '../music/data/download_repository.dart';
import '../music/karaoke/karaoke_controller.dart';
import '../music/presentation/music_widgets.dart';

/// Cuánto ocupa la app, por partes.
class StorageUsage {
  const StorageUsage({
    required this.downloads,
    required this.karaokeModel,
    required this.karaokeTracks,
    required this.cache,
    required this.other,
  });

  /// Canciones descargadas (audio y portada).
  final int downloads;

  /// Modelo de IA del karaoke.
  final int karaokeModel;

  /// Canciones preparadas para karaoke, por carpeta ([karaokeKey]).
  final Map<String, int> karaokeTracks;

  /// Archivos temporales e imágenes guardadas.
  final int cache;

  /// Lo demás (ajustes, datos de la cuenta, del sistema).
  final int other;

  int get karaoke =>
      karaokeModel + karaokeTracks.values.fold(0, (a, b) => a + b);
  int get total => downloads + karaoke + cache + other;
}

/// Rutas que se miden (se pasan a otro isolate como texto).
typedef StoragePaths = ({
  String support,
  String documents,
  String cache,
  String downloads,
  String karaoke,
  String model,
});

final storageUsageProvider = FutureProvider.autoDispose<StorageUsage>((
  ref,
) async {
  final karaoke = ref.read(karaokeProvider.notifier);
  final support = await getApplicationSupportDirectory();
  final paths = (
    support: support.path,
    documents: (await getApplicationDocumentsDirectory()).path,
    cache: (await getTemporaryDirectory()).path,
    downloads: '${support.path}/descargas',
    karaoke: (await karaoke.folder()).path,
    model: await karaoke.modelFolder(),
  );
  return _measureInBackground(paths);
});

// Función aparte: al otro isolate solo van las rutas (no `ref` ni el
// controlador del karaoke, que no se pueden mandar).
Future<StorageUsage> _measureInBackground(StoragePaths paths) =>
    Isolate.run(() => measureStorage(paths));

/// Mide las carpetas de la app. Público para las pruebas.
StorageUsage measureStorage(StoragePaths p) {
  int size(String path) {
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type == FileSystemEntityType.file) return File(path).lengthSync();
    if (type != FileSystemEntityType.directory) return 0;
    var total = 0;
    try {
      for (final e in Directory(
        path,
      ).listSync(recursive: true, followLinks: false)) {
        if (e is File) {
          try {
            total += e.lengthSync();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

  final downloads = size(p.downloads);
  final model = size(p.model);
  final tracks = <String, int>{};
  final karaokeDir = Directory(p.karaoke);
  if (karaokeDir.existsSync()) {
    for (final e in karaokeDir.listSync()) {
      if (e is Directory && e.path != p.model) {
        tracks[e.path.split('/').last] = size(e.path);
      }
    }
  }
  final karaoke = size(p.karaoke);
  final support = size(p.support);
  final documents = p.documents == p.support ? 0 : size(p.documents);
  return StorageUsage(
    downloads: downloads,
    karaokeModel: model,
    karaokeTracks: tracks,
    cache: size(p.cache),
    other: (support + documents - downloads - karaoke).clamp(0, 1 << 62),
  );
}

/// Vacía la carpeta temporal (no toca la mezcla del karaoke que suena).
Future<void> clearCache({String? keep}) async {
  final dir = await getTemporaryDirectory();
  if (!await dir.exists()) return;
  await for (final e in dir.list(followLinks: false)) {
    if (keep != null && e.path == keep) continue;
    try {
      await e.delete(recursive: true);
    } catch (_) {}
  }
  PaintingBinding.instance.imageCache.clear();
}

/// Ajustes > Almacenamiento: cuánto ocupa cada cosa y botones para liberar
/// espacio (canciones descargadas, karaoke, caché).
class StorageScreen extends ConsumerWidget {
  const StorageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(storageUsageProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Almacenamiento')),
      body: usage.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('No se pudo medir: $e')),
        data: (u) => _StorageBody(usage: u),
      ),
    );
  }
}

class _StorageBody extends ConsumerWidget {
  const _StorageBody({required this.usage});
  final StorageUsage usage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final downloads = ref.watch(downloadsProvider).items.values.toList()
      ..sort((a, b) => b.bytes.compareTo(a.bytes));
    // Nombre de la canción de cada carpeta del karaoke.
    final names = {
      for (final d in ref.watch(downloadsProvider).items.values)
        karaokeKey(d.track): d,
    };
    final karaokeTracks = usage.karaokeTracks.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    // El karaoke solo existe en Android: en iPhone no se muestra.
    final showKaraoke = KaraokeController.supported || usage.karaoke > 0;
    final parts = [
      ('Canciones', usage.downloads, scheme.primary),
      if (showKaraoke) ('Karaoke', usage.karaoke, scheme.tertiary),
      ('Caché', usage.cache, scheme.secondary),
      ('Otros', usage.other, scheme.outline),
    ];

    void refresh() => ref.invalidate(storageUsageProvider);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 140),
      children: [
        Text(
          formatBytes(usage.total),
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        Text(
          'Lo que guarda la app en este celular (sin contar la app en sí)',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 14),
        _UsageBar(parts: parts, total: usage.total),
        const SizedBox(height: 10),
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            for (final (label, bytes, color) in parts)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(radius: 5, backgroundColor: color),
                  const SizedBox(width: 6),
                  Text('$label · ${formatBytes(bytes)}'),
                ],
              ),
          ],
        ),
        const SizedBox(height: 20),

        // Canciones descargadas.
        _Section(
          icon: Icons.download_done_rounded,
          title: 'Canciones descargadas',
          subtitle:
              '${downloads.length} ${downloads.length == 1 ? 'canción' : 'canciones'} · '
              '${formatBytes(usage.downloads)}',
          actionLabel: downloads.isEmpty ? null : 'Borrar todas',
          collapsible: true,
          onAction: () async {
            final ok = await _confirm(
              context,
              '¿Borrar todas las descargas?',
              'Las canciones ya no se podrán escuchar sin internet. '
                  'También se borra su karaoke.',
            );
            if (!ok) return;
            final controller = ref.read(downloadsProvider.notifier);
            final karaoke = ref.read(karaokeProvider.notifier);
            for (final d in downloads) {
              await controller.remove(d.track);
              await karaoke.removeTrack(karaokeKey(d.track));
            }
            showAppMessage('Descargas borradas');
            refresh();
          },
          children: [
            for (final d in downloads)
              _ItemTile(
                leading: Artwork(d.track.artworkUrl, size: 44, radius: 8),
                title: d.track.title,
                subtitle: '${d.track.artist} · ${formatBytes(d.bytes)}',
                onDelete: () async {
                  await ref.read(downloadsProvider.notifier).remove(d.track);
                  await ref
                      .read(karaokeProvider.notifier)
                      .removeTrack(karaokeKey(d.track));
                  refresh();
                },
              ),
          ],
        ),

        // Karaoke (solo Android).
        if (showKaraoke)
          _Section(
            icon: Icons.mic_rounded,
            title: 'Karaoke',
            subtitle: usage.karaoke == 0
                ? 'Nada guardado'
                : formatBytes(usage.karaoke),
            actionLabel: usage.karaoke == 0 ? null : 'Borrar todo',
            collapsible: true,
            onAction: () async {
              final ok = await _confirm(
                context,
                '¿Borrar todo el karaoke?',
                'Se borran el modelo de IA y las canciones preparadas. '
                    'Se vuelven a descargar y preparar al usar el karaoke.',
              );
              if (!ok) return;
              await ref.read(karaokeProvider.notifier).removeAll();
              showAppMessage('Karaoke borrado');
              refresh();
            },
            children: [
              if (usage.karaokeModel > 0)
                _ItemTile(
                  leading: const _IconBox(Icons.memory_rounded),
                  title: 'Modelo de IA',
                  subtitle:
                      '${formatBytes(usage.karaokeModel)} · se vuelve a '
                      'descargar si lo necesitas',
                  onDelete: () async {
                    await ref.read(karaokeProvider.notifier).removeModel();
                    refresh();
                  },
                ),
              for (final e in karaokeTracks)
                _ItemTile(
                  leading: names[e.key] == null
                      ? const _IconBox(Icons.music_note_rounded)
                      : Artwork(
                          names[e.key]!.track.artworkUrl,
                          size: 44,
                          radius: 8,
                        ),
                  title:
                      names[e.key]?.track.title ?? 'Canción ya no descargada',
                  subtitle: 'Voz y música separadas · ${formatBytes(e.value)}',
                  onDelete: () async {
                    await ref.read(karaokeProvider.notifier).removeTrack(e.key);
                    refresh();
                  },
                ),
            ],
          ),

        // Caché.
        _Section(
          icon: Icons.cleaning_services_outlined,
          title: 'Caché',
          subtitle:
              '${formatBytes(usage.cache)} · imágenes y archivos temporales. '
              'Se puede borrar sin perder nada.',
          actionLabel: usage.cache == 0 ? null : 'Vaciar',
          onAction: () async {
            await clearCache(keep: ref.read(karaokeProvider.notifier).mixPath);
            showAppMessage('Caché vaciada');
            refresh();
          },
          children: const [],
        ),

        _Section(
          icon: Icons.settings_outlined,
          title: 'Otros datos',
          subtitle:
              '${formatBytes(usage.other)} · ajustes, sesión y datos que '
              'la app necesita para funcionar.',
          children: const [],
        ),
      ],
    );
  }
}

Future<bool> _confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    ) ??
    false;

class _UsageBar extends StatelessWidget {
  const _UsageBar({required this.parts, required this.total});
  final List<(String, int, Color)> parts;
  final int total;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        height: 14,
        child: total == 0
            ? ColoredBox(color: scheme.surfaceContainerHighest)
            : Row(
                children: [
                  for (final (_, bytes, color) in parts)
                    if (bytes > 0)
                      Expanded(
                        // Al menos un poquito, para que se vea.
                        flex: (bytes * 1000 ~/ total).clamp(8, 1000),
                        child: ColoredBox(color: color),
                      ),
                ],
              ),
      ),
    );
  }
}

/// Tarjeta de una parte del almacenamiento. Con [collapsible], la lista
/// empieza cerrada y se abre tocando el título (así, con muchas canciones,
/// no hay que bajar tanto para llegar a lo demás).
class _Section extends StatefulWidget {
  const _Section({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
    this.actionLabel,
    this.onAction,
    this.collapsible = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool collapsible;

  @override
  State<_Section> createState() => _SectionState();
}

class _SectionState extends State<_Section> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canToggle = widget.collapsible && widget.children.isNotEmpty;
    final showChildren = !widget.collapsible || _open;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              onTap: canToggle ? () => setState(() => _open = !_open) : null,
              leading: Icon(widget.icon, color: scheme.primary),
              title: Text(
                widget.title,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(widget.subtitle),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.actionLabel != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.error,
                      ),
                      onPressed: widget.onAction,
                      child: Text(widget.actionLabel!),
                    ),
                  if (canToggle)
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        Icons.expand_more_rounded,
                        semanticLabel: _open ? 'Cerrar lista' : 'Ver lista',
                      ),
                    ),
                ],
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: showChildren
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: widget.children,
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onDelete,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final Future<void> Function() onDelete;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    leading: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox.square(dimension: 44, child: leading),
    ),
    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: IconButton(
      tooltip: 'Borrar',
      icon: const Icon(Icons.delete_outline_rounded),
      onPressed: onDelete,
    ),
  );
}

class _IconBox extends StatelessWidget {
  const _IconBox(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Icon(icon),
  );
}
