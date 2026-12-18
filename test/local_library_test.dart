import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/features/music/data/library_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final repo = LocalLibraryRepository();
  final a = track('a'), b = track('b');

  test('favoritos', () async {
    await repo.setFavorite(a, true);
    await repo.setFavorite(b, true);
    expect(await repo.favorites(), [b, a]);
    await repo.setFavorite(a, false);
    expect(await repo.isFavorite(a), isFalse);
    expect(await repo.isFavorite(b), isTrue);
  });

  test('listas', () async {
    final p = await repo.createPlaylist('Para estudiar');
    await repo.addToPlaylist(p.id, a);
    await repo.addToPlaylist(p.id, b);
    await repo.addToPlaylist(p.id, a); // sin duplicados
    expect(await repo.playlistTracks(p.id), [a, b]);
    expect((await repo.playlists()).single.trackCount, 2);

    await repo.removeFromPlaylist(p.id, a);
    await repo.renamePlaylist(p.id, 'Noche');
    final lists = await repo.playlists();
    expect(lists.single.name, 'Noche');
    expect(lists.single.trackCount, 1);

    await repo.deletePlaylist(p.id);
    expect(await repo.playlists(), isEmpty);
  });

  test('historial sin repetidos, más reciente primero', () async {
    await repo.recordPlay(a);
    await repo.recordPlay(b);
    await repo.recordPlay(a);
    expect(await repo.recentlyPlayed(), [a, b]);
  });

  test('No me interesa: sale del historial y se puede deshacer', () async {
    await repo.recordPlay(a);
    await repo.recordPlay(b);
    final undo = await repo.markNotInterested(a);
    expect(await repo.recentlyPlayed(), [b]);
    expect(await repo.notInterested(), [a]);

    await repo.undoNotInterested(undo);
    expect(await repo.notInterested(), isEmpty);
    expect(await repo.recentlyPlayed(), [b, a]);
  });
}
