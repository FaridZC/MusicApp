import 'dart:math';
import 'dart:async';
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/tv.dart';
import '../../../shared/app_sheet.dart';
import '../../../shared/glass.dart';
import '../../../shared/layout.dart';
import '../data/lyrics.dart';
import '../data/artwork.dart';
import '../data/download_repository.dart';
import '../data/music_providers.dart';
import '../data/music_source.dart';
import '../presentation/music_widgets.dart';
import 'lyrics_screen.dart';
import 'player_controller.dart';

const _panelMaxWidth = 480.0;
const _miniHeight = 64.0;
const _miniArt = 48.0;
const _navBarHeight = 68.0;

/// Alto mínimo de todo lo que no es portada en el reproductor completo
/// (encabezado, título, barra, botones y fila inferior). Si la pantalla es
/// baja, se achica la portada antes que apretar los botones.
const _fullPlayerChrome = 56.0 + 16 + 360;

/// Margen a cada lado de la portada en el reproductor completo, y espacio
/// entre portadas del carrusel: lo que sobra deja asomar la siguiente.
const _artMargin = 56.0;
const _artGap = 12.0;

/// Resorte de abrir y cerrar el reproductor.
const _spring = SpringDescription(mass: 1, stiffness: 240, damping: 25);

/// Envuelve toda la app: mantiene vivo un único reproductor (para que la
/// música siga al cambiar de pantalla) y lo pasa del minirreproductor a la
/// pantalla completa con una animación: la portada viaja a su lugar, el
/// reproductor sube con efecto resorte y se puede bajar arrastrando.
class PlayerHost extends ConsumerStatefulWidget {
  const PlayerHost({
    super.key,
    required this.child,
    required this.hasNavBar,
    this.hideMini = false,
  });
  final Widget child;
  final bool hasNavBar;

  /// Esconde el minirreproductor (p. ej. dentro de un chat, para no tapar
  /// la caja de escribir). La música sigue y se puede abrir desde otra
  /// pantalla.
  final bool hideMini;

  @override
  ConsumerState<PlayerHost> createState() => _PlayerHostState();
}

