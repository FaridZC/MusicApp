import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../music/data/library_repository.dart';
import '../../music/data/music_source.dart';
import 'social_models.dart';

abstract class SocialRepository {
  String get myId;

  // Perfiles y seguidores
  Future<Profile> profile(String id);
  Future<ProfileStats> stats(String id);
  Future<List<Profile>> searchProfiles(String query);
  Future<void> updateProfile({
    String? displayName,
    String? bio,
    String? avatarUrl,
  });
  Future<void> setFavoriteTrack(Track? track);
  Future<bool> isFollowing(String id);
  Future<void> setFollowing(String id, bool value);

  // Historias y publicaciones
  /// Historias vigentes tuyas y de quienes sigues, agrupadas por autor.
  Future<List<List<Story>>> storyFeed();
  Future<void> createStory({
    Uint8List? image,
    String? imageExt,
    String? backgroundColor,
    String? text,
    Track? track,
  });
  Future<List<Post>> feed();
  Future<List<Post>> postsBy(String authorId);
  Future<void> createPost({
    Uint8List? image,
    String? imageExt,
    String? caption,
    Track? track,
  });
  Future<void> deletePost(String id);
  Future<void> setLiked(String postId, bool value);
  Future<List<Comment>> comments(String postId);
  Future<void> addComment(String postId, String body);

  // Mensajes
  Future<List<Conversation>> conversations();
  Future<String> openConversationWith(String userId);
  Stream<List<Message>> messages(String conversationId);
  Future<void> sendMessage(String conversationId, {String? body, Track? track});

  Future<String> uploadImage(Uint8List bytes, String ext);
}

class SupabaseSocialRepository implements SocialRepository {
  SupabaseSocialRepository(this._db);
  final SupabaseClient _db;

  static const _profileCols = 'id, username, display_name, avatar_url, bio';
  static const _authorEmbed = 'author:profiles!author_id($_profileCols)';
  static const _trackEmbed = 'track:tracks($trackColumns)';
  final _trackCache = <String, Track>{};

  @override
  String get myId => _db.auth.currentUser!.id;

  Track? _track(dynamic j) =>
      j == null ? null : Track.fromJson(j as Map<String, dynamic>);

  // ───────── Perfiles ─────────

  @override
  Future<Profile> profile(String id) async {
    final row = await _db
        .from('profiles')
        .select('$_profileCols, favorite:tracks($trackColumns)')
        .eq('id', id)
        .single();
    return Profile.fromJson(row);
  }

  @override
  Future<ProfileStats> stats(String id) async {
    final results = await Future.wait([
      _db.from('posts').count(CountOption.exact).eq('author_id', id),
      _db.from('follows').count(CountOption.exact).eq('following_id', id),
      _db.from('follows').count(CountOption.exact).eq('follower_id', id),
    ]);
    return ProfileStats(
      posts: results[0],
      followers: results[1],
      following: results[2],
    );
  }

  @override
  Future<List<Profile>> searchProfiles(String query) async {
    final q = query.trim().replaceAll(RegExp(r'[%,()]'), '');
    if (q.isEmpty) return [];
    final rows = await _db
        .from('profiles')
        .select(_profileCols)
        .or('username.ilike.%$q%,display_name.ilike.%$q%')
        .neq('id', myId)
        .limit(30);
    return [for (final r in rows) Profile.fromJson(r)];
  }

  @override
  Future<void> updateProfile({
    String? displayName,
    String? bio,
    String? avatarUrl,
  }) => _db
      .from('profiles')
      .update({
        'display_name': ?displayName,
        'bio': ?bio,
        'avatar_url': ?avatarUrl,
      })
      .eq('id', myId);

  @override
  Future<void> setFavoriteTrack(Track? track) async {
    final id = track == null ? null : await upsertTrackId(_db, track);
    await _db.from('profiles').update({'favorite_track_id': id}).eq('id', myId);
  }

  @override
  Future<bool> isFollowing(String id) async {
    final row = await _db
        .from('follows')
        .select('following_id')
        .eq('follower_id', myId)
        .eq('following_id', id)
        .maybeSingle();
    return row != null;
  }

