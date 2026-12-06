import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config.dart';
import '../../auth/auth_providers.dart';
import '../../music/data/music_providers.dart';
import '../../music/data/music_source.dart';
import 'social_models.dart';
import 'social_repository.dart';

/// `null` cuando no hay Supabase configurado: la sección Social lo necesita.
final socialRepositoryProvider = Provider<SocialRepository?>((ref) {
  if (!AppConfig.hasSupabase) return null;
  final user = ref.watch(currentUserProvider);
  if (user == null) return null;
  return SupabaseSocialRepository(ref.watch(supabaseProvider));
});

SocialRepository _repo(Ref ref) => ref.watch(socialRepositoryProvider)!;

final profileProvider = FutureProvider.family<Profile, String>(
  (ref, id) => _repo(ref).profile(id),
);

final myProfileProvider = FutureProvider<Profile>(
  (ref) => ref.watch(profileProvider(_repo(ref).myId).future),
);

final profileStatsProvider = FutureProvider.family<ProfileStats, String>(
  (ref, id) => _repo(ref).stats(id),
);

final isFollowingProvider = FutureProvider.family<bool, String>(
  (ref, id) => _repo(ref).isFollowing(id),
);

final peopleSearchQueryProvider = NotifierProvider<_Query, String>(_Query.new);

class _Query extends Notifier<String> {
  @override
  String build() => '';
  void set(String v) => state = v;
}

final peopleSearchProvider = FutureProvider<List<Profile>>(
  (ref) => _repo(ref).searchProfiles(ref.watch(peopleSearchQueryProvider)),
);

final storyFeedProvider = FutureProvider<List<List<Story>>>(
  (ref) => _repo(ref).storyFeed(),
);

final feedProvider = FutureProvider<List<Post>>((ref) => _repo(ref).feed());

final postsByProvider = FutureProvider.family<List<Post>, String>(
  (ref, id) => _repo(ref).postsBy(id),
);

final commentsProvider = FutureProvider.family<List<Comment>, String>(
  (ref, postId) => _repo(ref).comments(postId),
);

final conversationsProvider = FutureProvider<List<Conversation>>(
  (ref) => _repo(ref).conversations(),
);

final messagesProvider = StreamProvider.family<List<Message>, String>(
  (ref, id) => _repo(ref).messages(id),
);

/// Publicaciones "del sistema": canciones nuevas según los artistas que más
/// escuchas y tus favoritos.
final suggestionsProvider = FutureProvider<List<Suggestion>>((ref) async {
  final source = ref.watch(musicSourceProvider);
  final recent = await ref.watch(recentlyPlayedProvider.future);
  final favorites = await ref.watch(favoritesProvider.future);
  final seeds = pickSuggestionSeeds([...favorites, ...recent]);
  final known = {...recent, ...favorites};
  final result = <Suggestion>[];
  for (final seed in seeds) {
    try {
      final related = await source.related(seed, limit: 6);
      var added = 0;
      for (final t in related) {
        if (!known.add(t)) continue;
        result.add(
          Suggestion(track: t, reason: 'Porque escuchas a ${seed.artist}'),
        );
        if (++added == 3) break;
      }
    } catch (_) {
      // Sin cuota o sin red: el feed sigue funcionando sin sugerencias.
    }
  }
  return result;
});

/// Elige hasta [max] canciones semilla, una por artista, de los artistas
/// que más se repiten.
List<Track> pickSuggestionSeeds(List<Track> listened, {int max = 2}) {
  final counts = <String, int>{};
  final firstByArtist = <String, Track>{};
  for (final t in listened) {
    counts[t.artist] = (counts[t.artist] ?? 0) + 1;
    firstByArtist.putIfAbsent(t.artist, () => t);
  }
  final artists = counts.keys.toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return [for (final a in artists.take(max)) firstByArtist[a]!];
}

/// Acciones que modifican datos y refrescan lo que corresponde.
class SocialActions {
  SocialActions(this._ref);
  final Ref _ref;
  SocialRepository get _r => _ref.read(socialRepositoryProvider)!;

  Future<void> setFollowing(String id, bool value) async {
    await _r.setFollowing(id, value);
    _ref
      ..invalidate(isFollowingProvider(id))
      ..invalidate(profileStatsProvider(id))
      ..invalidate(profileStatsProvider(_r.myId))
      ..invalidate(feedProvider)
      ..invalidate(storyFeedProvider);
  }

  Future<void> setLiked(String postId, bool value) async {
    await _r.setLiked(postId, value);
    _ref.invalidate(feedProvider);
  }

  Future<void> addComment(String postId, String body) async {
    await _r.addComment(postId, body);
    _ref
      ..invalidate(commentsProvider(postId))
      ..invalidate(feedProvider);
  }

  Future<void> deletePost(String id) async {
    await _r.deletePost(id);
    _ref
      ..invalidate(feedProvider)
      ..invalidate(postsByProvider(_r.myId))
      ..invalidate(profileStatsProvider(_r.myId));
  }

  void refreshAfterPublishing() => _ref
    ..invalidate(feedProvider)
    ..invalidate(storyFeedProvider)
    ..invalidate(postsByProvider(_r.myId))
    ..invalidate(profileStatsProvider(_r.myId));

  Future<void> setFavoriteTrack(Track? track) async {
    await _r.setFavoriteTrack(track);
    _ref.invalidate(profileProvider(_r.myId));
  }

  Future<void> updateProfile({
    String? displayName,
    String? bio,
    String? avatarUrl,
  }) async {
    await _r.updateProfile(
      displayName: displayName,
      bio: bio,
      avatarUrl: avatarUrl,
    );
    _ref.invalidate(profileProvider(_r.myId));
  }

  Future<void> sendMessage(
    String conversationId, {
    String? body,
    Track? track,
  }) async {
    await _r.sendMessage(conversationId, body: body, track: track);
    _ref.invalidate(conversationsProvider);
  }
}

final socialActionsProvider = Provider<SocialActions>(SocialActions.new);
