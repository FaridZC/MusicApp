import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../music/data/music_source.dart';
import '../../music/presentation/music_widgets.dart';
import '../data/social_models.dart';

/// Ancho "de diseño" de las capas: todo se dibuja a este tamaño y luego se
/// escala al ancho real, así una historia se ve igual en cualquier pantalla.
const _designWidth = 360.0;

/// Colores para el texto de historias y publicaciones.
const layerColors = [
  '#FFFFFF',
  '#000000',
  '#FFD54F',
  '#FF7043',
  '#EC407A',
  '#AB47BC',
  '#42A5F5',
  '#66BB6A',
];

/// Tipos de letra: normal, serif, máquina de escribir, cursiva.
const layerFonts = ['Clásica', 'Serif', 'Máquina', 'Cursiva'];

Color layerColor(String hex) {
  final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
  return v == null ? Colors.white : Color(0xFF000000 | v);
}

TextStyle layerTextStyle(StoryLayer l) {
  final color = layerColor(l.color);
  final onBox = l.style == 1;
  return TextStyle(
    fontSize: 28,
    height: 1.15,
    fontWeight: l.font == 2 ? FontWeight.w500 : FontWeight.w800,
    fontStyle: l.font == 3 ? FontStyle.italic : FontStyle.normal,
    fontFamily: switch (l.font) {
      1 => 'serif',
      2 => 'monospace',
      _ => null,
    },
    color: onBox ? _contrastOn(color) : color,
    shadows: l.style == 0
        ? const [Shadow(blurRadius: 8, color: Colors.black54)]
        : null,
  );
}

Color _contrastOn(Color c) =>
    c.computeLuminance() > 0.5 ? Colors.black : Colors.white;

/// Una capa dibujada a tamaño de diseño (sin posición ni escala).
class LayerContent extends StatelessWidget {
  const LayerContent({super.key, required this.layer, this.track});
  final StoryLayer layer;
  final Track? track;

  @override
  Widget build(BuildContext context) {
    if (layer.isSong) {
      final t = track;
      if (t == null) return const SizedBox.shrink();
      return _SongSticker(track: t, style: layer.style);
    }
    final color = layerColor(layer.color);
    final text = Text(
      layer.text,
      textAlign: TextAlign.center,
      style: layerTextStyle(layer),
    );
    if (layer.style == 0) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _designWidth - 32),
        child: text,
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _designWidth - 32),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: layer.style == 1 ? color : Colors.black.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: text,
        ),
      ),
    );
  }
}

class _SongSticker extends StatelessWidget {
  const _SongSticker({required this.track, required this.style});
  final Track track;
  final int style;

  @override
  Widget build(BuildContext context) {
    switch (style) {
      case 1:
        return DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(30),
            boxShadow: const [
              BoxShadow(blurRadius: 10, color: Colors.black26),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 16, 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.graphic_eq, color: Colors.black, size: 20),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Text(
                    '${track.title} · ${track.artist}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      case 2:
        return Stack(
          clipBehavior: Clip.none,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [
                  BoxShadow(blurRadius: 14, color: Colors.black38),
                ],
              ),
              child: Artwork(track.artworkUrl, size: 130, radius: 16),
            ),
            const Positioned(
              right: -8,
              bottom: -8,
              child: CircleAvatar(
                radius: 16,
                backgroundColor: Colors.white,
                child: Icon(Icons.music_note, color: Colors.black, size: 18),
              ),
            ),
          ],
        );
      default:
        return DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [
              BoxShadow(blurRadius: 12, color: Colors.black26),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Artwork(track.artworkUrl, size: 44, radius: 8),
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 190),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.black87),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.play_circle_fill,
                  color: Colors.black,
                  size: 28,
                ),
              ],
            ),
          ),
        );
    }
  }
}

/// Dibuja las capas (textos y sticker de música) encima de una imagen.
///
/// Con [onChanged] se pueden mover con un dedo, agrandar y girar con dos,
/// y borrar arrastrándolas al basurero. Sin él solo se muestran; tocar el
/// sticker de música llama a [onSongTap].
class LayersView extends StatefulWidget {
  const LayersView({
    super.key,
    required this.layers,
    this.track,
    this.onChanged,
    this.onDelete,
    this.onTapLayer,
    this.onSongTap,
  });

  final List<StoryLayer> layers;
  final Track? track;
  final void Function(int index, StoryLayer layer)? onChanged;
  final void Function(int index)? onDelete;
  final void Function(int index)? onTapLayer;
  final VoidCallback? onSongTap;

  @override
  State<LayersView> createState() => _LayersViewState();
}

class _LayersViewState extends State<LayersView> {
  int? _dragging;
  bool _overTrash = false;
  StoryLayer? _start;
  Offset _startFocal = Offset.zero;
  Offset _startPos = Offset.zero;

