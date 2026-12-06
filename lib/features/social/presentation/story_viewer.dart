import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/social_models.dart';
import '../data/social_providers.dart';
import 'social_widgets.dart';

const storyDuration = Duration(seconds: 6);

Color parseHexColor(String? hex, Color fallback) {
  if (hex == null || hex.length != 7) return fallback;
  final v = int.tryParse(hex.substring(1), radix: 16);
  return v == null ? fallback : Color(0xFF000000 | v);
}

/// Visor de historias a pantalla completa. Avanza solo cada 6 segundos;
/// tocar a la derecha/izquierda pasa a la siguiente/anterior.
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
  late final AnimationController _progress =
      AnimationController(vsync: this, duration: storyDuration)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _next();
        });

  @override
  void initState() {
    super.initState();
    _progress.forward();
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  List<List<Story>> get _groups =>
      ref.read(storyFeedProvider).value ?? const <List<Story>>[];

  void _restart() => _progress
    ..reset()
    ..forward();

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
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/social');
    }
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

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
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
                    Image.network(story.mediaUrl!, fit: BoxFit.cover),
                  // Zonas para pasar de historia (debajo del contenido tocable).
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _previous,
                          onLongPressStart: (_) => _progress.stop(),
                          onLongPressEnd: (_) => _progress.forward(),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _next,
                          onLongPressStart: (_) => _progress.stop(),
                          onLongPressEnd: (_) => _progress.forward(),
                        ),
                      ),
                    ],
                  ),
                  if (story.text != null && story.text!.isNotEmpty)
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
                                Shadow(blurRadius: 8, color: Colors.black54),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (story.track != null)
                    Positioned(
                      left: 24,
                      right: 24,
                      bottom: 48,
                      child: Center(
                        child: SongChip(
                          story.track!,
                          onDark: true,
                          onOpen: _progress.stop,
                          onClose: _progress.forward,
                        ),
                      ),
                    ),
                  Positioned(
                    top: 8,
                    left: 8,
                    right: 8,
                    child: Column(
                      children: [
                        Row(
                          children: [
                            for (var i = 0; i < stories.length; i++)
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                  ),
                                  child: AnimatedBuilder(
                                    animation: _progress,
                                    builder: (_, _) => LinearProgressIndicator(
                                      minHeight: 3,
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
                            Text(
                              story.author.username,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              timeAgo(story.createdAt),
                              style: const TextStyle(color: Colors.white70),
                            ),
                            const Spacer(),
                            IconButton(
                              tooltip: 'Cerrar',
                              color: Colors.white,
                              icon: const Icon(Icons.close),
                              onPressed: _close,
                            ),
                          ],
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
