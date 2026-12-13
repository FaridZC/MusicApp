import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/music_providers.dart';
import '../presentation/music_widgets.dart';
import 'playback_engine.dart';
import 'player_controller.dart';

const _panelMaxWidth = 480.0;
const _miniHeight = 64.0;
const _navBarHeight = 68.0;

/// Alto aproximado de todo lo que no es video en el reproductor completo.
const _fullPlayerChrome = 430.0;

/// Envuelve toda la app: mantiene vivo un único reproductor (para que la
/// música siga al cambiar de pantalla) y lo coloca en el mini reproductor o
/// en la pantalla completa.
class PlayerHost extends ConsumerWidget {
  const PlayerHost({super.key, required this.child, required this.hasNavBar});
  final Widget child;
  final bool hasNavBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasTrack = ref.watch(playerProvider.select((s) => s.current != null));
    final expanded = ref.watch(playerProvider.select((s) => s.expanded));
    final engine = ref.watch(playbackEngineProvider);
    final padding = MediaQuery.paddingOf(context);

    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final panelW = min(w, _panelMaxWidth);
        final panelLeft = (w - panelW) / 2;

        final miniBottom =
            max(padding.bottom, 12.0) + (hasNavBar ? _navBarHeight + 8 : 0);
        final miniLeft = 16.0 + (w > 700 ? (w - 700) / 2 : 0);

        // El video se achica si la pantalla es baja (p. ej. horizontal).
        final freeH = box.maxHeight - padding.vertical - _fullPlayerChrome;
        final videoW = max(160.0, min(panelW - 48, freeH * 16 / 9));
        final Rect video = expanded
            ? Rect.fromLTWH(
                panelLeft + (panelW - videoW) / 2,
                padding.top + 72,
                videoW,
                videoW * 9 / 16,
              )
            : Rect.fromLTWH(
                miniLeft + 8,
                box.maxHeight - miniBottom - _miniHeight + 8,
                (_miniHeight - 16) * 16 / 9,
                _miniHeight - 16,
              );

