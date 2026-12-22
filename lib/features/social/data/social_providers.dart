import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tv.dart';
import '../../../core/config.dart';
import '../../auth/auth_providers.dart';
import '../../music/data/music_providers.dart';
import '../../music/data/music_source.dart';
import 'social_models.dart';
import 'social_repository.dart';

/// `null` cuando no hay Supabase configurado: la sección Social lo necesita.
final socialRepositoryProvider = Provider<SocialRepository?>((ref) {
  // En la TV no hay Social (ni avisos, ni "Escuchando ahora").
  if (isTv || !AppConfig.hasSupabase) return null;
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

final followsMeProvider = FutureProvider.family<bool, String>(
  (ref, id) => _repo(ref).followsMe(id),
);

final followersProvider = FutureProvider.family<List<Profile>, String>(
  (ref, id) => _repo(ref).followers(id),
);

final followingProvider = FutureProvider.family<List<Profile>, String>(
  (ref, id) => _repo(ref).following(id),
);

final topArtistsProvider =
    FutureProvider.family<List<({String artist, int plays})>, String>(
      (ref, id) => _repo(ref).topArtists(id),
    );

final musicMatchProvider = FutureProvider.family<MusicMatch, String>(
  (ref, id) => _repo(ref).musicMatch(id),
);

final postProvider = FutureProvider.family<Post, String>(
  (ref, id) => _repo(ref).post(id),
);

final likersProvider = FutureProvider.family<List<Profile>, String>(
  (ref, id) => _repo(ref).likers(id),
);

final storyViewersProvider = FutureProvider.autoDispose
    .family<List<StoryViewer>, String>(
      (ref, id) => _repo(ref).storyViewers(id),
    );

final sharedPlaylistTracksProvider = FutureProvider.family<List<Track>, String>(
  (ref, id) => _repo(ref).sharedPlaylistTracks(id),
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

/// Reacciones de un chat: id del mensaje → (usuario → emoji).
final reactionsProvider =
    StreamProvider.family<Map<String, Map<String, String>>, String>(
      (ref, id) => _repo(ref).reactions(id).map((list) {
        final out = <String, Map<String, String>>{};
        for (final r in list) {
          out.putIfAbsent(r.messageId, () => {})[r.userId] = r.emoji;
        }
        return out;
      }),
    );

/// Hasta cuándo leyó la otra persona el chat (para el "Visto").
final otherReadAtProvider = StreamProvider.family<DateTime?, String>(
  (ref, id) => _repo(ref).otherReadAt(id),
);

/// Total de mensajes sin leer (globito en la pestaña Mensajes). Se
/// actualiza cada minuto y al abrir o leer un chat.
final unreadTotalProvider = FutureProvider<int>((ref) async {
  final repo = ref.watch(socialRepositoryProvider);
  if (repo == null) return 0;
  final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  try {
    return await repo.unreadTotal();
  } catch (_) {
    return 0;
  }
});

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
      ..invalidate(followersProvider(id))
      ..invalidate(followingProvider(_r.myId))
      ..invalidate(profileStatsProvider(id))
      ..invalidate(profileStatsProvider(_r.myId))
      ..invalidate(feedProvider)
      ..invalidate(storyFeedProvider);
  }

  Future<void> setLiked(String postId, bool value) async {
    await _r.setLiked(postId, value);
    _ref
      ..invalidate(feedProvider)
      ..invalidate(postProvider(postId))
      ..invalidate(likersProvider(postId))
      ..invalidate(postsByProvider);
  }

  Future<void> addComment(String postId, String body) async {
    await _r.addComment(postId, body);
    _ref
      ..invalidate(commentsProvider(postId))
      ..invalidate(postProvider(postId))
      ..invalidate(feedProvider);
  }

  Future<void> deleteComment(String postId, String commentId) async {
    await _r.deleteComment(commentId);
    _ref
      ..invalidate(commentsProvider(postId))
      ..invalidate(postProvider(postId))
      ..invalidate(feedProvider);
  }

  Future<void> deletePost(String id) async {
    await _r.deletePost(id);
    _ref
      ..invalidate(feedProvider)
      ..invalidate(postsByProvider(_r.myId))
      ..invalidate(profileStatsProvider(_r.myId));
  }

  // ───────── Historias ─────────

  final _seenNow = <String>{};

  /// Marca la historia como vista (una vez por sesión).
  Future<void> markStorySeen(Story story) async {
    if (story.seen || story.author.id == _r.myId || !_seenNow.add(story.id)) {
      return;
    }
    try {
      await _r.markStorySeen(story.id);
    } catch (_) {
      _seenNow.remove(story.id);
    }
  }

  Future<void> deleteStory(String id) async {
    await _r.deleteStory(id);
    _ref.invalidate(storyFeedProvider);
  }

  // ───────── Listas compartidas ─────────

  /// Publica una lista de reproducción (la vuelve pública).
  Future<void> sharePlaylist(String playlistId, {String? caption}) async {
    await _r.makePlaylistPublic(playlistId);
    await _r.createPost(caption: caption, playlistId: playlistId);
    refreshAfterPublishing();
  }

  // ───────── Mensajes ─────────

  /// Envía una canción o publicación a alguien (desde su menú ⋯).
  Future<void> shareWith(String userId, {Track? track, Post? post}) async {
    final conv = await _r.openConversationWith(userId);
    await sendMessage(
      conv,
      kind: post != null ? MessageKind.post : MessageKind.track,
      track: track,
      postId: post?.id,
    );
  }

  Future<void> deleteMessage(Message m) => _r.deleteMessage(m);

  Future<void> react(String conversationId, String messageId, String? emoji) =>
      _r.react(conversationId, messageId, emoji);

  Future<void> markRead(String conversationId) async {
    try {
      await _r.markRead(conversationId);
    } catch (_) {
      return; // Sin la migración nueva no hay "visto".
    }
    _ref
      ..invalidate(unreadTotalProvider)
      ..invalidate(conversationsProvider);
  }

  /// Sube una foto, archivo o nota de voz y la envía.
  Future<void> sendFile(
    String conversationId, {
    required MessageKind kind,
    required Uint8List bytes,
    required String ext,
    String? fileName,
    int? durationMs,
    String? replyToId,
  }) async {
    final path = await _r.uploadChatFile(conversationId, bytes, ext);
    await sendMessage(
      conversationId,
      kind: kind,
      mediaPath: path,
      fileName: fileName,
      fileSize: bytes.length,
      durationMs: durationMs,
      replyToId: replyToId,
    );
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
    MessageKind kind = MessageKind.text,
    String? body,
    Track? track,
    String? mediaPath,
    String? fileName,
    int? fileSize,
    int? durationMs,
    String? postId,
    String? replyToId,
  }) async {
    await _r.sendMessage(
      conversationId,
      kind: track != null && kind == MessageKind.text
          ? MessageKind.track
          : kind,
      body: body,
      track: track,
      mediaPath: mediaPath,
      fileName: fileName,
      fileSize: fileSize,
      durationMs: durationMs,
      postId: postId,
      replyToId: replyToId,
    );
    _ref.invalidate(conversationsProvider);
  }
}

final socialActionsProvider = Provider<SocialActions>(SocialActions.new);
