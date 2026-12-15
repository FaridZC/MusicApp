import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:music_app/features/music/data/music_source.dart';
import 'package:music_app/features/music/player/playback_engine.dart';

Track track(String id, {String artist = 'Artista'}) => Track(
  source: 'fake',
  sourceId: id,
  title: 'Canción $id',
  artist: artist,
  duration: const Duration(minutes: 3),
);

class FakeEngine implements PlaybackEngine, RemoteControls {
  final skipsCtrl = StreamController<int>.broadcast(sync: true);
  @override
  Stream<int> get remoteSkips => skipsCtrl.stream;

  final favoriteCtrl = StreamController<void>.broadcast(sync: true);
  @override
  Stream<void> get remoteFavorite => favoriteCtrl.stream;

  /// Último estado del corazón pedido para la notificación.
  bool? shownFavorite;
  @override
  void showFavorite(bool value) => shownFavorite = value;

  @override
  bool get showsVideo => false;

  @override
  final ValueNotifier<String?> problem = ValueNotifier(null);

  final statusCtrl = StreamController<EngineStatus>.broadcast(sync: true);
  final positionCtrl = StreamController<Duration>.broadcast(sync: true);
  final loaded = <Track>[];
  final seeks = <Duration>[];
  int pauses = 0;
  int plays = 0;

  @override
  Stream<EngineStatus> get status => statusCtrl.stream;
  @override
  Stream<Duration> get position => positionCtrl.stream;
  @override
  Stream<Duration> get duration => const Stream.empty();

  @override
  Future<void> load(Track track, {bool autoplay = true, Duration? at}) async {
    loaded.add(track);
    scheduleMicrotask(() => statusCtrl.add(EngineStatus.playing));
  }

  @override
  Future<void> play() async {
    plays++;
    statusCtrl.add(EngineStatus.playing);
  }

  @override
  Future<void> pause() async {
    pauses++;
    statusCtrl.add(EngineStatus.paused);
  }

  @override
  Future<void> seek(Duration position) async => seeks.add(position);

  int closes = 0;
  @override
  Future<void> close() async {
    closes++;
    statusCtrl.add(EngineStatus.idle);
  }

  @override
  Widget buildView(BuildContext context) =>
      const ColoredBox(color: Colors.black);

  @override
  void dispose() {}
}

class FakeSource implements MusicSource {
  FakeSource({this.top = const [], this.relatedTracks = const []});
  final List<Track> top;
  final List<Track> relatedTracks;

  @override
  String get id => 'fake';
  @override
  MusicSourceCapabilities get capabilities => const MusicSourceCapabilities(
    backgroundPlayback: true,
    offlineDownloads: false,
    requiresVisiblePlayer: false,
  );
  @override
  Future<List<Track>> search(String query, {int limit = 20}) async => top;
  @override
  Future<List<Track>> topTracks({
    required String region,
    int limit = 25,
  }) async => top;
  @override
  Future<List<Track>> related(Track track, {int limit = 20}) async =>
      relatedTracks;
}

/// Fuente con álbumes (como YouTube Music en Android).
class FakeAlbumSource extends FakeSource implements AlbumCatalog {
  FakeAlbumSource({super.top, required this.album, required this.albumSongs});
  final Album album;
  final List<Track> albumSongs;

  @override
  bool get supportsAlbums => true;
  @override
  Future<List<Album>> searchAlbums(String query, {int limit = 8}) async => [
    album,
  ];
  @override
  Future<List<Album>> artistAlbums(String artistId) async => [album];
  @override
  Future<List<Track>> albumTracks(Album album) async => albumSongs;
  @override
  Future<Album?> albumOf(Track track) async =>
      albumSongs.contains(track) ? album : null;
}