  @override
  Future<void> setFollowing(String id, bool value) async {
    if (value) {
      await _db.from('follows').upsert({
        'follower_id': myId,
        'following_id': id,
      });
    } else {
      await _db
          .from('follows')
          .delete()
          .eq('follower_id', myId)
          .eq('following_id', id);
    }
  }

  Future<List<String>> _followingIds() async {
    final rows = await _db
        .from('follows')
        .select('following_id')
        .eq('follower_id', myId);
    return [for (final r in rows) r['following_id'] as String];
  }

  // ───────── Historias ─────────

  @override
  Future<List<List<Story>>> storyFeed() async {
    final ids = [myId, ...await _followingIds()];
    final rows = await _db
        .from('stories')
        .select(
          'id, media_url, background_color, text, created_at, $_authorEmbed, $_trackEmbed',
        )
        .inFilter('author_id', ids)
        .gt('expires_at', DateTime.now().toUtc().toIso8601String())
        .order('created_at');
    final byAuthor = <String, List<Story>>{};
    for (final r in rows) {
      final author = Profile.fromJson(r['author'] as Map<String, dynamic>);
      byAuthor
          .putIfAbsent(author.id, () => [])
          .add(
            Story(
              id: r['id'] as String,
              author: author,
              createdAt: DateTime.parse(r['created_at'] as String),
              mediaUrl: r['media_url'] as String?,
              backgroundColor: r['background_color'] as String?,
              text: r['text'] as String?,
              track: _track(r['track']),
            ),
          );
    }
    // Las tuyas primero; luego las más recientes.
    final groups = byAuthor.values.toList()
      ..sort((a, b) {
        if (a.first.author.id == myId) return -1;
        if (b.first.author.id == myId) return 1;
        return b.last.createdAt.compareTo(a.last.createdAt);
      });
    return groups;
  }

  @override
  Future<void> createStory({
    Uint8List? image,
    String? imageExt,
    String? backgroundColor,
    String? text,
    Track? track,
  }) async {
    await _db.from('stories').insert({
      'author_id': myId,
      'media_url': image == null
          ? null
          : await uploadImage(image, imageExt ?? 'jpg'),
      'background_color': backgroundColor,
      'text': text,
      'track_id': track == null ? null : await upsertTrackId(_db, track),
    });
  }

  // ───────── Publicaciones ─────────

  Future<List<Post>> _posts(
    PostgrestFilterBuilder<List<Map<String, dynamic>>> q,
  ) async {
    final rows = await q.order('created_at', ascending: false).limit(50);
    final ids = [for (final r in rows) r['id'] as String];
    final liked = ids.isEmpty
        ? <String>{}
        : {
            for (final r
                in await _db
                    .from('post_likes')
                    .select('post_id')
                    .eq('user_id', myId)
                    .inFilter('post_id', ids))
              r['post_id'] as String,
          };
    int count(dynamic agg) =>
        (agg is List && agg.isNotEmpty) ? (agg.first['count'] as int) : 0;
    return [
      for (final r in rows)
        Post(
          id: r['id'] as String,
          author: Profile.fromJson(r['author'] as Map<String, dynamic>),
          createdAt: DateTime.parse(r['created_at'] as String),
          track: _track(r['track']),
          mediaUrl: r['media_url'] as String?,
          caption: r['caption'] as String?,
          likeCount: count(r['post_likes']),
          commentCount: count(r['post_comments']),
          likedByMe: liked.contains(r['id']),
        ),
    ];
  }

  static const _postCols =
      'id, media_url, caption, created_at, $_authorEmbed, '
      '$_trackEmbed, post_likes(count), post_comments(count)';

  @override
  Future<List<Post>> feed() async {
    final ids = [myId, ...await _followingIds()];
    return _posts(
      _db.from('posts').select(_postCols).inFilter('author_id', ids),
    );
  }

  @override
  Future<List<Post>> postsBy(String authorId) =>
      _posts(_db.from('posts').select(_postCols).eq('author_id', authorId));

  @override
  Future<void> createPost({
    Uint8List? image,
    String? imageExt,
    String? caption,
    Track? track,
  }) async {
    await _db.from('posts').insert({
      'author_id': myId,
      'media_url': image == null
          ? null
          : await uploadImage(image, imageExt ?? 'jpg'),
      'caption': caption,
      'track_id': track == null ? null : await upsertTrackId(_db, track),
    });
  }

