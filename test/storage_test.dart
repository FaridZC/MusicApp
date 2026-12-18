import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_app/features/settings/storage_screen.dart';

void main() {
  test('mide descargas, karaoke (modelo y canciones), caché y otros', () async {
    final root = await Directory.systemTemp.createTemp('almacen');
    addTearDown(() => root.delete(recursive: true));
    Future<void> file(String path, int bytes) async {
      final f = File('${root.path}/$path');
      await f.create(recursive: true);
      await f.writeAsBytes(List.filled(bytes, 1));
    }

    await file('support/descargas/a.m4a', 1000);
    await file('support/karaoke/modelo/vocals.onnx', 500);
    await file('support/karaoke/cancion_1/voz.m4a', 200);
    await file('support/karaoke/cancion_1/musica.m4a', 300);
    await file('support/ajustes.json', 50);
    await file('docs/otro.txt', 25);
    await file('cache/img.png', 70);

    final u = measureStorage((
      support: '${root.path}/support',
      documents: '${root.path}/docs',
      cache: '${root.path}/cache',
      downloads: '${root.path}/support/descargas',
      karaoke: '${root.path}/support/karaoke',
      model: '${root.path}/support/karaoke/modelo',
    ));
    expect(u.downloads, 1000);
    expect(u.karaokeModel, 500);
    expect(u.karaokeTracks, {'cancion_1': 500});
    expect(u.karaoke, 1000);
    expect(u.cache, 70);
    expect(u.other, 75);
    expect(u.total, 2145);
  });

  testWidgets('Almacenamiento muestra cada parte con su botón', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storageUsageProvider.overrideWith(
            (ref) async => const StorageUsage(
              downloads: 0,
              karaokeModel: 40 * 1024 * 1024,
              karaokeTracks: {'x': 5 * 1024 * 1024},
              cache: 2 * 1024 * 1024,
              other: 1024 * 1024,
            ),
          ),
        ],
        child: const MaterialApp(home: StorageScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Canciones descargadas'), findsOneWidget);
    // Las listas empiezan cerradas; se abren tocando el título.
    expect(find.text('Modelo de IA'), findsNothing);
    await tester.tap(find.text('Karaoke'));
    await tester.pumpAndSettle();
    expect(find.text('Modelo de IA'), findsOneWidget);
    expect(find.text('Canción ya no descargada'), findsOneWidget);
    expect(find.text('Vaciar'), findsOneWidget);
    expect(find.text('Borrar todo'), findsOneWidget);
    expect(find.text('Borrar todas'), findsNothing);
  });
}
