import 'package:flutter_test/flutter_test.dart';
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

  test('los mensajes quedan del más viejo al más nuevo', () {
    final rows = sortByCreatedAt([
      {'id': 'c', 'created_at': '2026-12-14T01:27:40Z'},
      {'id': 'a', 'created_at': '2026-12-14T01:27:01Z'},
      {'id': 'b', 'created_at': '2026-12-14T01:27:20Z'},
    ]);
    expect([for (final r in rows) r['id']], ['a', 'b', 'c']);
  });
}
