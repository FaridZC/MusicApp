import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:music_app/features/social/presentation/avatar_crop.dart';

void main() {
  const photo = Size(1200, 800); // foto horizontal
  const side = 300.0;

  test('sin mover, se recorta el centro de la foto', () {
    // La foto cubre el cuadro: 800 px de alto = 300 px en pantalla.
    final s = coverScale(photo, side);
    final centered = Offset((side - photo.width * s) / 2, 0);
    final r = cropRectFor(photo, side, 1, centered);
    expect(r.width, closeTo(800, 0.01));
    expect(r.left, closeTo(200, 0.01));
    expect(r.top, 0);
  });

  test('con zoom se recorta menos, y nunca fuera de la foto', () {
    final r = cropRectFor(photo, side, 2, const Offset(-10000, -10000));
    expect(r.width, closeTo(400, 0.01));
    expect(r.right, lessThanOrEqualTo(photo.width + 0.01));
    expect(r.bottom, lessThanOrEqualTo(photo.height + 0.01));
  });

  test('no deja bordes vacíos al mover', () {
    final o = clampCropOffset(const Offset(50, 50), photo, side, 1);
    expect(o, Offset.zero);
  });

  cropFlow();
}

void cropFlow() {
  testWidgets('ajustar la foto y tocar Listo devuelve el recorte', (
    tester,
  ) async {
    final png = img.encodePng(img.Image(width: 600, height: 400));
    Uint8List? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await cropAvatar(context, png),
            child: const Text('abrir'),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('abrir'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.text('Ajustar foto'), findsOneWidget);
    await tester.drag(find.byType(Image), const Offset(-60, 0));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Listo'));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pumpAndSettle();
    final out = img.decodeJpg(result!)!;
    expect(out.width, 400);
    expect(out.height, 400);
  });
}