        return Stack(
          children: [
            child,
            if (hasTrack && !expanded)
              Positioned(
                left: miniLeft,
                right: miniLeft,
                bottom: miniBottom,
                height: _miniHeight,
                child: const MiniPlayer(),
              ),
            if (hasTrack)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: !expanded,
                  child: AnimatedOpacity(
                    opacity: expanded ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: FullPlayer(
                      videoHeight: video.height,
                      panelWidth: panelW,
                    ),
                  ),
                ),
              ),
            if (hasTrack)
              AnimatedPositioned.fromRect(
                rect: video,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(expanded ? 16 : 8),
                    child: engine.buildView(context),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(playerProvider);
    final track = s.current!;
    final player = ref.read(playerProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final fav = ref.watch(isFavoriteProvider(track)).value ?? false;
    final progress = s.duration.inMilliseconds == 0
        ? 0.0
        : (s.position.inMilliseconds / s.duration.inMilliseconds).clamp(
            0.0,
            1.0,
          );

    return Material(
      color: scheme.surfaceContainer.withValues(alpha: 0.98),
      elevation: 6,
      shadowColor: Colors.black38,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: player.expand,
        child: Stack(
          children: [
            Row(
              children: [
                // Espacio donde se dibuja el video de YouTube.
                const SizedBox(width: 8 + (_miniHeight - 16) * 16 / 9 + 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: fav ? 'Quitar de Favoritos' : 'Agregar a Favoritos',
                  icon: Icon(
                    fav ? Icons.favorite : Icons.favorite_border,
                    color: fav ? scheme.primary : null,
                  ),
                  onPressed: () =>
                      ref.read(libraryActionsProvider).toggleFavorite(track),
                ),
                IconButton(
                  tooltip: s.isPlaying ? 'Pausar' : 'Reproducir',
                  icon: Icon(
                    s.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 32,
                  ),
                  onPressed: player.togglePlay,
                ),
                IconButton(
                  tooltip: 'Siguiente',
                  icon: const Icon(Icons.skip_next_rounded),
                  onPressed: player.next,
                ),
                const SizedBox(width: 4),
              ],
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 2,
                backgroundColor: Colors.transparent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FullPlayer extends ConsumerWidget {
  const FullPlayer({
    super.key,
    required this.videoHeight,
    required this.panelWidth,
  });
  final double videoHeight;
  final double panelWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(playerProvider);
    final track = s.current;
    if (track == null) return const SizedBox.shrink();
    final player = ref.read(playerProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final fav = ref.watch(isFavoriteProvider(track)).value ?? false;
    final maxMs = max(s.duration.inMilliseconds, 1).toDouble();

    return Material(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [scheme.primary.withValues(alpha: 0.25), scheme.surface],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SizedBox(
              width: panelWidth,
              child: Column(
                children: [
                  SizedBox(
                    height: 56,
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Cerrar',
                          icon: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 32,
                          ),
                          onPressed: player.collapse,
                        ),
                        const Expanded(
                          child: Text(
                            'REPRODUCIENDO',
                            textAlign: TextAlign.center,
                            style: TextStyle(letterSpacing: 2, fontSize: 13),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Opciones',
                          icon: const Icon(Icons.more_vert),
                          onPressed: () => showTrackMenu(context, ref, track),
                        ),
                      ],
                    ),
                  ),
                  // Espacio donde se dibuja el video de YouTube.
                  SizedBox(height: 16 + videoHeight + 24),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              Text(
                                track.artist,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: fav
                              ? 'Quitar de Favoritos'
                              : 'Agregar a Favoritos',
                          iconSize: 30,
                          icon: Icon(
                            fav ? Icons.favorite : Icons.favorite_border,
                            color: fav ? scheme.primary : null,
                          ),
                          onPressed: () => ref
                              .read(libraryActionsProvider)
                              .toggleFavorite(track),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Slider(
                      value: s.position.inMilliseconds
                          .clamp(0, maxMs)
                          .toDouble(),
                      max: maxMs,
                      onChanged: (v) =>
                          player.seek(Duration(milliseconds: v.round())),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(formatDuration(s.position)),
                        Text(formatDuration(s.duration)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        tooltip: 'Aleatorio',
                        icon: Icon(
                          Icons.shuffle_rounded,
                          color: s.shuffle ? scheme.primary : null,
                        ),
                        onPressed: player.toggleShuffle,
                      ),
                      IconButton(
                        tooltip: 'Anterior',
                        iconSize: 36,
                        icon: const Icon(Icons.skip_previous_rounded),
                        onPressed: player.previous,
                      ),
                      IconButton.filled(
                        tooltip: s.isPlaying ? 'Pausar' : 'Reproducir',
                        iconSize: 44,
                        padding: const EdgeInsets.all(14),
                        icon: s.isBuffering
                            ? SizedBox.square(
                                dimension: 44,
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 3,
                                    color: scheme.onPrimary,
                                  ),
                                ),
                              )
                            : Icon(
                                s.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                        onPressed: player.togglePlay,
                      ),
                      IconButton(
                        tooltip: 'Siguiente',
                        iconSize: 36,
                        icon: const Icon(Icons.skip_next_rounded),
                        onPressed: player.next,
                      ),
                      IconButton(
                        tooltip: switch (s.repeat) {
                          LoopMode.off => 'Repetir',
                          LoopMode.all => 'Repetir todo',
                          LoopMode.one => 'Repetir una',
                        },
                        icon: Icon(
                          s.repeat == LoopMode.one
                              ? Icons.repeat_one_rounded
                              : Icons.repeat_rounded,
                          color: s.repeat == LoopMode.off
                              ? null
                              : scheme.primary,
                        ),
                        onPressed: player.cycleRepeat,
                      ),
                    ],
                  ),
                  const Spacer(),
                  if (ref.watch(playbackEngineProvider)
                      case final MediaModeSwitch engine)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: MediaModeToggle(engine: engine),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          tooltip: 'Agregar a una lista',
                          icon: const Icon(Icons.playlist_add),
                          onPressed: () =>
                              showAddToPlaylist(context, ref, track),
                        ),
                        IconButton(
                          tooltip: 'Temporizador de sueño',
                          icon: Icon(
                            s.hasSleepTimer
                                ? Icons.bedtime
                                : Icons.bedtime_outlined,
                            color: s.hasSleepTimer ? scheme.primary : null,
                          ),
                          onPressed: () => showSleepTimer(context),
                        ),
                        IconButton(
                          tooltip: 'A continuación',
                          icon: const Icon(Icons.queue_music),
                          onPressed: () => showQueue(context),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Botón para alternar entre escuchar solo el audio o ver el video.
/// Si la canción solo funciona de una forma, la otra se ve opaca y no hace
/// nada.
class MediaModeToggle extends StatelessWidget {
  const MediaModeToggle({super.key, required this.engine});
  final MediaModeSwitch engine;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([engine.mode, engine.available]),
      builder: (context, _) {
        final mode = engine.mode.value;
        final ok = engine.available.value;
        Widget option(MediaMode m, IconData icon, String label, bool enabled) {
          final selected = mode == m;
          return Opacity(
            opacity: enabled ? 1 : 0.35,
            child: Material(
              color: selected ? scheme.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: enabled && !selected ? () => engine.setMode(m) : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 18,
                        color: selected ? scheme.onPrimary : scheme.onSurface,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: selected ? scheme.onPrimary : scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              option(MediaMode.audio, Icons.headphones, 'Audio', ok.audio),
              option(MediaMode.video, Icons.videocam, 'Video', ok.video),
            ],
          ),
        );
      },
    );
  }
}

Future<void> showQueue(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => Consumer(
      builder: (context, ref, _) {
        final s = ref.watch(playerProvider);
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.75,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'A continuación',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text('${s.queue.length} canciones'),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: s.queue.length,
                    itemBuilder: (context, i) {
                      final t = s.queue[i];
                      final isCurrent = i == s.index;
                      return ListTile(
                        selected: isCurrent,
                        selectedTileColor: Theme.of(context).colorScheme.primary
                            .withValues(alpha: 0.12),
                        leading: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 28,
                              child: isCurrent
                                  ? const Icon(Icons.graphic_eq)
                                  : Text(
                                      '${i + 1}',
                                      textAlign: TextAlign.center,
                                    ),
                            ),
                            const SizedBox(width: 8),
                            Artwork(t.artworkUrl, size: 48),
                          ],
                        ),
                        title: Text(
                          t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(t.artist, maxLines: 1),
                        onTap: () =>
                            ref.read(playerProvider.notifier).jumpTo(i),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<void> showSleepTimer(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => Consumer(
      builder: (context, ref, _) {
        final s = ref.watch(playerProvider);
        final player = ref.read(playerProvider.notifier);
        void close() => Navigator.of(sheet).pop();
        void set(Duration d) {
          player.setSleepTimer(d);
          close();
        }

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.bedtime_outlined),
                title: const Text(
                  'Temporizador de sueño',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: s.sleepAt != null
                    ? Text(
                        'Se detiene a las '
                        '${TimeOfDay.fromDateTime(s.sleepAt!).format(context)}',
                      )
                    : s.sleepAtEndOfTrack
                    ? const Text('Se detiene al terminar la canción')
                    : null,
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.music_note),
                title: const Text('Fin de la canción'),
                onTap: () {
                  player.sleepAtEndOfTrack();
                  close();
                },
              ),
              for (final m in [15, 30, 45, 60, 90])
                ListTile(
                  leading: const Icon(Icons.timer_outlined),
                  title: Text('$m min'),
                  onTap: () => set(Duration(minutes: m)),
                ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Personalizado'),
                onTap: () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay.fromDateTime(
                      DateTime.now().add(const Duration(hours: 1)),
                    ),
                    helpText: 'Detener a las',
                  );
                  if (t == null) return;
                  final now = DateTime.now();
                  var at = DateTime(
                    now.year,
                    now.month,
                    now.day,
                    t.hour,
                    t.minute,
                  );
                  if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
                  set(at.difference(now));
                },
              ),
              if (s.hasSleepTimer)
                ListTile(
                  leading: const Icon(Icons.close),
                  title: const Text('Desactivar temporizador'),
                  onTap: () {
                    player.cancelSleepTimer();
                    close();
                  },
                ),
            ],
          ),
        );
      },
    ),
  );
}
