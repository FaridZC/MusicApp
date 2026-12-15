import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_app/features/settings/update_sheet.dart';
import 'package:music_app/core/updater.dart';
import 'package:music_app/features/social/data/social_repository.dart';

Map<String, dynamic> rel(String tag, {bool apk = true, String body = ''}) => {
  'tag_name': tag,
  'body': body,
  'published_at': '2026-12-14T01:08:24Z',
  'assets': [
    if (apk)
      {
        'name': 'music-app.apk',
        'browser_download_url': 'https://example.com/$tag.apk',
      },
  ],
};

void main() {
  test('elige el build más nuevo que trae APK', () {
    final r = newestRelease([
      rel('build-9'),
      rel('build-31', apk: false),
      rel('build-25'),
      rel('v1.0'),
    ]);
    expect(r?.build, 25);
    expect(r?.apkUrl, 'https://example.com/build-25.apk');
  });

  test('sin versiones con APK no hay actualización', () {
    expect(newestRelease([rel('build-3', apk: false)]), isNull);
    expect(const UpdateCheck(installed: 30).available, isFalse);
  });

  test('las notas quitan lo técnico del commit', () {
    expect(
      releaseNotes(
        'Merge pull request #15 from FaridZC/claude/x\n\n'
        'Arreglos del chat y la cola\n'
        '- Orden de mensajes\n'
        'Co-Authored-By: Claude <noreply@anthropic.com>\n'
        'Claude-Session: https://claude.ai/code/session',
      ),
      ['Arreglos del chat y la cola', 'Orden de mensajes'],
    );
  });

  test('junta todas las versiones que faltan, la más nueva primero', () {
    final list = newerReleases([
      rel('build-33', body: 'Notificaciones'),
      rel('build-36', body: 'Nueva interfaz'),
      rel('build-29'),
      rel('build-35', body: 'Tema de cristal'),
      rel('build-34', apk: false),
    ], 33);
    expect([for (final r in list) r.build], [36, 35]);
    expect(list.last.notes, ['Tema de cristal']);
  });

  test('las notas se agrupan por tipo de cambio', () {
    final r = newestRelease([
      rel(
        'build-40',
        body:
            '- Corrección: el reproductor ya no se traba\n'
            '- Nuevo: letras sincronizadas\n'
            '- Mejora: Cristal más fluido\n'
            '- Nueva función: álbumes\n'
            'Otra cosa',
      ),
    ])!;
    final notes = r.groupedNotes;
    expect(
      [for (final n in notes) n.kind],
      [
        NoteKind.feature,
        NoteKind.feature,
        NoteKind.improvement,
        NoteKind.fix,
        NoteKind.other,
      ],
    );
    expect(notes.first.text, 'letras sincronizadas');
    expect(notes[1].text, 'álbumes');
  });

  testWidgets('la ventana muestra los cambios de cada versión que falta', (
    tester,
  ) async {
    final missed = newerReleases([
      rel('build-36', body: '- Nuevo: nueva interfaz\n- Corrección: chat'),
      rel('build-35', body: 'Tema de cristal'),
    ], 33);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => checkForUpdates(
                context,
                known: UpdateCheck(
                  installed: 33,
                  release: missed.first,
                  missed: missed,
                ),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Actualización disponible'), findsOneWidget);
    expect(find.text('Versión 36 disponible'), findsOneWidget);
    expect(find.text('Versión 36'), findsOneWidget);
    expect(find.text('Versión 35'), findsOneWidget);
    expect(find.text('Nuevas funciones'), findsOneWidget);
    expect(find.text('Correcciones'), findsOneWidget);
    expect(find.text('• Tema de cristal'), findsOneWidget);

    await tester.tap(find.text('Más tarde'));
    await tester.pumpAndSettle();
    expect(find.text('Actualización disponible'), findsNothing);
  });

  test('los mensajes quedan del más viejo al más nuevo', () {
    final rows = sortByCreatedAt([
      {'id': 'c', 'created_at': '2026-12-14T01:27:40Z'},
      {'id': 'a', 'created_at': '2026-12-14T01:27:01Z'},
      {'id': 'b', 'created_at': '2026-12-14T01:27:20Z'},
    ]);
    expect([for (final r in rows) r['id']], ['a', 'b', 'c']);
  });
}