class _PlayerHostState extends ConsumerState<PlayerHost>
    with TickerProviderStateMixin {
  /// 0 = minirreproductor, 1 = pantalla completa.
  late final AnimationController _open = AnimationController(vsync: this);
  double _dragSpace = 600;

  /// Cuánto se bajó el minirreproductor al deslizarlo para cerrarlo
  /// (0 = en su lugar, 1 = fuera de la pantalla).
  late final AnimationController _drop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  static const _dropDistance = 110.0;

  @override
  void initState() {
    super.initState();
    _open.value = ref.read(playerProvider).expanded ? 1 : 0;
    _open.addListener(_syncFrosted);
    _syncFrosted();
  }

  /// Las ventanas que se abren con el reproductor completo son de vidrio.
  void _syncFrosted() => frostedSheets.value = _open.value > 0.5;

  @override
  void dispose() {
    _open.removeListener(_syncFrosted);
    frostedSheets.value = false;
    _playFocus.dispose();
    _open.dispose();
    _drop.dispose();
    super.dispose();
  }

  // Deslizar el minirreproductor: hacia arriba lo abre, hacia abajo lo cierra.
  void _miniDragUpdate(DragUpdateDetails d) {
    final dy = d.primaryDelta!;
    if (_drop.value > 0 || (_closed && dy > 0)) {
      _drop.value = (_drop.value + dy / _dropDistance).clamp(0.0, 1.0);
      return;
    }
    _dragUpdate(d);
  }

  Future<void> _miniDragEnd(DragEndDetails d) async {
    if (_drop.value == 0) return _dragEnd(d);
    final v = d.primaryVelocity ?? 0;
    if (_drop.value > 0.45 || v > 600) {
      await _drop.animateTo(1, curve: Curves.easeIn);
      await closePlayer(ref);
      _drop.value = 0;
    } else {
      await _drop.animateBack(0, curve: Curves.easeOutBack);
    }
  }

  void _settle(bool expanded, {double velocity = 0}) {
    final target = expanded ? 1.0 : 0.0;
    // El resorte termina "casi" en el destino (p. ej. 0,0003): al acabar se
    // deja exacto, si no el reproductor parece un poquito abierto y la
    // portada del mini no se esconde en el chat.
    _open
        .animateWith(SpringSimulation(_spring, _open.value, target, velocity))
        .then((_) {
          if (mounted) _open.value = target;
        });
  }

  /// TV: al abrir el reproductor la selección va a Play; al cerrarlo vuelve
  /// a donde estaba.
  final _playFocus = FocusNode();
  FocusNode? _before;

  void _moveFocus(bool expanded) {
    if (expanded) _before = FocusManager.instance.primaryFocus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (expanded) {
        _playFocus.requestFocus();
      } else if (_before?.context?.mounted ?? false) {
        _before!.requestFocus();
      }
    });
  }

  /// Cerrado (o casi): ahí el mini y su portada se ven o se esconden juntos.
  bool get _closed => _open.value < 0.01;

  void _dragUpdate(DragUpdateDetails d) {
    _open.stop();
    _open.value = (_open.value - d.primaryDelta! / _dragSpace).clamp(0.0, 1.0);
  }

  void _dragEnd(DragEndDetails d) {
    final v = -d.primaryVelocity! / _dragSpace;
    final expand = v.abs() > 1.2 ? v > 0 : _open.value > 0.6;
    final player = ref.read(playerProvider.notifier);
    final was = ref.read(playerProvider).expanded;
    expand ? player.expand() : player.collapse();
    // Si el estado no cambió, el aviso de abajo no llega: volvemos aquí.
    if (was == expand) _settle(expand, velocity: v);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playerProvider.select((s) => s.expanded), (_, expanded) {
      if (expanded) HapticFeedback.selectionClick();
      _settle(expanded);
      if (isTv) _moveFocus(expanded);
    });
    final track = ref.watch(playerProvider.select((s) => s.current));
    final expanded = ref.watch(playerProvider.select((s) => s.expanded));
    final engine = ref.watch(playbackEngineProvider);
    final padding = MediaQuery.paddingOf(context);
    final video = engine.showsVideo;

    return PopScope(
      canPop: !expanded,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ref.read(playerProvider.notifier).collapse();
      },
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          final h = box.maxHeight;
          _dragSpace = max(h * 0.8, 300);
          // iPad o tablet: barra lateral en vez de la de abajo, y el
          // reproductor completo se reparte distinto.
          final tablet = isTablet(context);
          final landscape = tablet && w > h;
          final panelW = tablet
              ? (landscape ? w - padding.horizontal : min(w - 120, 640.0))
              : min(w, _panelMaxWidth);
          final panelLeft = (w - panelW) / 2;

          final double miniBottom;
          final double miniLeft;
          final double miniRight;
          if (tablet) {
            // Cápsula centrada en el contenido (a la derecha de la barra
            // lateral), no de lado a lado.
            final sidebar = widget.hasNavBar ? tabletSidebarWidth(w) : 0.0;
            final room = w - sidebar;
            final miniW = min(tabletMiniWidth, room - 32);
            miniBottom = max(padding.bottom, 16.0);
            miniLeft = sidebar + (room - miniW) / 2;
            miniRight = w - miniLeft - miniW;
          } else {
            miniBottom =
                max(padding.bottom, 12.0) +
                (widget.hasNavBar ? _navBarHeight + 8 : 0);
            miniLeft = 16.0 + (w > 700 ? (w - 700) / 2 : 0);
            miniRight = miniLeft;
          }

          // Portada (o video) en la pantalla completa: se achica si la
          // pantalla es baja.
          final freeH = h - padding.vertical - _fullPlayerChrome;
          final Rect full;
          double? sideArtWidth;
          if (landscape) {
            // Tablet acostada: portada grande a la izquierda.
            final side = min(
              // En la TV (540 puntos de alto) queda menos espacio.
              h - padding.vertical - 56 - 16 - (isTv ? 126 : 110),
              (w - padding.horizontal) * 0.46,
            ).clamp(200.0, 640.0);
            final vh = video ? side * 9 / 16 : side;
            full = Rect.fromLTWH(
              padding.left + 48,
              padding.top + 56 + 16 + (side - vh) / 2,
              side,
              vh,
            );
            sideArtWidth = side + 48 + 24;
          } else if (video) {
            final vw = max(160.0, min(panelW - 48, freeH * 16 / 9));
            full = Rect.fromLTWH(
              panelLeft + (panelW - vw) / 2,
              padding.top + 56 + 16,
              vw,
              vw * 9 / 16,
            );
          } else {
            final side = min(
              tablet ? panelW : panelW - _artMargin * 2,
              freeH,
            ).clamp(140.0, tablet ? 640.0 : 560.0);
            full = Rect.fromLTWH(
              panelLeft + (panelW - side) / 2,
              padding.top + 56 + 16,
              side,
              side,
            );
          }
          final mini = Rect.fromLTWH(
            miniLeft + 8,
            h - miniBottom - _miniHeight + 8,
            video ? _miniArt * 16 / 9 : _miniArt,
            _miniArt,
          );

          return Stack(
            children: [
              // La app de fondo se aleja y oscurece un poco al abrir.
              AnimatedBuilder(
                animation: _open,
                // TV: con el reproductor abierto, las flechas no salen de él.
                child: ExcludeFocus(
                  excluding: isTv && expanded,
                  child: widget.child,
                ),
                builder: (context, child) {
                  final t = _open.value;
                  if (t == 0) return child!;
                  return Transform.scale(
                    scale: 1 - 0.06 * t,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24 * t),
                      child: ColorFiltered(
                        colorFilter: ColorFilter.mode(
                          Colors.black.withValues(alpha: 0.35 * t),
                          BlendMode.srcATop,
                        ),
                        child: child,
                      ),
                    ),
                  );
                },
              ),
              if (track != null)
                AnimatedBuilder(
                  animation: Listenable.merge([_open, _drop]),
                  builder: (context, child) {
                    final t = _open.value;
                    final drop = _drop.value;
                    return Positioned(
                      left: miniLeft,
                      right: miniRight,
                      bottom: miniBottom - drop * _dropDistance,
                      height: _miniHeight,
                      child: IgnorePointer(
                        ignoring: t > 0.05,
                        child: Opacity(
                          opacity: ((1 - t * 2.5) * (1 - drop)).clamp(0.0, 1.0),
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: IgnorePointer(
                    ignoring: widget.hideMini,
                    child: AnimatedSlide(
                      offset: Offset(0, widget.hideMini ? 1.6 : 0),
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      child: AnimatedOpacity(
                        opacity: widget.hideMini ? 0 : 1,
                        duration: const Duration(milliseconds: 180),
                        child: GestureDetector(
                          onVerticalDragUpdate: _miniDragUpdate,
                          onVerticalDragEnd: _miniDragEnd,
                          child: ExcludeFocus(
                            excluding: isTv,
                            child: MiniPlayer(artSpace: mini.width),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (track != null)
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _open,
                    builder: (context, child) {
                      final t = _open.value;
                      return IgnorePointer(
                        ignoring: !expanded,
                        child: Opacity(
                          opacity: Curves.easeOut.transform(
                            (t * 1.6).clamp(0.0, 1.0),
                          ),
                          child: Transform.translate(
                            offset: Offset(0, (1 - t) * h * 0.35),
                            child: child,
                          ),
                        ),
                      );
                    },
                    child: GestureDetector(
                      onVerticalDragUpdate: _dragUpdate,
                      onVerticalDragEnd: _dragEnd,
                      child: ExcludeFocus(
                        excluding: isTv && !expanded,
                        child: FullPlayer(
                          artHeight: landscape ? full.width : full.height,
                          panelWidth: panelW,
                          reveal: _open,
                          sideArtWidth: sideArtWidth,
                          playFocus: _playFocus,
                        ),
                      ),
                    ),
                  ),
                ),
              if (track != null)
                AnimatedBuilder(
                  animation: Listenable.merge([_open, _drop]),
                  builder: (context, child) {
                    // Abierto del todo: la portada es un carrusel con la cola
                    // (se desliza a los lados para cambiar de canción).
                    final carousel =
                        !video &&
                        !landscape &&
                        _open.value > 0.995 &&
                        _drop.value == 0;
                    final t = Curves.easeInOut.transform(_open.value);
                    final r = carousel
                        ? Rect.fromLTWH(
                            // En la tablet de pie, de lado a lado: asoman
                            // las portadas vecinas.
                            tablet ? 0 : panelLeft,
                            full.top,
                            tablet ? w : panelW,
                            full.height,
                          )
                        : Rect.lerp(
                            mini.shift(Offset(0, _drop.value * _dropDistance)),
                            full,
                            _open.value,
                          )!;
                    // El GestureDetector queda siempre en el mismo lugar del
                    // árbol: así, al bajar arrastrando desde la portada, el
                    // gesto sigue aunque el carrusel ya no se vea.
                    return Positioned.fromRect(
                      rect: r,
                      child: GestureDetector(
                        onVerticalDragUpdate: _dragUpdate,
                        onVerticalDragEnd: _dragEnd,
                        child: IgnorePointer(
                          ignoring: !carousel,
                          child: carousel
                              ? _ArtCarousel(
                                  side: full.width,
                                  width: tablet ? w : panelW,
                                )
                              : _HideWithMini(
                                  hidden: widget.hideMini && _closed,
                                  child: Opacity(
                                    opacity: 1 - _drop.value,
                                    child: video
                                        ? ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              lerpDouble(8, 16, t)!,
                                            ),
                                            child: child,
                                          )
                                        : _AlbumArt(
                                            track: track,
                                            radius: lerpDouble(8, 16, t)!,
                                            openness: _open.value,
                                          ),
                                  ),
                                ),
                        ),
                      ),
                    );
                  },
                  child: video ? engine.buildView(context) : null,
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Se va con el minirreproductor cuando este se esconde (p. ej. en un chat):
/// baja y se desvanece igual que él.
class _HideWithMini extends StatelessWidget {
  const _HideWithMini({required this.hidden, required this.child});
  final bool hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSlide(
    // La portada mide menos que el mini: baja más para salir igual.
    offset: Offset(0, hidden ? 2.4 : 0),
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
    child: AnimatedOpacity(
      opacity: hidden ? 0 : 1,
      duration: const Duration(milliseconds: 180),
      child: child,
    ),
  );
}

/// Portada del álbum que viaja entre el minirreproductor y la pantalla
/// completa. Cambia con un fundido al pasar de canción y se encoge un poco
/// en pausa, como en Apple Music.
class _AlbumArt extends ConsumerWidget {
  const _AlbumArt({
    required this.track,
    required this.radius,
    required this.openness,
  });
  final Track track;
  final double radius;
  final double openness;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(trackArtworkProvider(track));
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    final scale = lerpDouble(1, playing ? 1 : 0.86, openness)!;
    return AnimatedScale(
      scale: scale,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutBack,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25 * openness),
              blurRadius: 28 * openness,
              offset: Offset(0, 8 * openness),
            ),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, box) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: ScaleTransition(
                scale: Tween(begin: 0.96, end: 1.0).animate(anim),
                child: child,
              ),
            ),
            child: Artwork(
              url,
              key: ValueKey('${track.key}|$url'),
              size: box.maxWidth,
              radius: radius,
            ),
          ),
        ),
      ),
    );
  }
}