  @override
  Future<void> deletePost(String id) => _db.from('posts').delete().eq('id', id);

  @override
  Future<void> setLiked(String postId, bool value) async {
    if (value) {
      await _db.from('post_likes').upsert({'post_id': postId, 'user_id': myId});
    } else {
      await _db
          .from('post_likes')
          .delete()
          .eq('post_id', postId)
          .eq('user_id', myId);
    }
  }

  @override
  Future<List<Comment>> comments(String postId) async {
    final rows = await _db
        .from('post_comments')
        .select('id, body, created_at, $_authorEmbed')
        .eq('post_id', postId)
        .order('created_at');
    return [
      for (final r in rows)
        Comment(
          id: r['id'] as String,
          author: Profile.fromJson(r['author'] as Map<String, dynamic>),
          body: r['body'] as String,
          createdAt: DateTime.parse(r['created_at'] as String),
        ),
    ];
  }

  @override
  Future<void> addComment(String postId, String body) => _db
      .from('post_comments')
      .insert({'post_id': postId, 'author_id': myId, 'body': body});

  // ───────── Mensajes ─────────

  @override
  Future<List<Conversation>> conversations() async {
    final rows = await _db
        .from('conversations')
        .select(
          'id, last_message_at, '
          'conversation_members(user_id, profiles($_profileCols)), '
          'messages(body, track_id, created_at)',
        )
        .order('last_message_at', ascending: false)
        .order('created_at', referencedTable: 'messages', ascending: false)
        .limit(1, referencedTable: 'messages');
    return [
      for (final r in rows)
        if ((r['conversation_members'] as List)
                .cast<Map<String, dynamic>>()
                .where((m) => m['user_id'] != myId)
                .firstOrNull
            case final other?)
          Conversation(
            id: r['id'] as String,
            other: Profile.fromJson(other['profiles'] as Map<String, dynamic>),
            lastMessageAt: DateTime.parse(r['last_message_at'] as String),
            lastMessage: switch ((r['messages'] as List).firstOrNull) {
              {'body': final String b} => b,
              {'track_id': final String _} => '🎵 Canción',
              _ => null,
            },
          ),
    ];
  }

  @override
  Future<String> openConversationWith(String userId) async => await _db
      .rpc<String>('open_direct_conversation', params: {'other': userId});

  @override
  Stream<List<Message>> messages(String conversationId) => _db
      .from('messages')
      .stream(primaryKey: ['id'])
      .eq('conversation_id', conversationId)
      .order('created_at')
      .asyncMap((rows) async {
        final missing = {
          for (final r in rows)
            if (r['track_id'] case final String id
                when !_trackCache.containsKey(id))
              id,
        };
        if (missing.isNotEmpty) {
          final tracks = await _db
              .from('tracks')
              .select('id, $trackColumns')
              .inFilter('id', missing.toList());
          for (final t in tracks) {
            _trackCache[t['id'] as String] = Track.fromJson(t);
          }
        }
        return [
          for (final r in rows)
            Message(
              id: r['id'] as String,
              senderId: r['sender_id'] as String,
              createdAt: DateTime.parse(r['created_at'] as String),
              body: r['body'] as String?,
              track: _trackCache[r['track_id']],
            ),
        ];
      });

  @override
  Future<void> sendMessage(
    String conversationId, {
    String? body,
    Track? track,
  }) async {
    await _db.from('messages').insert({
      'conversation_id': conversationId,
      'sender_id': myId,
      'body': body,
      'track_id': track == null ? null : await upsertTrackId(_db, track),
    });
  }

  @override
  Future<String> uploadImage(Uint8List bytes, String ext) async {
    final clean = ext.toLowerCase().replaceAll('.', '');
    final path = '$myId/${DateTime.now().microsecondsSinceEpoch}.$clean';
    await _db.storage
        .from('media')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: 'image/${clean == 'jpg' ? 'jpeg' : clean}',
          ),
        );
    return _db.storage.from('media').getPublicUrl(path);
  }
}
