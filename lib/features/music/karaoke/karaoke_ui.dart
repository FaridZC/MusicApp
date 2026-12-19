import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/messenger.dart';
import '../../../shared/app_sheet.dart';
import '../../../shared/glass.dart';
import '../data/download_repository.dart';
import '../data/music_source.dart';
import '../player/player_controller.dart';
import 'karaoke_controller.dart';

/// Botón de micrófono flotante (en la letra), como en Apple Music. Muestra
/// un anillo con el avance mientras se prepara la canción.
class KaraokeButton extends ConsumerWidget {
  const KaraokeButton({super.key, required this.track});
  final Track track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = ref.watch(karaokeProvider);
    final scheme = Theme.of(context).colorScheme;
    final active = k.isActive(track);
    final progress = k.progressOf(track) ?? k.modelProgress;
    final busy = progress != null || k.mixing;
    return Semantics(
      button: true,
      label: active ? 'Apagar karaoke' : 'Karaoke',
      child: PressScale(
        child: SizedBox.square(
          dimension: 56,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GlassSurface(
                circle: true,
                opacity: active ? 0.9 : 0.5,
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: const ValueKey('karaoke'),
                    customBorder: const CircleBorder(),
                    onTap: () => openKaraoke(context, ref, track),
                    child: Icon(
                      active ? Icons.mic_rounded : Icons.mic_none_rounded,
                      size: 28,
                      color: active ? scheme.primary : scheme.onSurface,
                    ),
                  ),
                ),
              ),
              if (busy)
                IgnorePointer(
                  child: CircularProgressIndicator(
                    value: k.mixing ? null : progress,
                    strokeWidth: 3,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Barra con el volumen de la voz, visible con el karaoke encendido.
class KaraokeBar extends ConsumerStatefulWidget {
  const KaraokeBar({super.key, required this.track});
  final Track track;

  @override
  ConsumerState<KaraokeBar> createState() => _KaraokeBarState();
}

class _KaraokeBarState extends ConsumerState<KaraokeBar> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final k = ref.watch(karaokeProvider);
    if (!k.isActive(widget.track)) return const SizedBox.shrink();
    final value = _dragging ?? k.voice;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
      child: GlassSurface(
        borderRadius: BorderRadius.circular(24),
        opacity: 0.45,
        shadow: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(
            children: [
              const Icon(Icons.record_voice_over_outlined, size: 20),
              const SizedBox(width: 8),
              Text('Voz ${(value * 100).round()} %'),
              Expanded(
                child: Slider(
                  value: value,
                  divisions: 10,
                  onChanged: k.mixing
                      ? null
                      : (v) {
                          setState(() => _dragging = v);
                          // Voz en vivo: se oye mientras arrastras.
                          final karaoke = ref.read(karaokeProvider.notifier);
                          if (karaoke.liveVoice) {
                            unawaited(karaoke.setVoice(v, save: false));
                          }
                        },
                  onChangeEnd: (v) async {
                    setState(() => _dragging = null);
                    try {
                      await ref.read(karaokeProvider.notifier).setVoice(v);
                    } catch (_) {
                      showAppMessage('No se pudo cambiar el volumen de la voz');
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Toque en el micrófono: según el caso avisa, descarga el modelo, prepara
/// la canción, o enciende / apaga el karaoke.
Future<void> openKaraoke(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  HapticFeedback.selectionClick();
  final karaoke = ref.read(karaokeProvider.notifier);
  final k = ref.read(karaokeProvider);

  if (k.isActive(track)) {
    await karaoke.disable();
    return;
  }
  switch (karaoke.blockFor(track)) {
    case KaraokeBlock.unsupported:
      showAppMessage('El karaoke no está disponible en este dispositivo');
      return;
    case KaraokeBlock.notDownloaded:
      await _askDownload(context, ref, track);
      return;
    case null:
  }
  if (k.progressOf(track) != null || k.modelProgress != null) {
    showAppMessage('Preparando el karaoke… puedes seguir escuchando');
    return;
  }
  if (!k.warned || (!k.isReady(track))) {
    if (!context.mounted) return;
    final go = await _warn(context, ref, track, firstTime: !k.warned);
    if (go != true) return;
  }
  if (!ref.read(karaokeProvider).isReady(track)) {
    showAppMessage('Preparando el karaoke… puedes seguir escuchando');
    try {
      await karaoke.prepare(track);
    } catch (e) {
      _showError('No se pudo preparar el karaoke', e);
      return;
    }
    final took = karaoke.lastPrepare;
    // Si mientras tanto cambiaste de canción, no se enciende en otra.
    if (ref.read(playerProvider).current?.key != track.key) {
      showAppMessage('Karaoke listo para «${track.title}» 🎤');
      return;
    }
    showAppMessage(
      took == null
          ? '¡Karaoke listo! 🎤'
          : '¡Karaoke listo en ${KaraokeTimes.format(took.total)}! 🎤 '
                '(${took.detail})',
    );
  }
  try {
    await karaoke.enable(track);
  } catch (e) {
    _showError('No se pudo encender el karaoke', e);
  }
}

/// Aviso con el motivo y un botón para copiarlo (sirve para reportarlo).
void _showError(String title, Object error) {
  final detail = error is PlatformException
      ? (error.message ?? error.code)
      : '$error';
  showAppMessage(
    '$title: $detail',
    actionLabel: 'Copiar',
    onAction: () => Clipboard.setData(ClipboardData(text: '$title: $detail')),
  );
}

Future<void> _askDownload(BuildContext context, WidgetRef ref, Track track) =>
    showAppSheet<void>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetHeader(title: 'Karaoke', icon: Icons.mic_rounded),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(
              'El karaoke funciona con canciones descargadas: la app separa '
              'la voz del archivo guardado en tu celular.',
            ),
          ),
          if (ref.read(downloadsSupportedProvider))
            SheetAction(
              icon: Icons.download_rounded,
              label: 'Descargar esta canción',
              highlighted: true,
              onTap: () {
                Navigator.of(sheet).pop();
                unawaited(ref.read(downloadsProvider.notifier).download(track));
                showAppMessage(
                  'Descargando… cuando termine, toca otra vez el micrófono',
                );
              },
            ),
          const SizedBox(height: 12),
        ],
      ),
    );

/// Aviso de rendimiento y batería antes de preparar una canción.
Future<bool?> _warn(
  BuildContext context,
  WidgetRef ref,
  Track track, {
  required bool firstTime,
}) {
  final modelReady = ref.read(karaokeProvider).modelReady;
  return showAppSheet<bool>(
    context: context,
    builder: (sheet) {
      final text = Theme.of(context).textTheme;
      Widget point(IconData icon, String s) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 22),
            const SizedBox(width: 12),
            Expanded(child: Text(s, style: text.bodyMedium)),
          ],
        ),
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetHeader(title: 'Modo karaoke', icon: Icons.mic_rounded),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Una IA separa la voz de la música en tu celular. Se hace '
                  'una sola vez por canción; después el karaoke va fluido.',
                  style: text.bodyLarge,
                ),
                const SizedBox(height: 16),
                point(
                  Icons.speed_rounded,
                  'Usa mucho el procesador: puede tardar de 1 a varios '
                  'minutos por canción y el celular puede ir más lento o '
                  'calentarse un poco mientras tanto.',
                ),
                point(
                  Icons.battery_alert_outlined,
                  'Gasta más batería de lo normal mientras prepara la '
                  'canción.',
                ),
                if (!modelReady)
                  point(
                    Icons.cloud_download_outlined,
                    'La primera vez descarga el modelo de IA '
                    '(unos $karaokeModelMb MB). Mejor con wifi.',
                  ),
                point(
                  Icons.sd_storage_outlined,
                  'Guarda la voz y la música separadas (unos 8 MB por '
                  'canción).',
                ),
                point(
                  Icons.tune_rounded,
                  'La separación es muy buena pero no perfecta: a veces '
                  'queda un poco de eco de la voz.',
                ),
              ],
            ),
          ),
          SheetAction(
            icon: Icons.mic_rounded,
            label: firstTime ? 'Entendido, preparar' : 'Preparar esta canción',
            highlighted: true,
            onTap: () async {
              await ref.read(karaokeProvider.notifier).acceptWarning();
              if (sheet.mounted) Navigator.of(sheet).pop(true);
            },
          ),
          SheetAction(
            icon: Icons.close_rounded,
            label: 'Ahora no',
            index: 1,
            onTap: () => Navigator.of(sheet).pop(false),
          ),
          const SizedBox(height: 12),
        ],
      );
    },
  );
}