/// Portada del reproductor completo como carrusel de la cola, como el
/// Spotify de antes: asoma un borde de la siguiente (y de la anterior), y al
/// deslizar la portada que llega crece hasta su tamaño normal. Al soltar en
/// otra portada suena esa canción.
class _ArtCarousel extends ConsumerStatefulWidget {
  const _ArtCarousel({required this.side, required this.width});

  /// Lado de la portada centrada.
  final double side;

  /// Ancho del carrusel (el del panel del reproductor).
  final double width;

  @override
  ConsumerState<_ArtCarousel> createState() => _ArtCarouselState();
}

class _ArtCarouselState extends ConsumerState<_ArtCarousel> {
  late PageController _pages = _controller(ref.read(playerProvider).index);

  /// Página donde se soltó el dedo y que ya se pidió reproducir.
  int? _requested;

  double get _fraction =>
      ((widget.side + _artGap) / widget.width).clamp(0.1, 1.0);

  PageController _controller(int page) =>
      PageController(initialPage: max(page, 0), viewportFraction: _fraction);

  @override
  void didUpdateWidget(_ArtCarousel old) {
    super.didUpdateWidget(old);
    if (old.side != widget.side || old.width != widget.width) {
      final page = _pages.hasClients
          ? _pages.page!.round()
          : ref.read(playerProvider).index;
      _pages.dispose();
      _pages = _controller(page);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// Al terminar de deslizar, reproduce la canción que quedó al centro.
  bool _onScroll(ScrollNotification n) {
    if (n is! ScrollEndNotification || !_pages.hasClients) return false;
    final page = _pages.page!.round();
    final state = ref.read(playerProvider);
    if (page != state.index && page != _requested) {
      _requested = page;
      HapticFeedback.selectionClick();
      ref.read(playerProvider.notifier).jumpTo(page);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(playerProvider.select((s) => s.queue));
    final index = ref.watch(playerProvider.select((s) => s.index));
    // La canción cambió por otro lado (botones, notificación, fin de la
    // canción): el carrusel se mueve solo hasta ella.
    ref.listen(playerProvider.select((s) => s.index), (_, next) {
      _requested = null;
      if (!_pages.hasClients || next < 0) return;
      if (_pages.page!.round() == next) return;
      if ((_pages.page! - next).abs() > 3) {
        _pages.jumpToPage(next);
      } else {
        _pages.animateToPage(
          next,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        );
      }
    });

    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: PageView.builder(
        key: const ValueKey('carrusel-portadas'),
        controller: _pages,
        clipBehavior: Clip.none,
        itemCount: queue.length,
        itemBuilder: (context, i) => AnimatedBuilder(
          animation: _pages,
          builder: (context, child) {
            final page = _pages.hasClients && _pages.position.haveDimensions
                ? _pages.page!
                : index.toDouble();
            // 1 al centro, más chica a los lados.
            final away = (page - i).abs().clamp(0.0, 1.0);
            final scale = 1 - 0.08 * Curves.easeOut.transform(away);
            return Transform.scale(scale: scale, child: child);
          },
          child: Center(
            child: SizedBox.square(
              dimension: widget.side,
              child: i == index
                  ? _AlbumArt(track: queue[i], radius: 16, openness: 1)
                  // Las vecinas aparecen con un fundido al abrir.
                  : TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 250),
                      builder: (context, o, child) =>
                          Opacity(opacity: o, child: child),
                      child: _QueueArt(track: queue[i]),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Portada de otra canción de la cola en el carrusel (sin animación de pausa).
class _QueueArt extends ConsumerWidget {
  const _QueueArt({required this.track});
  final Track track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(trackArtworkProvider(track));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 28,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, box) => Artwork(url, size: box.maxWidth, radius: 16),
      ),
    );
  }
}

/// Cierra el reproductor (música, cola y notificación), sin avisos.
Future<void> closePlayer(WidgetRef ref) async {
  HapticFeedback.lightImpact();
  await ref.read(playerProvider.notifier).close();
}

class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key, this.artSpace = _miniArt});

  /// Ancho de la portada (o video) que se dibuja encima, a la izquierda.
  final double artSpace;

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

    final glass = GlassTheme.of(context).enabled;
    final body = InkWell(
      onTap: player.expand,
      child: Stack(
        children: [
          Row(
            children: [
              // Espacio donde se dibuja la portada.
              SizedBox(width: 8 + artSpace + 12),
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
              // En la TV el mini solo informa: se maneja abriendo el
              // reproductor completo desde la barra lateral.
              if (!isTv) ...[
                IconButton(
                  visualDensity: VisualDensity.compact,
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
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Siguiente',
                  icon: const Icon(Icons.skip_next_rounded),
                  onPressed: player.next,
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Cerrar reproductor',
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => closePlayer(ref),
                ),
              ],
              const SizedBox(width: 2),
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
    );
    // En Cristal es una cápsula de vidrio, igual que la barra de abajo.
    if (glass) {
      return GlassSurface(
        borderRadius: BorderRadius.circular(24),
        opacity: 0.5,
        child: Material(type: MaterialType.transparency, child: body),
      );
    }
    return Material(
      color: scheme.surfaceContainer.withValues(alpha: 0.98),
      elevation: 6,
      shadowColor: Colors.black38,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: body,
    );
  }
}

/// Color principal de una portada, para teñir el fondo del reproductor.
/// Color principal de una portada (tiñe el fondo del reproductor y la letra).
final artColorProvider = FutureProvider.family<Color?, String>((
  ref,
  url,
) async {
  final scheme = await ColorScheme.fromImageProvider(
    provider: artworkProvider(url, 120),
    brightness: Brightness.dark,
  );
  return scheme.primary;
});

class FullPlayer extends ConsumerWidget {
  const FullPlayer({
    super.key,
    required this.artHeight,
    required this.panelWidth,
    this.reveal = kAlwaysCompleteAnimation,
    this.sideArtWidth,
    this.playFocus,
  });

  /// Para seleccionar Play al abrir (TV).
  final FocusNode? playFocus;

  /// Alto de la portada (o video), que se dibuja encima.
  final double artHeight;
  final double panelWidth;

  /// iPad o tablet acostada: ancho de la columna izquierda de la portada.
  /// null = una sola columna (celular y tablet de pie).
  final double? sideArtWidth;

  /// Avance de la apertura (0 a 1): título, barra y botones aparecen uno
  /// tras otro.
  final Animation<double> reveal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(playerProvider);
    final track = s.current;
    if (track == null) return const SizedBox.shrink();
    final player = ref.read(playerProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final fav = ref.watch(isFavoriteProvider(track)).value ?? false;
    final maxMs = max(s.duration.inMilliseconds, 1).toDouble();
    final art = ref.watch(trackArtworkProvider(track));
    final tint = art == null ? null : ref.watch(artColorProvider(art)).value;
    final engine = ref.watch(playbackEngineProvider);
    final downloads = ref.watch(downloadsProvider);
    final canDownload = ref.watch(downloadsSupportedProvider);
    final progress = downloads.progressOf(track);
    final remaining = s.duration - s.position;
    final glass = GlassTheme.of(context).enabled;
    // Color de acento: en Cristal, el de la portada (aclarado); en Clásico,
    // el del tema, como siempre.
    final accent = tint == null || !glass || GlassTheme.of(context).neon
        ? scheme.primary
        : Color.lerp(
            tint,
            Theme.of(context).brightness == Brightness.dark
                ? Colors.white
                : Colors.black,
            0.35,
          )!;

    Widget reveal(double start, Widget child) =>
        _Reveal(animation: this.reveal, start: start, child: child);

    final glassTheme = GlassTheme.of(context);

    // Fila de botones de abajo: en Cristal, en una cápsula de vidrio.
    Widget extras(Widget row) => !glass
        ? row
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: GlassSurface(
              borderRadius: BorderRadius.circular(30),
              opacity: 0.14,
              shadow: false,
              always: true,
              neutral: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: row,
              ),
            ),
          );

    final header = SizedBox(
      height: 56,
      child: Row(
        children: [
          const SizedBox(width: 6),
          _PlayerButton(
            tooltip: 'Cerrar',
            size: 44,
            iconSize: 30,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            onPressed: player.collapse,
          ),
          const Expanded(
            child: Text(
              'REPRODUCIENDO',
              textAlign: TextAlign.center,
              style: TextStyle(letterSpacing: 2, fontSize: 13),
            ),
          ),
          _PlayerButton(
            tooltip: 'Opciones',
            size: 44,
            icon: const Icon(Icons.more_vert),
            onPressed: () => showTrackMenu(context, ref, track),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
    final controls = Column(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        reveal(
          0.35,
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: isTv ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      ValueListenableBuilder(
                        valueListenable: engine.problem,
                        builder: (context, problem, _) => problem == null
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: GestureDetector(
                                  onTap: () => _showProblem(context, problem),
                                  child: Text(
                                    '(Toca para ver todo) $problem',
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: scheme.error,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
                _FirmTap(
                  tooltip: fav ? 'Quitar de Favoritos' : 'Agregar a Favoritos',
                  onTap: () =>
                      ref.read(libraryActionsProvider).toggleFavorite(track),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    transitionBuilder: (c, a) =>
                        ScaleTransition(scale: a, child: c),
                    child: Icon(
                      fav ? Icons.favorite : Icons.favorite_border,
                      key: ValueKey(fav),
                      size: 30,
                      color: fav ? accent : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        reveal(
          0.45,
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                child: _ProgressBar(
                  value: s.position.inMilliseconds.clamp(0, maxMs).toDouble(),
                  max: maxMs,
                  onSeek: (v) => player.seek(Duration(milliseconds: v.round())),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(formatDuration(s.position)),
                    Text(
                      '-${formatDuration(remaining.isNegative ? Duration.zero : remaining)}',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        reveal(
          0.55,
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _PlayerButton(
                tooltip: 'Aleatorio',
                size: 44,
                iconSize: 28,
                bare: true,
                tint: accent,
                active: s.shuffle,
                icon: Icon(
                  Icons.shuffle_rounded,
                  color: s.shuffle ? accent : null,
                ),
                onPressed: player.toggleShuffle,
              ),
              _PlayerButton(
                tooltip: 'Anterior',
                size: 56,
                iconSize: 44,
                bare: true,
                icon: const Icon(Icons.skip_previous_rounded),
                onPressed: player.previous,
              ),
              _PlayButton(
                focusNode: playFocus,
                glow: accent,
                tooltip: s.isPlaying ? 'Pausar' : 'Reproducir',
                iconSize: 44,
                padding: const EdgeInsets.all(16),
                icon: s.isBuffering
                    ? SizedBox.square(
                        dimension: 44,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: glass ? scheme.onSurface : scheme.onPrimary,
                          ),
                        ),
                      )
                    : AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        transitionBuilder: (c, a) =>
                            ScaleTransition(scale: a, child: c),
                        child: Icon(
                          s.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          key: ValueKey(s.isPlaying),
                        ),
                      ),
                onPressed: player.togglePlay,
              ),
              _PlayerButton(
                tooltip: 'Siguiente',
                size: 56,
                iconSize: 44,
                bare: true,
                icon: const Icon(Icons.skip_next_rounded),
                onPressed: player.next,
              ),
              _PlayerButton(
                size: 44,
                iconSize: 28,
                bare: true,
                tint: accent,
                active: s.repeat != LoopMode.off,
                tooltip: switch (s.repeat) {
                  LoopMode.off => 'Repetir',
                  LoopMode.all => 'Repetir todo',
                  LoopMode.one => 'Repetir una',
                },
                icon: Icon(
                  s.repeat == LoopMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  color: s.repeat == LoopMode.off ? null : accent,
                ),
                onPressed: player.cycleRepeat,
              ),
            ],
          ),
        ),
        reveal(
          0.65,
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: extras(
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    tooltip: 'Agregar a una lista',
                    icon: const Icon(Icons.playlist_add_rounded),
                    onPressed: () => showAddToPlaylist(context, ref, track),
                  ),
                  if (canDownload)
                    _DownloadButton(
                      downloaded: downloads.has(track),
                      progress: progress,
                      onPressed: () {
                        final d = ref.read(downloadsProvider.notifier);
                        downloads.has(track)
                            ? d.remove(track)
                            : d.download(track);
                      },
                    ),
                  IconButton(
                    tooltip: 'Temporizador de sueño',
                    icon: Icon(
                      s.hasSleepTimer ? Icons.bedtime : Icons.bedtime_outlined,
                      color: s.hasSleepTimer ? accent : null,
                    ),
                    onPressed: () => showSleepTimer(context),
                  ),
                  IconButton(
                    tooltip: 'Letra',
                    icon: const Icon(Icons.lyrics_outlined),
                    onPressed: () => showLyrics(context),
                  ),
                  IconButton(
                    tooltip: 'A continuación',
                    icon: const Icon(Icons.queue_music_rounded),
                    onPressed: () => showQueue(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
    final side = sideArtWidth;
    final Widget body = side == null
        ? Center(
            child: SizedBox(
              width: panelWidth,
              child: Column(
                children: [
                  header,
                  // Espacio donde se dibuja la portada (o el video).
                  SizedBox(height: 16 + artHeight),
                  // Lo demás se reparte el espacio que queda, sin apretarse.
                  Expanded(child: controls),
                ],
              ),
            ),
          )
        // iPad o tablet acostada: portada a la izquierda (se dibuja encima)
        // con lo que sigue debajo; título, botones y letra a la derecha.
        : Column(
            children: [
              header,
              Expanded(
                child: Row(
                  children: [
                    SizedBox(
                      width: side,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          48,
                          16 + artHeight + 20,
                          0,
                          16,
                        ),
                        child: reveal(0.5, const _UpNextStrip()),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(8, 0, 32, 24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  height: isTv ? 290 : artHeight * 0.8,
                                  child: controls,
                                ),
                                const SizedBox(height: 16),
                                reveal(0.6, const _LyricsPeek()),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );

    return Material(
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: tint ?? scheme.primary),
        duration: const Duration(milliseconds: 600),
        builder: (context, color, child) => glassTheme.enabled && art != null
            ? BlurredArtBackground(
                url: art,
                tint: color ?? scheme.primary,
                cheap: !glassTheme.blur,
                child: child!,
              )
            : DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      (color ?? scheme.primary).withValues(alpha: 0.45),
                      Color.alphaBlend(
                        (color ?? scheme.primary).withValues(alpha: 0.12),
                        scheme.surface,
                      ),
                      scheme.surface,
                    ],
                    stops: const [0, 0.55, 1],
                  ),
                ),
                child: child,
              ),
        child: SafeArea(child: body),
      ),
    );
  }
}

/// Fondo del reproductor en Cristal: la portada muy desenfocada y
/// agrandada, con un velo para que el texto se lea bien.
class BlurredArtBackground extends StatelessWidget {
  const BlurredArtBackground({
    super.key,
    required this.url,
    required this.tint,
    required this.child,
    this.cheap = false,
  });
  final String url;
  final Color tint;
  final Widget child;

  /// Con "Reducir transparencia": en vez de desenfocar en vivo, se estira una
  /// versión diminuta de la portada (16 px), que ya se ve borrosa y no
  /// cuesta nada dibujar.
  final bool cheap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Versión liviana: la portada diminuta (16 px) estirada ya se ve
    // borrosa. Es lo que se usa con Reducir transparencia y, con Cristal,
    // mientras se prepara la versión desenfocada de verdad.
    final tiny = Image(
      image: ResizeImage(artworkProvider(url, 120), width: 16, height: 16),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => ColoredBox(color: tint),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: scheme.surface),
        RepaintBoundary(
          child: Transform.scale(
            scale: 1.4,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 600),
              child: cheap
                  ? KeyedSubtree(key: ValueKey(('tiny', url)), child: tiny)
                  // Como en la primera versión de Cristal: desenfoque en
                  // vivo de la portada.
                  : ImageFiltered(
                      key: ValueKey(('blur', url)),
                      imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                      child: Image(
                        image: artworkProvider(url, 120),
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: double.infinity,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => ColoredBox(color: tint),
                      ),
                    ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                scheme.surface.withValues(alpha: dark ? 0.25 : 0.35),
                scheme.surface.withValues(alpha: dark ? 0.55 : 0.6),
                scheme.surface.withValues(alpha: dark ? 0.8 : 0.82),
              ],
            ),
          ),
        ),
        // Neón: más oscuro y con las luces del color del tema, como el resto
        // de la app.
        if (GlassTheme.of(context).neon) ...[
          ColoredBox(color: Colors.black.withValues(alpha: 0.45)),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-1, -1),
                radius: 0.9,
                colors: [
                  scheme.primary.withValues(alpha: 0.30),
                  scheme.primary.withValues(alpha: 0),
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(1.1, 1),
                radius: 1.0,
                colors: [
                  scheme.secondary.withValues(alpha: 0.28),
                  scheme.secondary.withValues(alpha: 0),
                ],
              ),
            ),
          ),
        ],
        child,
      ],
    );
  }
}

/// Botón grande de reproducir. En Cristal es un círculo de vidrio con un
/// toque del color de la paleta.
/// Botón de play/pausa: círculo de vidrio grande con un brillo suave del
/// color de la portada.
class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.glow,
    required this.tooltip,
    required this.iconSize,
    required this.padding,
    required this.icon,
    required this.onPressed,
    this.focusNode,
  });
  final FocusNode? focusNode;
  final Color glow;
  final String tooltip;
  final double iconSize;
  final EdgeInsets padding;
  final Widget icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // En Clásico, el botón relleno del color del tema de siempre.
    if (!GlassTheme.of(context).enabled) {
      return IconButton.filled(
        focusNode: focusNode,
        tooltip: tooltip,
        iconSize: iconSize,
        padding: padding,
        icon: icon,
        onPressed: onPressed,
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(color: glow.withValues(alpha: 0.30), blurRadius: 26),
            ],
          ),
        ),
        _PlayerButton(
          tooltip: tooltip,
          size: 76,
          iconSize: iconSize,
          strong: true,
          focusNode: focusNode,
          icon: icon,
          onPressed: onPressed,
        ),
      ],
    );
  }
}