  bool get _editable => widget.onChanged != null;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final h = box.maxHeight;
        final k = w / _designWidth;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < widget.layers.length; i++)
              _positioned(i, widget.layers[i], w, h, k),
            if (_editable && _dragging != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 16,
                child: Center(
                  child: AnimatedScale(
                    scale: _overTrash ? 1.3 : 1,
                    duration: const Duration(milliseconds: 150),
                    child: CircleAvatar(
                      radius: 26,
                      backgroundColor: _overTrash
                          ? Colors.redAccent
                          : Colors.black54,
                      child: const Icon(
                        Icons.delete_outline,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _positioned(int i, StoryLayer l, double w, double h, double k) {
    Widget child = Transform.rotate(
      angle: l.rotation,
      child: Transform.scale(
        scale: k * l.scale,
        child: LayerContent(layer: l, track: widget.track),
      ),
    );
    if (_editable) {
      child = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => widget.onTapLayer?.call(i),
        onScaleStart: (d) {
          setState(() => _dragging = i);
          _start = l;
          _startFocal = d.focalPoint;
          _startPos = Offset(l.x, l.y);
        },
        onScaleUpdate: (d) {
          final s = _start!;
          final delta = d.focalPoint - _startFocal;
          final x = (_startPos.dx + delta.dx / w).clamp(0.0, 1.0);
          final y = (_startPos.dy + delta.dy / h).clamp(0.0, 1.0);
          final over = y > 0.86 && (x - 0.5).abs() < 0.15;
          if (over != _overTrash) {
            HapticFeedback.selectionClick();
            setState(() => _overTrash = over);
          }
          widget.onChanged!(
            i,
            s.copyWith(
              x: x,
              y: y,
              scale: (s.scale * d.scale).clamp(0.3, 4.0),
              rotation: s.rotation + d.rotation,
            ),
          );
        },
        onScaleEnd: (_) {
          if (_overTrash) widget.onDelete?.call(i);
          setState(() {
            _dragging = null;
            _overTrash = false;
          });
        },
        child: child,
      );
    } else if (l.isSong && widget.onSongTap != null) {
      child = GestureDetector(onTap: widget.onSongTap, child: child);
    }
    return Positioned(
      left: l.x * w,
      top: l.y * h,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: Opacity(
          opacity: _dragging == i && _overTrash ? 0.5 : 1,
          child: child,
        ),
      ),
    );
  }
}

/// Hoja para escribir o editar un texto: color, fondo y tipo de letra.
Future<StoryLayer?> editTextLayer(BuildContext context, StoryLayer? initial) {
  return Navigator.of(context, rootNavigator: true).push<StoryLayer>(
    PageRouteBuilder(
      opaque: false,
      barrierColor: Colors.black87,
      pageBuilder: (_, _, _) => _TextEditor(
        initial: initial ?? const StoryLayer(type: 'text'),
      ),
      transitionsBuilder: (_, anim, _, child) =>
          FadeTransition(opacity: anim, child: child),
    ),
  );
}

class _TextEditor extends ConsumerStatefulWidget {
  const _TextEditor({required this.initial});
  final StoryLayer initial;

  @override
  ConsumerState<_TextEditor> createState() => _TextEditorState();
}

class _TextEditorState extends ConsumerState<_TextEditor> {
  late StoryLayer _layer = widget.initial;
  late final _controller = TextEditingController(text: widget.initial.text);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _done() {
    final text = _controller.text.trim();
    Navigator.of(context).pop(text.isEmpty ? null : _layer.copyWith(text: text));
  }

  @override
  Widget build(BuildContext context) {
    final preview = _layer.copyWith(
      text: _controller.text.isEmpty ? ' ' : _controller.text,
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Fondo del texto',
                  color: Colors.white,
                  icon: Icon(switch (_layer.style) {
                    1 => Icons.rectangle,
                    2 => Icons.rectangle_outlined,
                    _ => Icons.text_fields,
                  }),
                  onPressed: () => setState(
                    () => _layer = _layer.copyWith(
                      style: (_layer.style + 1) % 3,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(
                    () => _layer = _layer.copyWith(
                      font: (_layer.font + 1) % layerFonts.length,
                    ),
                  ),
                  child: Text(
                    layerFonts[_layer.font],
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _done,
                  child: const Text(
                    'Listo',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
              ],
            ),
            Expanded(
              child: Center(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    IgnorePointer(child: LayerContent(layer: preview)),
                    // Campo invisible encima: se escribe "sobre" la vista.
                    Opacity(
                      opacity: 0.01,
                      child: SizedBox(
                        width: _designWidth - 32,
                        child: TextField(
                          controller: _controller,
                          autofocus: true,
                          maxLines: null,
                          textAlign: TextAlign.center,
                          onChanged: (_) => setState(() {}),
                          style: layerTextStyle(_layer),
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            filled: false,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final c in layerColors)
                    GestureDetector(
                      onTap: () =>
                          setState(() => _layer = _layer.copyWith(color: c)),
                      child: Container(
                        width: 32,
                        height: 32,
                        margin: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: layerColor(c),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white,
                            width: c == _layer.color ? 3 : 1.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
