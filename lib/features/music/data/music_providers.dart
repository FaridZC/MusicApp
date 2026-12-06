import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config.dart';
import 'music_source.dart';
import 'youtube_music_source.dart';

/// Fuente de música activa. Para cambiar de fuente basta con devolver otra
/// implementación de [MusicSource] aquí.
final musicSourceProvider = Provider<MusicSource>((ref) {
  return YoutubeMusicSource(apiKey: AppConfig.youtubeApiKey);
});

final topTracksProvider = FutureProvider<List<Track>>((ref) {
  return ref
      .watch(musicSourceProvider)
      .topTracks(region: AppConfig.defaultRegion);
});

final searchQueryProvider = NotifierProvider<SearchQuery, String>(
  SearchQuery.new,
);

class SearchQuery extends Notifier<String> {
  @override
  String build() => '';
  void set(String value) => state = value;
}

final searchResultsProvider = FutureProvider<List<Track>>((ref) {
  final query = ref.watch(searchQueryProvider);
  return ref.watch(musicSourceProvider).search(query);
});

/// Canción que está sonando ahora (el reproductor completo llega en el paso 3).
final nowPlayingProvider = NotifierProvider<NowPlaying, Track?>(
  NowPlaying.new,
);

class NowPlaying extends Notifier<Track?> {
  @override
  Track? build() => null;
  void play(Track track) => state = track;
}