/// Botón redondo del reproductor completo: en Cristal, vidrio claro y
/// transparente (deja ver la portada difuminada); en Clásico, un botón
/// simple sin fondo.
class _PlayerButton extends StatelessWidget {
  const _PlayerButton({
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 44,
    this.iconSize = 24,
    this.active = false,
    this.strong = false,
    this.bare = false,
    this.tint,
    this.focusNode,
  });

  final FocusNode? focusNode;

  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;

  /// Sin círculo: en Cristal el vidrio va en el propio ícono (aleatorio,
  /// anterior, siguiente y repetir). Solo Play/Pausa conserva el círculo.
  final bool bare;

  /// Color del ícono de vidrio cuando está encendido (aleatorio, repetir).
  final Color? tint;

  /// Encendido (aleatorio, repetir): el vidrio se nota un poco más.
  final bool active;

  /// El de play: un poco más visible que los demás.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (!GlassTheme.of(context).enabled) {
      return IconButton(
        tooltip: tooltip,
        iconSize: iconSize,
        icon: icon,
        onPressed: onPressed,
      );
    }
    if (bare) {
      Widget button = PressScale(
        child: SizedBox.square(
          dimension: max(size, 48),
          child: Material(
            type: MaterialType.transparency,
            child: InkResponse(
              radius: size / 2 + 4,
              onTap: onPressed,
              child: Center(
                child: GlassIcon(
                  icon: icon,
                  size: iconSize,
                  tint: active ? tint : null,
                ),
              ),
            ),
          ),
        ),
      );
      if (tooltip != null) button = Tooltip(message: tooltip, child: button);
      return button;
    }
    Widget button = PressScale(
      child: SizedBox.square(
        dimension: size,
        child: GlassSurface(
          circle: true,
          shadow: false,
          always: true,
          neutral: true,
          opacity: strong || active ? 0.22 : 0.12,
          sigma: 12,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              focusNode: focusNode,
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: Center(
                child: IconTheme.merge(
                  data: IconThemeData(size: iconSize, color: scheme.onSurface),
                  child: icon,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (tooltip != null) button = Tooltip(message: tooltip, child: button);
    return button;
  }
}

/// Botón que responde al toque aunque otro gesto (deslizar el reproductor
/// hacia abajo) gane la pelea de gestos. En algunos Huawei el toque llega con
/// un temblor mínimo y el arrastre se lo quedaba: el corazón no hacía nada.
/// Aquí basta con soltar el dedo cerca de donde se apoyó.
class _FirmTap extends StatefulWidget {
  const _FirmTap({
    required this.tooltip,
    required this.onTap,
    required this.child,
  });
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_FirmTap> createState() => _FirmTapState();
}

class _FirmTapState extends State<_FirmTap> {
  static const _maxMove = 24.0;
  Offset? _down;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => isTv
      // Con el control remoto: un botón normal, que se puede seleccionar.
      ? IconButton(
          tooltip: widget.tooltip,
          icon: widget.child,
          onPressed: widget.onTap,
        )
      : _touch(context);

  Widget _touch(BuildContext context) => Tooltip(
    message: widget.tooltip,
    child: Semantics(
      button: true,
      onTap: widget.onTap,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => setState(() {
          _down = e.position;
          _pressed = true;
        }),
        onPointerCancel: (_) => setState(() {
          _down = null;
          _pressed = false;
        }),
        onPointerUp: (e) {
          final down = _down;
          setState(() {
            _down = null;
            _pressed = false;
          });
          if (down != null && (e.position - down).distance < _maxMove) {
            HapticFeedback.selectionClick();
            widget.onTap();
          }
        },
        child: SizedBox.square(
          dimension: 48,
          child: AnimatedScale(
            scale: _pressed ? 0.85 : 1,
            duration: const Duration(milliseconds: 120),
            child: Center(child: widget.child),
          ),
        ),
      ),
    ),
  );
}

/// Línea de tiempo pareja (sin bolita), como en Apple Music: se engrosa al
/// tocarla y se puede arrastrar o tocar para saltar.
class _ProgressBar extends StatefulWidget {
  const _ProgressBar({
    required this.value,
    required this.max,
    required this.onSeek,
  });
  final double value;
  final double max;
  final ValueChanged<double> onSeek;

  @override
  State<_ProgressBar> createState() => _ProgressBarState();
}

class _ProgressBarState extends State<_ProgressBar> {
  /// Valor mientras se arrastra (null = sigue a la canción).
  double? _drag;

  /// TV: con la barra seleccionada, izquierda y derecha saltan 10 segundos.
  Widget _tvSeek(Widget child) => !isTv
      ? child
      : Focus(
          onKeyEvent: (_, event) {
            final step = switch (event.logicalKey) {
              LogicalKeyboardKey.arrowLeft => -10000.0,
              LogicalKeyboardKey.arrowRight => 10000.0,
              _ => null,
            };
            if (step == null) return KeyEventResult.ignored;
            if (event is! KeyUpEvent) {
              widget.onSeek((widget.value + step).clamp(0.0, widget.max));
            }
            return KeyEventResult.handled;
          },
          child: child,
        );

  double _valueAt(Offset local, double width) =>
      (local.dx / width).clamp(0.0, 1.0) * widget.max;

  @override
  Widget build(BuildContext context) {
    // Neón: la línea con el color del tema (y su brillo).
    final neon = GlassTheme.of(context).enabled && GlassTheme.of(context).neon;
    final color = neon
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.onSurface;
    final value = (_drag ?? widget.value).clamp(0.0, widget.max);
    final fraction = widget.max <= 0 ? 0.0 : value / widget.max;
    final active = _drag != null;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        return Semantics(
          slider: true,
          value: '${(fraction * 100).round()} %',
          child: _tvSeek(
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (d) =>
                  setState(() => _drag = _valueAt(d.localPosition, width)),
              onHorizontalDragUpdate: (d) =>
                  setState(() => _drag = _valueAt(d.localPosition, width)),
              onHorizontalDragEnd: (_) {
                final v = _drag;
                setState(() => _drag = null);
                if (v != null) widget.onSeek(v);
              },
              onHorizontalDragCancel: () => setState(() => _drag = null),
              onTapUp: (d) => widget.onSeek(_valueAt(d.localPosition, width)),
              child: SizedBox(
                height: 28,
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: active ? 12 : 7,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: neon
                          ? [
                              BoxShadow(
                                color: color.withValues(alpha: 0.45),
                                blurRadius: 10,
                              ),
                            ]
                          : null,
                    ),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: fraction,
                      heightFactor: 1,
                      child: ColoredBox(
                        color: color.withValues(alpha: active ? 0.95 : 0.8),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Aparece deslizándose hacia arriba cuando la apertura pasa de [start].
class _Reveal extends StatelessWidget {
  const _Reveal({
    required this.animation,
    required this.start,
    required this.child,
  });
  final Animation<double> animation;
  final double start;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final t = Curves.easeOutCubic.transform(
        ((animation.value - start) / (1 - start)).clamp(0.0, 1.0),
      );
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 24 * (1 - t)),
          child: child,
        ),
      );
    },
  );
}

/// Descargar la canción: muestra el avance en un anillo.
class _DownloadButton extends StatelessWidget {
  const _DownloadButton({
    required this.downloaded,
    required this.progress,
    required this.onPressed,
  });
  final bool downloaded;
  final double? progress;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (progress != null) {
      return IconButton(
        tooltip: 'Descargando ${(progress! * 100).round()} %',
        onPressed: null,
        icon: SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(
            value: progress == 0 ? null : progress,
            strokeWidth: 2.5,
          ),
        ),
      );
    }
    return IconButton(
      tooltip: downloaded ? 'Quitar descarga' : 'Descargar',
      icon: Icon(
        downloaded ? Icons.download_done_rounded : Icons.download_rounded,
        color: downloaded ? scheme.primary : null,
      ),
      onPressed: onPressed,
    );
  }
}

