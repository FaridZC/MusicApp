import 'dart:async';
import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/tv.dart';
import '../../../core/messenger.dart';
import '../../../shared/glass.dart';
import '../data/artwork.dart';
import '../data/lyrics.dart';
import '../data/music_source.dart';
import '../presentation/music_widgets.dart';
import '../karaoke/karaoke_controller.dart';
import '../karaoke/karaoke_ui.dart';
import 'lyrics_share.dart';
import 'player_controller.dart';
import 'player_ui.dart';

/// Abre la letra de la canción que suena, a pantalla completa y encima del
/// reproductor.
Future<void> showLyrics(BuildContext context) {
  HapticFeedback.selectionClick();
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, _, _) => const LyricsScreen(),
      transitionsBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.06),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

/// Letra a pantalla completa, con la portada difuminada de fondo. Si la
/// letra trae tiempos, la línea que suena se ilumina y la lista se mueve
/// sola, como en Apple Music. Tocar una línea salta a esa parte.
class LyricsScreen extends ConsumerStatefulWidget {
  const LyricsScreen({super.key});

  @override
  ConsumerState<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends ConsumerState<LyricsScreen> {
  /// Líneas elegidas para compartir (null = no se está eligiendo).
  Set<int>? _selected;

  void _toggle(int i) {
    final selected = _selected!;
    setState(() {
      if (selected.contains(i)) {
        selected.remove(i);
      } else if (selected.length < maxShareLines) {
        selected.add(i);
      } else {
        showAppMessage('Puedes elegir hasta $maxShareLines líneas');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final track = ref.watch(playerProvider.select((s) => s.current));
    if (track == null) {
      // Se cerró el reproductor: no hay nada que mostrar.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.of(context).maybePop();
      });
      return const Scaffold();
    }
    final scheme = Theme.of(context).colorScheme;
    final glass = GlassTheme.of(context);
    final art = ref.watch(trackArtworkProvider(track));
    final tint = art == null ? null : ref.watch(artColorProvider(art)).value;
    final lyrics = ref.watch(lyricsProvider(track));
    final found = lyrics.value;
    final selected = _selected;

    final Widget body = switch (lyrics) {
      AsyncData(value: final l?) when selected != null => _SelectLines(
        lyrics: l,
        selected: selected,
        onToggle: _toggle,
      ),
      AsyncData(value: final l?) when l.synced => _SyncedLyrics(
        key: ValueKey(track.key),
        lyrics: l,
      ),
      AsyncData(value: final l?) => _PlainLyrics(lyrics: l),
      AsyncData() || AsyncError() => const _NoLyrics(),
      _ => const Center(child: CircularProgressIndicator()),
    };

    final content = SafeArea(
      child: Column(
        children: [
          _Header(
            track: track,
            artUrl: art,
            sharing: selected != null,
            // En la TV no hay con quién compartir.
            onShare: found == null || isTv
                ? null
                : () => setState(
                    () => _selected = selected == null ? <int>{} : null,
                  ),
          ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(child: body),
                // Micrófono del karaoke, flotando abajo a la derecha.
                if (selected == null && KaraokeController.supported)
                  Positioned(
                    right: 20,
                    bottom: 12,
                    child: KaraokeButton(track: track),
                  ),
              ],
            ),
          ),
          if (selected == null) KaraokeBar(track: track),
          if (selected != null && found != null)
            _ShareBar(
              count: selected.length,
              onShare: selected.isEmpty
                  ? null
                  : () {
                      final lines = [
                        for (final i in selected.toList()..sort())
                          found.lines[i].text,
                      ];
                      showShareLyrics(context, track: track, lines: lines);
                    },
            )
          else
            const _Controls(),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: scheme.surface,
      body: art == null
          ? content
          : BlurredArtBackground(
              url: art,
              tint: tint ?? scheme.primary,
              cheap: !glass.blur,
              child: content,
            ),
    );
  }
}

/// Elegir líneas para la tarjeta: toca para marcar (hasta 5).
class _SelectLines extends StatelessWidget {
  const _SelectLines({
    required this.lyrics,
    required this.selected,
    required this.onToggle,
  });
  final Lyrics lyrics;
  final Set<int> selected;
  final ValueChanged<int> onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final lines = lyrics.lines;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          child: Text(
            'Toca las líneas que quieres compartir (hasta $maxShareLines).',
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        for (var i = 0; i < lines.length; i++)
          if (lines[i].text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Material(
                color: selected.contains(i)
                    ? scheme.primary.withValues(alpha: 0.28)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => onToggle(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: selected.contains(i) ? 1 : 0.6,
                      child: Text(
                        lines[i].text,
                        style: text.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _ShareBar extends StatelessWidget {
  const _ShareBar({required this.count, required this.onShare});
  final int count;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          icon: const Icon(Icons.ios_share),
          label: Text(
            count == 0 ? 'Elige líneas' : 'Compartir ($count/$maxShareLines)',
          ),
          onPressed: onShare,
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.track,
    required this.artUrl,
    required this.sharing,
    required this.onShare,
  });
  final Track track;
  final String? artUrl;

  /// Eligiendo líneas para compartir.
  final bool sharing;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
      child: Row(
        children: [
          Artwork(artUrl, size: 48, radius: 8),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (onShare != null)
            GlassIconButton(
              tooltip: sharing ? 'Cancelar' : 'Compartir letra',
              icon: Icon(sharing ? Icons.close_rounded : Icons.ios_share),
              onPressed: onShare,
            ),
          const SizedBox(width: 4),
          GlassIconButton(
            tooltip: 'Cerrar letra',
            iconSize: 30,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }
}

/// Letra con tiempos: la línea actual grande y brillante, las demás
/// atenuadas (y un poco borrosas en Cristal), con desplazamiento suave.
class _SyncedLyrics extends ConsumerStatefulWidget {
  const _SyncedLyrics({super.key, required this.lyrics});
  final Lyrics lyrics;

  @override
  ConsumerState<_SyncedLyrics> createState() => _SyncedLyricsState();
}

class _SyncedLyricsState extends ConsumerState<_SyncedLyrics> {
  final _scroll = ScrollController();
  late final _keys = List.generate(
    widget.lyrics.lines.length,
    (_) => GlobalKey(),
  );
  int _current = -1;

  /// Mientras la persona desplaza a mano, la letra no se mueve sola.
  DateTime? _userScrolledAt;

  /// La línea se ilumina un poquito antes, como en Apple Music.
  static const _lead = Duration(milliseconds: 250);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(jump: true));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool get _userScrolling =>
      _userScrolledAt != null &&
      DateTime.now().difference(_userScrolledAt!) < const Duration(seconds: 4);

  void _follow({bool jump = false}) {
    if (!mounted || _userScrolling) return;
    final i = max(_current, 0);
    final ctx = _keys[i].currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.3,
      duration: jump ? Duration.zero : const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
    );
  }

  void _seek(LyricLine line) {
    HapticFeedback.selectionClick();
    _userScrolledAt = null;
    ref.read(playerProvider.notifier).seek(line.time);
  }

  @override
  Widget build(BuildContext context) {
    final position = ref.watch(playerProvider.select((s) => s.position));
    final current = widget.lyrics.lineAt(position + _lead);
    if (current != _current) {
      _current = current;
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
    }
    final blur = GlassTheme.of(context).blur;
    final height = MediaQuery.sizeOf(context).height;
    final lines = widget.lyrics.lines;

    return NotificationListener<UserScrollNotification>(
      onNotification: (n) {
        _userScrolledAt = DateTime.now();
        return false;
      },
      child: ShaderMask(
        // Las líneas se desvanecen arriba y abajo.
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.black,
            Colors.black,
            Colors.transparent,
          ],
          stops: [0, 0.08, 0.85, 1],
        ).createShader(rect),
        blendMode: BlendMode.dstIn,
        child: SingleChildScrollView(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(24, height * 0.12, 24, height * 0.5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < lines.length; i++)
                KeyedSubtree(
                  key: _keys[i],
                  child: _LyricLineView(
                    line: lines[i],
                    active: i == current,
                    distance: current < 0 ? i + 1 : (i - current).abs(),
                    blur: blur,
                    onTap: () => _seek(lines[i]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LyricLineView extends StatelessWidget {
  const _LyricLineView({
    required this.line,
    required this.active,
    required this.distance,
    required this.blur,
    required this.onTap,
  });
  final LyricLine line;
  final bool active;
  final int distance;
  final bool blur;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    final style = Theme.of(context).textTheme.headlineSmall!.copyWith(
      fontSize: 28,
      height: 1.25,
      fontWeight: FontWeight.w800,
      color: color,
    );
    final Widget content = line.text.isEmpty
        ? _Interlude(active: active, color: color)
        : Text(line.text, style: style);

    Widget child = AnimatedOpacity(
      opacity: active ? 1 : (distance <= 2 ? 0.42 : 0.3),
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOut,
      child: AnimatedScale(
        scale: active ? 1 : 0.94,
        alignment: Alignment.centerLeft,
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeOutBack,
        child: content,
      ),
    );
    // Desenfoque suave en las líneas que no suenan (solo con Cristal y sin
    // Reducir transparencia, para no cargar los celulares más lentos).
    if (blur && !active) {
      final sigma = min(distance, 4) * 0.6;
      child = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: child,
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}

/// Pausa instrumental: tres puntitos que laten mientras suena.
class _Interlude extends StatefulWidget {
  const _Interlude({required this.active, required this.color});
  final bool active;
  final Color color;

  @override
  State<_Interlude> createState() => _InterludeState();
}

class _InterludeState extends State<_Interlude>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _pulse.repeat();
  }

  @override
  void didUpdateWidget(_Interlude old) {
    super.didUpdateWidget(old);
    if (widget.active && !_pulse.isAnimating) _pulse.repeat();
    if (!widget.active && _pulse.isAnimating) _pulse.stop();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) => Row(
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Transform.scale(
                scale: widget.active
                    ? 0.75 + 0.35 * sin((_pulse.value - i / 6) * 2 * pi).abs()
                    : 0.8,
                child: CircleAvatar(radius: 7, backgroundColor: widget.color),
              ),
            ),
        ],
      ),
    );
  }
}

/// Letra sin tiempos: se muestra entera y se desplaza a mano.
class _PlainLyrics extends StatelessWidget {
  const _PlainLyrics({required this.lyrics});
  final Lyrics lyrics;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 48),
      children: [
        Text(
          'Esta letra no trae tiempos: no se mueve sola.',
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        for (final line in lyrics.lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              line.text,
              style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }
}

class _NoLyrics extends StatelessWidget {
  const _NoLyrics();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lyrics_outlined, size: 48, color: scheme.primary),
            const SizedBox(height: 12),
            Text(
              'Letra no disponible',
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'No encontramos la letra de esta canción.',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// Barra de progreso fina y botones anterior / reproducir / siguiente.
class _Controls extends ConsumerWidget {
  const _Controls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(playerProvider);
    final player = ref.read(playerProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final total = max(s.duration.inMilliseconds, 1);
    final value = (s.position.inMilliseconds / total).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 3,
              backgroundColor: scheme.onSurface.withValues(alpha: 0.15),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Anterior',
                iconSize: 34,
                icon: const Icon(Icons.skip_previous_rounded),
                onPressed: () => unawaited(player.previous()),
              ),
              const SizedBox(width: 12),
              GlassIconButton(
                tooltip: s.isPlaying ? 'Pausar' : 'Reproducir',
                iconSize: 40,
                icon: Icon(
                  s.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
                onPressed: () => unawaited(player.togglePlay()),
              ),
              const SizedBox(width: 12),
              IconButton(
                tooltip: 'Siguiente',
                iconSize: 34,
                icon: const Icon(Icons.skip_next_rounded),
                onPressed: () => unawaited(player.next()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
