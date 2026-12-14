import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/messenger.dart';
import '../../music/data/music_providers.dart';
import '../../music/data/music_source.dart';
import '../../music/data/youtube_direct_source.dart';
import '../../music/player/player_controller.dart';

import '../data/social_models.dart';
import '../data/social_providers.dart';
import 'social_widgets.dart';
import 'story_layers.dart';

const storyDuration = Duration(seconds: 6);

Color parseHexColor(String? hex, Color fallback) {
  if (hex == null || hex.length != 7) return fallback;
  final v = int.tryParse(hex.substring(1), radix: 16);
  return v == null ? fallback : Color(0xFF000000 | v);
}

/// Visor de historias a pantalla completa. Avanza solo cada 6 segundos;
/// tocar a la derecha/izquierda pasa a la siguiente/anterior, mantener
/// presionado pausa y deslizar hacia abajo cierra. Si la historia tiene
/// canción, suena de fondo.
class StoryViewerScreen extends ConsumerStatefulWidget {
  const StoryViewerScreen({super.key, required this.groupIndex});
  final int groupIndex;

  @override
  ConsumerState<StoryViewerScreen> createState() => _StoryViewerScreenState();
}

class _StoryViewerScreenState extends ConsumerState<StoryViewerScreen>
    with SingleTickerProviderStateMixin {
  late int _group = widget.groupIndex;
  int _item = 0;
  double _drag = 0;
  late final AnimationController _progress =
      AnimationController(vsync: this, duration: storyDuration)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _next();
        });

  /// Música de la historia (aparte del reproductor principal).
  final _music = AudioPlayer(useProxyForRequestHeaders: false);
  String? _musicFor;
  bool _resumeMain = false;

  @override
  void initState() {
    super.initState();
    _progress.forward();
    // Pausa la música principal mientras se ven historias.
    final player = ref.read(playerProvider);
    if (player.isPlaying) {
      _resumeMain = true;
      ref.read(playerProvider.notifier).togglePlay();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _onShown());
  }

  @override
  void dispose() {
    _progress.dispose();
    _music.dispose();
    super.dispose();
  }

  bool _left = false;

  /// Al salir: vuelve la música principal y se refrescan los anillos (los
  /// de quienes viste quedan grises).
  void _onLeave() {
    if (_left) return;
    _left = true;
    _music.stop();
    if (_resumeMain) ref.read(playerProvider.notifier).togglePlay();
    ref.invalidate(storyFeedProvider);
  }

  List<List<Story>> get _groups =>
      ref.read(storyFeedProvider).value ?? const <List<Story>>[];

  Story? get _current {
    final g = _groups;
    if (_group >= g.length) return null;
    return g[_group][_item.clamp(0, g[_group].length - 1)];
  }

  /// Marca la historia como vista y pone su canción.
  void _onShown() {
    final story = _current;
    if (story == null) return;
    ref.read(socialActionsProvider).markStorySeen(story);
    _playMusic(story.track);
  }

  Future<void> _playMusic(Track? track) async {
    if (track?.key == _musicFor) return;
    _musicFor = track?.key;
    await _music.stop();
    if (track == null) return;
    final source = ref.read(musicSourceProvider);
    if (source is! YoutubeDirectSource) return;
    try {
      await for (final link in source.audioLinks(track.sourceId)) {
        if (_musicFor != track.key || !mounted) return;
        try {
          await _music.setAudioSource(
            AudioSource.uri(link.url, headers: link.headers),
          );
          final d = _music.duration;
          // Empieza en el coro aproximado, como Instagram.
          if (d != null && d > const Duration(seconds: 70)) {
            await _music.seek(const Duration(seconds: 45));
          }
          if (_musicFor == track.key && mounted) {
            await _music.play();
          }
          return;
        } catch (_) {
          continue; // Prueba el siguiente enlace.
        }
      }
    } catch (_) {
      // Sin música: la historia se ve igual.
    }
  }

  void _restart() {
    _progress
      ..reset()
      ..forward();
    _onShown();
  }

  void _pause() {
    _progress.stop();
    _music.pause();
  }

  void _resume() {
    _progress.forward();
    if (_music.audioSource != null) _music.play();
  }

  void _next() {
    final groups = _groups;
    if (_group >= groups.length) return _close();
    if (_item < groups[_group].length - 1) {
      setState(() => _item++);
    } else if (_group < groups.length - 1) {
      setState(() {
        _group++;
        _item = 0;
      });
    } else {
      return _close();
    }
    _restart();
  }

  void _previous() {
    if (_item > 0) {
      setState(() => _item--);
    } else if (_group > 0) {
      setState(() {
        _group--;
        _item = _groups[_group].length - 1;
      });
    }
    _restart();
  }

  void _close() {
    _onLeave();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/social');
    }
  }

  Future<void> _showViewers(Story story) async {
    _pause();
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.5,
          child: Consumer(
            builder: (context, ref, _) {
              final viewers = ref.watch(storyViewersProvider(story.id));
              return Column(
                children: [
                  Text(
                    switch (viewers) {
                      AsyncData(:final value) => 'Vista por ${value.length}',
                      _ => 'Quién la vio',
                    },
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Expanded(
                    child: switch (viewers) {
                      AsyncData(:final value) when value.isEmpty =>
                        const EmptyState(
                          icon: Icons.visibility_outlined,
                          text: 'Nadie la vio todavía.',
                        ),
                      AsyncData(:final value) => ListView(
                        children: [
                          for (final v in value)
                            ListTile(
                              leading: UserAvatar(v.profile),
                              title: Text(v.profile.name),
                              subtitle: Text(timeAgo(v.at)),
                            ),
                        ],
                      ),
                      AsyncError(:final error) => ErrorView(error: error),
                      _ => const SkeletonList(count: 3),
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (mounted) _resume();
  }

  Future<void> _delete(Story story) async {
    _pause();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Eliminar esta historia?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(d).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(d).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true) {
      _resume();
      return;
    }
    try {
      await ref.read(socialActionsProvider).deleteStory(story.id);
    } catch (e) {
      showAppMessage('No se pudo eliminar: ${friendlyError(e)}');
    }
    if (mounted) _close();
  }

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(storyFeedProvider).value ?? const <List<Story>>[];
    if (_group >= groups.length) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final stories = groups[_group];
    final story = stories[_item.clamp(0, stories.length - 1)];
    final bg = parseHexColor(story.backgroundColor, const Color(0xFF242820));
    final myId = ref.watch(socialRepositoryProvider)?.myId;
    final mine = story.author.id == myId;
    final legacyText =
        story.overlays.isEmpty && story.text != null && story.text!.isNotEmpty;

    return PopScope(
      onPopInvokedWithResult: (_, _) => _onLeave(),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          // Deslizar hacia abajo cierra; hacia arriba (tuya) muestra quién la vio.
          onVerticalDragUpdate: (d) {
            setState(() => _drag = (_drag + d.primaryDelta!).clamp(-80, 600));
            if (_drag > 10) _pause();
          },
          onVerticalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (_drag > 140 || v > 900) {
              _close();
              return;
            }
            if (mine && (_drag < -50 || v < -900)) {
              setState(() => _drag = 0);
              _showViewers(story);
              return;
            }
            setState(() => _drag = 0);
            _resume();
          },
          child: Transform.translate(
            offset: Offset(0, _drag > 0 ? _drag : 0),
            child: Opacity(
              opacity: (1 - (_drag > 0 ? _drag : 0) / 700).clamp(0.3, 1.0),
              child: SafeArea(
                child: Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 9 / 16,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ColoredBox(color: bg),
                                if (story.mediaUrl != null)
                                  CachedNetworkImage(
                                    imageUrl: story.mediaUrl!,
                                    fit: BoxFit.cover,
                                  ),
                                // Zonas para pasar de historia.
                                Row(
                                  children: [
                                    Expanded(
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: _previous,
                                        onLongPressStart: (_) => _pause(),
                                        onLongPressEnd: (_) => _resume(),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 2,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: _next,
                                        onLongPressStart: (_) => _pause(),
                                        onLongPressEnd: (_) => _resume(),
                                      ),
                                    ),
                                  ],
                                ),
                                if (story.overlays.isNotEmpty)
                                  LayersView(
                                    layers: story.overlays,
                                    track: story.track,
                                    onSongTap: () async {
                                      _pause();
                                      await showSongSheet(
                                        context,
                                        ref,
                                        story.track!,
                                      );
                                      if (mounted) _resume();
                                    },
                                  ),
                                if (legacyText)
                                  Center(
                                    child: IgnorePointer(
                                      child: Padding(
                                        padding: const EdgeInsets.all(24),
                                        child: Text(
                                          story.text!,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 26,
                                            fontWeight: FontWeight.w800,
                                            shadows: [
                                              Shadow(
                                                blurRadius: 8,
                                                color: Colors.black54,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (story.track != null &&
                                    !story.overlays.any((o) => o.isSong))
                                  Positioned(
                                    left: 24,
                                    right: 24,
                                    bottom: 48,
                                    child: Center(
                                      child: SongChip(
                                        story.track!,
                                        onDark: true,
                                        onOpen: _pause,
                                        onClose: _resume,
                                      ),
                                    ),
                                  ),
                                Positioned(
                                  top: 8,
                                  left: 8,
                                  right: 8,
                                  child: _header(stories, story, mine),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (mine)
                      TextButton.icon(
                        onPressed: () => _showViewers(story),
                        icon: const Icon(
                          Icons.visibility_outlined,
                          color: Colors.white,
                        ),
                        label: const Text(
                          'Quién la vio',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(List<Story> stories, Story story, bool mine) => Column(
    children: [
      Row(
        children: [
          for (var i = 0; i < stories.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: AnimatedBuilder(
                  animation: _progress,
                  builder: (_, _) => LinearProgressIndicator(
                    minHeight: 3,
                    borderRadius: BorderRadius.circular(2),
                    color: Colors.white,
                    backgroundColor: Colors.white30,
                    value: i < _item
                        ? 1
                        : i == _item
                        ? _progress.value
                        : 0,
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          UserAvatar(story.author, radius: 16),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              story.author.username,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            timeAgo(story.createdAt),
            style: const TextStyle(color: Colors.white70),
          ),
          const Spacer(),
          if (mine)
            IconButton(
              tooltip: 'Eliminar historia',
              color: Colors.white,
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(story),
            ),
          IconButton(
            tooltip: 'Cerrar',
            color: Colors.white,
            icon: const Icon(Icons.close),
            onPressed: _close,
          ),
        ],
      ),
    ],
  );
}
