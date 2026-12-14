import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// Lado (en px) de la foto de perfil que se sube.
const avatarSize = 512;

/// Pantalla para mover y agrandar la foto dentro del círculo antes de subirla.
/// Devuelve la foto recortada (JPEG cuadrado de [avatarSize]) o null si se
/// canceló.
Future<Uint8List?> cropAvatar(BuildContext context, Uint8List bytes) async {
  final decoded = await decodeImageFromList(bytes);
  final size = Size(decoded.width.toDouble(), decoded.height.toDouble());
  decoded.dispose();
  if (!context.mounted) return null;
  final rect = await Navigator.of(context, rootNavigator: true).push<Rect>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _AvatarCropScreen(bytes: bytes, imageSize: size),
    ),
  );
  if (rect == null) return null;
  return compute(_cropJpeg, (bytes: bytes, rect: rect));
}

Uint8List _cropJpeg(({Uint8List bytes, Rect rect}) args) {
  final source = img.bakeOrientation(img.decodeImage(args.bytes)!);
  final r = args.rect;
  final cropped = img.copyCrop(
    source,
    x: r.left.round(),
    y: r.top.round(),
    width: math.max(1, r.width.round()),
    height: math.max(1, r.height.round()),
  );
  final out = cropped.width > avatarSize
      ? img.copyResize(
          cropped,
          width: avatarSize,
          height: avatarSize,
          interpolation: img.Interpolation.average,
        )
      : cropped;
  return img.encodeJpg(out, quality: 85);
}

/// Escala con la que la foto cubre justo el cuadro de lado [side].
double coverScale(Size image, double side) =>
    side / math.min(image.width, image.height);

/// Mantiene la foto cubriendo todo el cuadro (sin bordes vacíos).
Offset clampCropOffset(Offset offset, Size image, double side, double zoom) {
  final s = coverScale(image, side) * zoom;
  final w = image.width * s;
  final h = image.height * s;
  return Offset(offset.dx.clamp(side - w, 0.0), offset.dy.clamp(side - h, 0.0));
}

/// Parte de la foto original (en px) que queda dentro del cuadro. [offset]
/// es dónde queda la esquina superior izquierda de la foto en el cuadro.
Rect cropRectFor(Size image, double side, double zoom, Offset offset) {
  final s = coverScale(image, side) * zoom;
  final o = clampCropOffset(offset, image, side, zoom);
  final length = math.min(side / s, math.min(image.width, image.height));
  final left = (-o.dx / s).clamp(0.0, image.width - length);
  final top = (-o.dy / s).clamp(0.0, image.height - length);
  return Rect.fromLTWH(left, top, length, length);
}

class _AvatarCropScreen extends StatefulWidget {
  const _AvatarCropScreen({required this.bytes, required this.imageSize});
  final Uint8List bytes;
  final Size imageSize;

  @override
  State<_AvatarCropScreen> createState() => _AvatarCropScreenState();
}

class _AvatarCropScreenState extends State<_AvatarCropScreen> {
  static const _maxZoom = 5.0;

  double _zoom = 1;
  Offset _offset = Offset.zero;
  double? _side;

  // Al empezar un gesto.
  double _startZoom = 1;
  Offset _startOffset = Offset.zero;
  Offset _startFocal = Offset.zero;

  Size get _image => widget.imageSize;

  void _center(double side) {
    final s = coverScale(_image, side);
    _offset = Offset(
      (side - _image.width * s) / 2,
      (side - _image.height * s) / 2,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Ajustar foto'),
        actions: [
          TextButton(
            onPressed: _side == null
                ? null
                : () =>
                      Navigator.of(context)
                          .pop(cropRectFor(_image, _side!, _zoom, _offset)),
            child: const Text('Listo'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final side = math.min(box.maxWidth, box.maxHeight) - 32;
                  if (_side != side) {
                    _side = side;
                    _zoom = 1;
                    _center(side);
                  }
                  final s = coverScale(_image, side) * _zoom;
                  return Center(
                    child: GestureDetector(
                      onScaleStart: (d) {
                        _startZoom = _zoom;
                        _startOffset = _offset;
                        _startFocal = d.localFocalPoint;
                      },
                      onScaleUpdate: (d) => setState(() {
                        final zoom = (_startZoom * d.scale).clamp(
                          1.0,
                          _maxZoom,
                        );
                        // El punto bajo los dedos se queda bajo los dedos.
                        final k = zoom / _startZoom;
                        final moved =
                            d.localFocalPoint -
                            (_startFocal - _startOffset) * k;
                        _zoom = zoom;
                        _offset = clampCropOffset(moved, _image, side, zoom);
                      }),
                      child: SizedBox.square(
                        dimension: side,
                        child: ClipRect(
                          child: Stack(
                            children: [
                              Positioned(
                                left: _offset.dx,
                                top: _offset.dy,
                                width: _image.width * s,
                                height: _image.height * s,
                                child: Image.memory(
                                  widget.bytes,
                                  fit: BoxFit.fill,
                                  gaplessPlayback: true,
                                ),
                              ),
                              const Positioned.fill(
                                child: IgnorePointer(
                                  child: CustomPaint(painter: _CircleMask()),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Text(
                'Mueve la foto con un dedo y agrándala con dos.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Oscurece todo menos el círculo, que es lo que se verá en el perfil.
class _CircleMask extends CustomPainter {
  const _CircleMask();

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final circle = Path()..addOval(Offset.zero & size);
    canvas.drawPath(
      Path.combine(ui.PathOperation.difference, full, circle),
      Paint()..color = Colors.black54,
    );
    canvas.drawOval(
      (Offset.zero & size).deflate(1),
      Paint()
        ..color = Colors.white70
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_CircleMask old) => false;
}