Future<void> showQueue(BuildContext context) {
  return showAppSheet<void>(
    context: context,
    scrollable: false,
    height: 0.7,
    builder: (sheet) => Consumer(
      builder: (context, ref, _) {
        final s = ref.watch(playerProvider);
        final scheme = Theme.of(context).colorScheme;
        return Column(
          children: [
            SheetHeader(
              icon: Icons.queue_music_rounded,
              title: 'A continuación',
              subtitle: '${s.queue.length} canciones',
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 16),
                itemCount: s.queue.length,
                itemBuilder: (context, i) {
                  final t = s.queue[i];
                  final isCurrent = i == s.index;
                  return StaggeredIn(
                    index: i,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        selected: isCurrent,
                        selectedTileColor: scheme.primary.withValues(
                          alpha: 0.14,
                        ),
                        leading: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 28,
                              child: isCurrent
                                  ? const Icon(Icons.graphic_eq_rounded)
                                  : Text(
                                      '${i + 1}',
                                      textAlign: TextAlign.center,
                                    ),
                            ),
                            const SizedBox(width: 8),
                            Artwork(
                              ref.watch(trackArtworkProvider(t)),
                              size: 48,
                              radius: 8,
                            ),
                          ],
                        ),
                        title: Text(
                          t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(t.artist, maxLines: 1),
                        onTap: () =>
                            ref.read(playerProvider.notifier).jumpTo(i),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    ),
  );
}

Future<void> showSleepTimer(BuildContext context) => showAppSheet<void>(
  context: context,
  builder: (sheet) => const _SleepTimerSheet(),
);

/// Temporizador de sueño: tarjeta con cuenta regresiva en un anillo y
/// opciones en forma de pastillas, con los colores de la paleta.
class _SleepTimerSheet extends ConsumerWidget {
  const _SleepTimerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(playerProvider);
    final player = ref.read(playerProvider.notifier);
    void close() => Navigator.of(context).pop();
    void set(Duration d) {
      player.setSleepTimer(d);
      close();
    }

    Future<void> custom() async {
      final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(
          DateTime.now().add(const Duration(hours: 1)),
        ),
        helpText: 'Detener a las',
      );
      if (t == null) return;
      final now = DateTime.now();
      var at = DateTime(now.year, now.month, now.day, t.hour, t.minute);
      if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
      set(at.difference(now));
    }

    final active = s.sleepTotal?.inMinutes;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SheetHeader(
          icon: Icons.bedtime_rounded,
          title: 'Temporizador de sueño',
          subtitle: s.hasSleepTimer ? 'Activo' : 'La música se detiene sola',
        ),
        if (s.sleepAt != null)
          _Countdown(
            at: s.sleepAt!,
            total: s.sleepTotal ?? const Duration(minutes: 1),
            onCancel: () {
              player.cancelSleepTimer();
              close();
            },
          )
        else if (s.sleepAtEndOfTrack)
          _ActiveCard(
            icon: Icons.music_note_rounded,
            text: 'Se detiene al terminar la canción',
            onCancel: () {
              player.cancelSleepTimer();
              close();
            },
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: StaggeredIn(
            index: 0,
            child: _TimerPill(
              icon: Icons.music_note_rounded,
              label: 'Fin de la canción',
              selected: s.sleepAtEndOfTrack,
              wide: true,
              onTap: () {
                player.sleepAtEndOfTrack();
                close();
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: LayoutBuilder(
            builder: (context, box) {
              final w = (box.maxWidth - 20) / 3;
              var i = 1;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final m in [15, 30, 45, 60, 90])
                    SizedBox(
                      width: w,
                      child: StaggeredIn(
                        index: i++,
                        child: _TimerPill(
                          label: '$m',
                          caption: 'min',
                          selected: active == m && s.sleepAt != null,
                          onTap: () => set(Duration(minutes: m)),
                        ),
                      ),
                    ),
                  SizedBox(
                    width: w,
                    child: StaggeredIn(
                      index: i++,
                      child: _TimerPill(
                        icon: Icons.edit_rounded,
                        label: 'Hora',
                        caption: 'personalizado',
                        onTap: custom,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TimerPill extends StatelessWidget {
  const _TimerPill({
    required this.label,
    required this.onTap,
    this.caption,
    this.icon,
    this.selected = false,
    this.wide = false,
  });

  final String label;
  final String? caption;
  final IconData? icon;
  final bool selected;
  final bool wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.onPrimary : scheme.onSecondaryContainer;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: selected
              ? LinearGradient(colors: [scheme.primary, scheme.tertiary])
              : null,
          color: selected ? null : scheme.secondaryContainer,
        ),
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: wide ? 60 : 80,
            child: wide
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (icon != null) Icon(icon, color: fg),
                      const SizedBox(width: 10),
                      Text(
                        label,
                        style: TextStyle(
                          color: fg,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (icon != null)
                        Icon(icon, color: fg, size: 22)
                      else
                        Text(
                          label,
                          style: TextStyle(
                            color: fg,
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            height: 1.1,
                          ),
                        ),
                      Text(
                        icon != null ? label : caption ?? '',
                        style: TextStyle(
                          color: fg.withValues(alpha: 0.8),
                          fontSize: icon != null ? 14 : 12,
                          fontWeight: icon != null
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Cuenta regresiva del temporizador con un anillo de progreso.
class _Countdown extends StatelessWidget {
  const _Countdown({
    required this.at,
    required this.total,
    required this.onCancel,
  });
  final DateTime at;
  final Duration total;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StreamBuilder<int>(
      stream: Stream.periodic(const Duration(seconds: 1), (i) => i),
      builder: (context, _) {
        final left = at.difference(DateTime.now());
        final rem = left.isNegative ? Duration.zero : left;
        final frac = total.inSeconds == 0
            ? 0.0
            : (rem.inSeconds / total.inSeconds).clamp(0.0, 1.0);
        final mm = rem.inMinutes.toString().padLeft(2, '0');
        final ss = rem.inSeconds.remainder(60).toString().padLeft(2, '0');
        return _ActiveCard(
          onCancel: onCancel,
          text:
              'Se detiene a las ${TimeOfDay.fromDateTime(at).format(context)}',
          ring: SizedBox.square(
            dimension: 92,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: frac,
                    strokeWidth: 8,
                    strokeCap: StrokeCap.round,
                    backgroundColor: scheme.primary.withValues(alpha: 0.15),
                  ),
                ),
                Text(
                  rem.inHours > 0
                      ? '${rem.inHours}:${rem.inMinutes.remainder(60).toString().padLeft(2, '0')}'
                      : '$mm:$ss',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ActiveCard extends StatelessWidget {
  const _ActiveCard({
    required this.text,
    required this.onCancel,
    this.icon,
    this.ring,
  });
  final String text;
  final IconData? icon;
  final Widget? ring;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          ring ?? Icon(icon, size: 32, color: scheme.onPrimaryContainer),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: onCancel,
                  icon: const Icon(Icons.close_rounded),
                  label: const Text('Cancelar'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Muestra el aviso de error completo, con botón para copiarlo.
void _showProblem(BuildContext context, String problem) {
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('No se pudo reproducir'),
      content: SingleChildScrollView(
        child: SelectableText(problem, style: const TextStyle(fontSize: 13)),
      ),
      actions: [
        TextButton(
          onPressed: () {
            final messenger = ScaffoldMessenger.maybeOf(context);
            Clipboard.setData(ClipboardData(text: problem));
            Navigator.pop(context);
            messenger?.showSnackBar(const SnackBar(content: Text('Copiado')));
          },
          child: const Text('Copiar'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    ),
  );
}

/// iPad acostado: las próximas canciones debajo de la portada. Tocar una la
/// pone a sonar.
class _UpNextStrip extends ConsumerWidget {
  const _UpNextStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(playerProvider);
    final next = s.upNext.take(6).toList();
    if (next.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'A continuación',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 60,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: next.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) => Tooltip(
              message: '${next[i].title} · ${next[i].artist}',
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () =>
                    ref.read(playerProvider.notifier).jumpTo(s.index + 1 + i),
                child: Artwork(
                  ref.watch(trackArtworkProvider(next[i])),
                  size: 60,
                  radius: 12,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// iPad acostado: la línea de la letra que suena, con la anterior y la
/// siguiente atenuadas. Tocarla abre la letra completa.
class _LyricsPeek extends ConsumerWidget {
  const _LyricsPeek();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(playerProvider.select((s) => s.current));
    if (track == null) return const SizedBox.shrink();
    final lyrics = ref.watch(lyricsProvider(track)).value;
    if (lyrics == null || !lyrics.synced || lyrics.lines.isEmpty) {
      return const SizedBox.shrink();
    }
    final position = ref.watch(playerProvider.select((s) => s.position));
    final at = lyrics.lineAt(position);
    final scheme = Theme.of(context).colorScheme;
    String line(int i) =>
        i >= 0 && i < lyrics.lines.length ? lyrics.lines[i].text : '';
    final dim = TextStyle(
      fontSize: 16,
      color: scheme.onSurface.withValues(alpha: 0.45),
    );
    return GlassSurface(
      borderRadius: BorderRadius.circular(22),
      opacity: 0.14,
      shadow: false,
      always: true,
      neutral: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => showLyrics(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
            child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line(at - 1), maxLines: 1, style: dim),
                  const SizedBox(height: 4),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: Text(
                      at < 0 ? '♪' : (line(at).isEmpty ? '♪' : line(at)),
                      key: ValueKey(at),
                      maxLines: isTv ? 1 : 2,
                      overflow: isTv ? TextOverflow.ellipsis : null,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(line(at + 1), maxLines: 1, style: dim),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
