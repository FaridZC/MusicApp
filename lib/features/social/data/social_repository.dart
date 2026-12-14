import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../music/data/library_repository.dart';
import '../../music/data/music_source.dart';
import 'social_models.dart';

/// Quien vio una historia.
typedef StoryViewer = ({Profile profile, DateTime at});

/// Una reacción a un mensaje.
typedef Reaction = ({String messageId, String userId, String emoji});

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

  /// Si [id] te sigue a ti.
  Future<bool> followsMe(String id);
  Future<void> setFollowing(String id, bool value);
  Future<List<Profile>> followers(String id);
  Future<List<Profile>> following(String id);

  /// Crea tu perfil si falta y anota que estás activo.
  Future<void> ensureProfile();

  /// Anota "visto por última vez" (para "Activo hace X min" en el chat).
  Future<void> touchLastSeen();

  /// "Escuchando ahora": la canción que suena (null = nada o pausada).
  Future<void> setNowPlaying(Track? track);

  /// Lo que escucha [userId] ahora mismo, o null.
  Future<Track?> nowPlaying(String userId);

  // ── Notificaciones ──

  /// Guarda el código de Firebase de este celular (para los avisos push).
  Future<void> savePushToken(String token);
  Future<void> deletePushToken(String token);

  /// La Actividad (sin los avisos de chat), lo más nuevo primero.
  Future<List<AppNotification>> notifications();
  Future<int> unreadNotifications();
  Future<void> markNotificationsRead();

  Future<Map<String, bool>> pushPrefs();
  Future<void> setPushPref(String kind, bool on);

  /// Chat silenciado: no llegan avisos de ese chat.
  Future<bool> isChatMuted(String conversationId);
  Future<void> setChatMuted(String conversationId, bool muted);
  Future<Map<String, dynamic>> loadSettings();
  Future<void> saveSettings(Map<String, dynamic> settings);

  // Perfil musical
  Future<List<({String artist, int plays})>> topArtists(String id);
  Future<MusicMatch> musicMatch(String otherId);

  // Historias y publicaciones
  /// Historias vigentes tuyas y de quienes sigues, agrupadas por autor.
  Future<List<List<Story>>> storyFeed();
  Future<void> createStory({
    Uint8List? image,
    String? imageExt,
    String? backgroundColor,
    String? text,
    Track? track,
    List<StoryLayer> overlays = const [],
  });
  Future<void> markStorySeen(String storyId);
  Future<List<StoryViewer>> storyViewers(String storyId);
  Future<void> deleteStory(String storyId);

  Future<List<Post>> feed();
  Future<List<Post>> postsBy(String authorId);
  Future<Post> post(String id);
  Future<void> createPost({
    Uint8List? image,
    String? imageExt,
    String? caption,
    Track? track,
    List<StoryLayer> overlays = const [],
    String? playlistId,
  });
  Future<void> deletePost(String id);
  Future<void> setLiked(String postId, bool value);
  Future<List<Profile>> likers(String postId);
  Future<List<Comment>> comments(String postId);
  Future<void> addComment(String postId, String body);
  Future<void> deleteComment(String id);

  /// Canciones de una lista pública (compartida en una publicación).
  Future<List<Track>> sharedPlaylistTracks(String playlistId);
  Future<void> makePlaylistPublic(String playlistId);

  // Mensajes
  Future<List<Conversation>> conversations();
  Future<int> unreadTotal();
  Future<String> openConversationWith(String userId);
  Stream<List<Message>> messages(String conversationId);
  Stream<List<Reaction>> reactions(String conversationId);

  /// Hasta cuándo leyó la otra persona (para el "Visto").
  Stream<DateTime?> otherReadAt(String conversationId);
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
  });
  Future<void> deleteMessage(Message message);
  Future<void> react(String conversationId, String messageId, String? emoji);
  Future<void> markRead(String conversationId);

  /// Sube un archivo al bucket privado del chat y devuelve su ruta.
  Future<String> uploadChatFile(
    String conversationId,
    Uint8List bytes,
    String ext, {
    String? contentType,
  });

  /// Enlace temporal para ver o descargar un archivo del chat.
  Future<String> chatFileUrl(String path);

  Future<String> uploadImage(Uint8List bytes, String ext, {String prefix});

  /// Borra tus archivos vencidos: los del chat de más de 30 días y las fotos
  /// de historias que ya expiraron. Ahorra espacio en el plan gratis.
  Future<void> cleanupOldFiles();
}

class SupabaseSocialRepository implements SocialRepository {
  SupabaseSocialRepository(this._db);
  final SupabaseClient _db;

  static const _profileCols =
      'id, username, display_name, avatar_url, bio, last_seen_at';
  static const _authorEmbed = 'author:profiles!author_id($_profileCols)';
  static const _trackEmbed = 'track:tracks($trackColumns)';
  final _trackCache = <String, Track>{};
  final _postCache = <String, Post>{};
  final _urlCache = <String, (DateTime, String)>{};

  @override
  String get myId => _db.auth.currentUser!.id;

  Track? _track(dynamic j) =>
      j == null ? null : Track.fromJson(j as Map<String, dynamic>);

  // ───────── Perfiles ─────────

  @override
  Future<Profile> profile(String id) async {
    // Entre perfiles y canciones hay dos relaciones (la "canción del
    // momento" y la tabla de favoritos): hay que decir cuál usar o Supabase
    // responde con el error PGRST201.
    final row = await _db
        .from('profiles')
        .select(
          '$_profileCols, '
          'favorite:tracks!profiles_favorite_track_id_fkey($trackColumns)',
        )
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
    final q = cleanPeopleQuery(query);
    if (q.isEmpty) return [];
    final rows = await _db
        .from('profiles')
        .select(_profileCols)
        .or('username.ilike.%$q%,display_name.ilike.%$q%')
        .neq('id', myId)
        .limit(30);
    return sortPeopleResults([for (final r in rows) Profile.fromJson(r)], q);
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
  Future<bool> followsMe(String id) async {
    final row = await _db
        .from('follows')
        .select('follower_id')
        .eq('follower_id', id)
        .eq('following_id', myId)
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

  @override
  Future<List<Profile>> followers(String id) async {
    final rows = await _db
        .from('follows')
        .select('p:profiles!follower_id($_profileCols)')
        .eq('following_id', id)
        .order('created_at', ascending: false);
    return [for (final r in rows) Profile.fromJson(r['p'])];
  }

  @override
  Future<List<Profile>> following(String id) async {
    final rows = await _db
        .from('follows')
        .select('p:profiles!following_id($_profileCols)')
        .eq('follower_id', id)
        .order('created_at', ascending: false);
    return [for (final r in rows) Profile.fromJson(r['p'])];
  }

  Future<List<String>> _followingIds() async {
    final rows = await _db
        .from('follows')
        .select('following_id')
        .eq('follower_id', myId);
    return [for (final r in rows) r['following_id'] as String];
  }

  @override
  Future<void> ensureProfile() async {
    await _db.rpc<void>('ensure_my_profile');
    await touchLastSeen();
  }

  @override
  Future<void> setNowPlaying(Track? track) async {
    try {
      await _db
          .from('profiles')
          .update({
            'now_playing': track?.toJson(),
            'now_playing_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', myId);
    } catch (_) {
      // Si falta la migración now_playing, la app sigue igual.
    }
  }

  @override
  Future<Track?> nowPlaying(String userId) async {
    try {
      final row = await _db
          .from('profiles')
          .select('now_playing, now_playing_at')
          .eq('id', userId)
          .maybeSingle();
      return nowPlayingFrom(row, DateTime.now());
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> savePushToken(String token) => _db.from('push_tokens').upsert({
    'token': token,
    'user_id': myId,
    'updated_at': DateTime.now().toUtc().toIso8601String(),
  });

  @override
  Future<void> deletePushToken(String token) =>
      _db.from('push_tokens').delete().eq('token', token);

  static const _activityKinds = ['follow', 'like', 'comment'];

  @override
  Future<List<AppNotification>> notifications() async {
    final rows = await _db
        .from('notifications')
        .select(
          'id, kind, post_id, conversation_id, body, created_at, read_at, '
          'actor:profiles!actor_id($_profileCols)',
        )
        .eq('user_id', myId)
        .inFilter('kind', _activityKinds)
        .order('created_at', ascending: false)
        .limit(60);
    return [for (final r in rows) AppNotification.fromJson(r)];
  }

  @override
  Future<int> unreadNotifications() => _db
      .from('notifications')
      .count(CountOption.exact)
      .eq('user_id', myId)
      .inFilter('kind', _activityKinds)
      .isFilter('read_at', null);

  @override
  Future<void> markNotificationsRead() async {
    await _db
        .from('notifications')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('user_id', myId)
        .isFilter('read_at', null);
    // De paso, borra avisos viejos (de chat a los 7 días).
    await _db.rpc<void>('cleanup_notifications').catchError((Object _) {});
  }

  @override
  Future<Map<String, bool>> pushPrefs() async {
    final row = await _db
        .from('profiles')
        .select('push_prefs')
        .eq('id', myId)
        .single();
    final prefs = (row['push_prefs'] as Map?) ?? const {};
    return {for (final k in pushKinds.keys) k: prefs[k] != false};
  }

  @override
  Future<void> setPushPref(String kind, bool on) async {
    final prefs = {...await pushPrefs(), kind: on};
    await _db.from('profiles').update({'push_prefs': prefs}).eq('id', myId);
  }

  @override
  Future<bool> isChatMuted(String conversationId) async {
    final row = await _db
        .from('conversation_members')
        .select('muted')
        .eq('conversation_id', conversationId)
        .eq('user_id', myId)
        .maybeSingle();
    return row?['muted'] == true;
  }

  @override
  Future<void> setChatMuted(String conversationId, bool muted) => _db
      .from('conversation_members')
      .update({'muted': muted})
      .eq('conversation_id', conversationId)
      .eq('user_id', myId);

  @override
  Future<void> touchLastSeen() => _db
      .from('profiles')
      .update({'last_seen_at': DateTime.now().toUtc().toIso8601String()})
      .eq('id', myId);

  @override
  Future<Map<String, dynamic>> loadSettings() async {
    final row = await _db
        .from('profiles')
        .select('settings')
        .eq('id', myId)
        .maybeSingle();
    final s = row?['settings'];
    return s is Map ? s.cast<String, dynamic>() : {};
  }

  @override
  Future<void> saveSettings(Map<String, dynamic> settings) =>
      _db.from('profiles').update({'settings': settings}).eq('id', myId);

  @override
  Future<List<({String artist, int plays})>> topArtists(String id) async {
    final rows = await _db.rpc<List<dynamic>>(
      'top_artists',
      params: {'uid': id},
    );
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        (artist: r['artist'] as String, plays: (r['plays'] as num).toInt()),
    ];
  }

  @override
  Future<MusicMatch> musicMatch(String otherId) async {
    final j = await _db.rpc<Map<String, dynamic>>(
      'music_match',
      params: {'other': otherId},
    );
    return MusicMatch(
      percent: (j['percent'] as num?)?.toInt() ?? 0,
      artists: [for (final a in j['artists'] as List? ?? []) '$a'],
      tracks: [
        for (final t in j['tracks'] as List? ?? [])
          Track.fromJson((t as Map).cast<String, dynamic>()),
      ],
    );
  }

  // ───────── Historias ─────────

  @override
  Future<List<List<Story>>> storyFeed() async {
    final ids = [myId, ...await _followingIds()];
    final rows = await _db
        .from('stories')
        .select(
          'id, media_url, background_color, text, overlays, created_at, '
          '$_authorEmbed, $_trackEmbed',
        )
        .inFilter('author_id', ids)
        .gt('expires_at', DateTime.now().toUtc().toIso8601String())
        .order('created_at');
    final storyIds = [for (final r in rows) r['id'] as String];
    final seen = storyIds.isEmpty
        ? <String>{}
        : {
            for (final r
                in await _db
                    .from('story_views')
                    .select('story_id')
                    .eq('viewer_id', myId)
                    .inFilter('story_id', storyIds))
              r['story_id'] as String,
          };
    final byAuthor = <String, List<Story>>{};
    for (final r in rows) {
      final author = Profile.fromJson(r['author'] as Map<String, dynamic>);
      final id = r['id'] as String;
      byAuthor
          .putIfAbsent(author.id, () => [])
          .add(
            Story(
              id: id,
              author: author,
              createdAt: DateTime.parse(r['created_at'] as String),
              mediaUrl: r['media_url'] as String?,
              backgroundColor: r['background_color'] as String?,
              text: r['text'] as String?,
              track: _track(r['track']),
              overlays: StoryLayer.listFrom(r['overlays']),
              seen: author.id == myId || seen.contains(id),
            ),
          );
    }
    return sortStoryGroups(byAuthor.values.toList(), myId);
  }

  @override
  Future<void> createStory({
    Uint8List? image,
    String? imageExt,
    String? backgroundColor,
    String? text,
    Track? track,
    List<StoryLayer> overlays = const [],
  }) async {
    await _db.from('stories').insert({
      'author_id': myId,
      'media_url': image == null
          ? null
          : await uploadImage(image, imageExt ?? 'jpg', prefix: 'story_'),
      'background_color': backgroundColor,
      'text': text,
      'track_id': track == null ? null : await upsertTrackId(_db, track),
      'overlays': overlays.isEmpty
          ? null
          : [for (final o in overlays) o.toJson()],
    });
  }

  @override
  Future<void> markStorySeen(String storyId) =>
      _db.from('story_views').upsert({'story_id': storyId, 'viewer_id': myId});

  @override
  Future<List<StoryViewer>> storyViewers(String storyId) async {
    final rows = await _db
        .from('story_views')
        .select('viewed_at, p:profiles!viewer_id($_profileCols)')
        .eq('story_id', storyId)
        .neq('viewer_id', myId)
        .order('viewed_at', ascending: false);
    return [
      for (final r in rows)
        (
          profile: Profile.fromJson(r['p']),
          at: DateTime.parse(r['viewed_at'] as String),
        ),
    ];
  }

  @override
  Future<void> deleteStory(String storyId) async {
    final row = await _db
        .from('stories')
        .select('media_url')
        .eq('id', storyId)
        .maybeSingle();
    await _db.from('stories').delete().eq('id', storyId);
    final path = mediaPathFromUrl(row?['media_url'] as String?);
    if (path != null) {
      try {
        await _db.storage.from('media').remove([path]);
      } catch (_) {
        // La historia ya no se ve; el archivo se borrará en la limpieza.
      }
    }
  }

  // ───────── Publicaciones ─────────

  Future<List<Post>> _posts(
    PostgrestTransformBuilder<List<Map<String, dynamic>>> q,
  ) async {
    final rows = await q;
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
    final posts = [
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
          overlays: StoryLayer.listFrom(r['overlays']),
          playlist: switch (r['playlist']) {
            {'id': final String id, 'name': final String name} =>
              SharedPlaylist(id: id, name: name),
            _ => null,
          },
        ),
    ];
    for (final p in posts) {
      _postCache[p.id] = p;
    }
    return posts;
  }

  static const _postCols =
      'id, media_url, caption, overlays, created_at, $_authorEmbed, '
      '$_trackEmbed, playlist:playlists(id, name), '
      'post_likes(count), post_comments(count)';

  @override
  Future<List<Post>> feed() async {
    final ids = [myId, ...await _followingIds()];
    return _posts(
      _db
          .from('posts')
          .select(_postCols)
          .inFilter('author_id', ids)
          .order('created_at', ascending: false)
          .limit(50),
    );
  }

  @override
  Future<List<Post>> postsBy(String authorId) => _posts(
    _db
        .from('posts')
        .select(_postCols)
        .eq('author_id', authorId)
        .order('created_at', ascending: false)
        .limit(50),
  );

  @override
  Future<Post> post(String id) async {
    final list = await _posts(
      _db.from('posts').select(_postCols).eq('id', id).limit(1),
    );
    if (list.isEmpty) throw Exception('La publicación ya no existe');
    return list.first;
  }

  @override
  Future<void> createPost({
    Uint8List? image,
    String? imageExt,
    String? caption,
    Track? track,
    List<StoryLayer> overlays = const [],
    String? playlistId,
  }) async {
    await _db.from('posts').insert({
      'author_id': myId,
      'media_url': image == null
          ? null
          : await uploadImage(image, imageExt ?? 'jpg'),
      'caption': caption,
      'track_id': track == null ? null : await upsertTrackId(_db, track),
      'overlays': overlays.isEmpty
          ? null
          : [for (final o in overlays) o.toJson()],
      'playlist_id': playlistId,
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
  Future<List<Profile>> likers(String postId) async {
    final rows = await _db
        .from('post_likes')
        .select('p:profiles!user_id($_profileCols)')
        .eq('post_id', postId)
        .order('created_at', ascending: false);
    return [for (final r in rows) Profile.fromJson(r['p'])];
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

  @override
  Future<void> deleteComment(String id) =>
      _db.from('post_comments').delete().eq('id', id);

  @override
  Future<List<Track>> sharedPlaylistTracks(String playlistId) async {
    final rows = await _db
        .from('playlist_tracks')
        .select('tracks($trackColumns)')
        .eq('playlist_id', playlistId)
        .order('position');
    return [
      for (final r in rows) Track.fromJson(r['tracks'] as Map<String, dynamic>),
    ];
  }

  @override
  Future<void> makePlaylistPublic(String playlistId) => _db
      .from('playlists')
      .update({'is_public': true})
      .eq('id', playlistId)
      .eq('owner_id', myId);

  // ───────── Mensajes ─────────

  @override
  Future<List<Conversation>> conversations() async {
    final unreadFuture = _unread();
    final rows = await _db
        .from('conversations')
        .select(
          'id, last_message_at, '
          'conversation_members(user_id, profiles($_profileCols)), '
          'messages(kind, body, track_id, file_name, deleted_at, created_at)',
        )
        .order('last_message_at', ascending: false)
        .order('created_at', referencedTable: 'messages', ascending: false)
        .limit(1, referencedTable: 'messages');
    final unread = await unreadFuture;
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
            unread: unread[r['id']] ?? 0,
            lastMessage: switch ((r['messages'] as List).firstOrNull) {
              final Map<String, dynamic> m => Message(
                id: '',
                senderId: '',
                createdAt: DateTime.now(),
                kind: Message.kindFrom(m['kind'] as String?),
                body: m['body'] as String?,
                fileName: m['file_name'] as String?,
                deleted: m['deleted_at'] != null,
              ).preview,
              _ => null,
            },
          ),
    ];
  }

  Future<Map<String, int>> _unread() async {
    try {
      final rows = await _db.rpc<List<dynamic>>('unread_counts');
      return {
        for (final r in rows.cast<Map<String, dynamic>>())
          r['conversation_id'] as String: (r['unread'] as num).toInt(),
      };
    } catch (_) {
      return {}; // Sin la migración nueva, el chat sigue sin contadores.
    }
  }

  @override
  Future<int> unreadTotal() async =>
      (await _unread()).values.fold<int>(0, (a, b) => a + b);

  @override
  Future<String> openConversationWith(String userId) async => await _db
      .rpc<String>('open_direct_conversation', params: {'other': userId});

  @override
  Stream<List<Message>> messages(String conversationId) => _db
      .from('messages')
      .stream(primaryKey: ['id'])
      .eq('conversation_id', conversationId)
      // En los streams de Supabase el orden por defecto es descendente:
      // sin `ascending: true` el chat se dibujaba al revés.
      .order('created_at', ascending: true)
      .asyncMap((rows) async {
        rows = sortByCreatedAt(rows);
        final missingTracks = {
          for (final r in rows)
            if (r['track_id'] case final String id
                when !_trackCache.containsKey(id))
              id,
        };
        final missingPosts = {
          for (final r in rows)
            if (r['post_id'] case final String id
                when !_postCache.containsKey(id))
              id,
        };
        await Future.wait([
          if (missingTracks.isNotEmpty)
            _db
                .from('tracks')
                .select('id, $trackColumns')
                .inFilter('id', missingTracks.toList())
                .then((tracks) {
                  for (final t in tracks) {
                    _trackCache[t['id'] as String] = Track.fromJson(t);
                  }
                }),
          if (missingPosts.isNotEmpty)
            _posts(
              _db
                  .from('posts')
                  .select(_postCols)
                  .inFilter('id', missingPosts.toList())
                  .limit(missingPosts.length),
            ).catchError((Object _) => <Post>[]),
        ]);
        return [
          for (final r in rows)
            Message(
              id: r['id'] as String,
              senderId: r['sender_id'] as String,
              createdAt: DateTime.parse(r['created_at'] as String),
              kind: r['kind'] == null
                  ? (r['track_id'] != null
                        ? MessageKind.track
                        : MessageKind.text)
                  : Message.kindFrom(r['kind'] as String?),
              body: r['body'] as String?,
              track: _trackCache[r['track_id']],
              mediaPath: r['media_path'] as String?,
              fileName: r['file_name'] as String?,
              fileSize: (r['file_size'] as num?)?.toInt(),
              durationMs: (r['duration_ms'] as num?)?.toInt(),
              postId: r['post_id'] as String?,
              post: _postCache[r['post_id']],
              replyToId: r['reply_to_id'] as String?,
              deleted: r['deleted_at'] != null,
            ),
        ];
      });

  @override
  Stream<List<Reaction>> reactions(String conversationId) => _db
      .from('message_reactions')
      .stream(primaryKey: ['message_id', 'user_id'])
      .eq('conversation_id', conversationId)
      .map(
        (rows) => [
          for (final r in rows)
            (
              messageId: r['message_id'] as String,
              userId: r['user_id'] as String,
              emoji: r['emoji'] as String,
            ),
        ],
      );

  @override
  Stream<DateTime?> otherReadAt(String conversationId) => _db
      .from('conversation_members')
      .stream(primaryKey: ['conversation_id', 'user_id'])
      .eq('conversation_id', conversationId)
      .map(
        (rows) => switch (rows.where((r) => r['user_id'] != myId).firstOrNull) {
          {'last_read_at': final String at} => DateTime.parse(at),
          _ => null,
        },
      );

  @override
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
    await _db.from('messages').insert({
      'conversation_id': conversationId,
      'sender_id': myId,
      'kind': kind.name,
      'body': body,
      'track_id': track == null ? null : await upsertTrackId(_db, track),
      'media_path': ?mediaPath,
      'file_name': ?fileName,
      'file_size': ?fileSize,
      'duration_ms': ?durationMs,
      'post_id': ?postId,
      'reply_to_id': ?replyToId,
    });
  }

  @override
  Future<void> deleteMessage(Message message) async {
    await _db
        .from('messages')
        .update({
          'deleted_at': DateTime.now().toUtc().toIso8601String(),
          'body': null,
          'track_id': null,
          'media_path': null,
          'file_name': null,
          'post_id': null,
        })
        .eq('id', message.id)
        .eq('sender_id', myId);
    final path = message.mediaPath;
    if (path != null) {
      try {
        await _db.storage.from('chat').remove([path]);
      } catch (_) {
        // El mensaje ya no se ve; el archivo se borra en la limpieza.
      }
    }
  }

  @override
  Future<void> react(
    String conversationId,
    String messageId,
    String? emoji,
  ) async {
    if (emoji == null) {
      await _db
          .from('message_reactions')
          .delete()
          .eq('message_id', messageId)
          .eq('user_id', myId);
    } else {
      await _db.from('message_reactions').upsert({
        'message_id': messageId,
        'conversation_id': conversationId,
        'user_id': myId,
        'emoji': emoji,
      });
    }
  }

  @override
  Future<void> markRead(String conversationId) => _db
      .from('conversation_members')
      .update({'last_read_at': DateTime.now().toUtc().toIso8601String()})
      .eq('conversation_id', conversationId)
      .eq('user_id', myId);

  @override
  Future<String> uploadChatFile(
    String conversationId,
    Uint8List bytes,
    String ext, {
    String? contentType,
  }) async {
    final clean = ext.toLowerCase().replaceAll('.', '');
    final path =
        '$conversationId/$myId/${DateTime.now().microsecondsSinceEpoch}.$clean';
    await _db.storage
        .from('chat')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: contentType ?? mimeFor(clean)),
        );
    return path;
  }

  @override
  Future<String> chatFileUrl(String path) async {
    final hit = _urlCache[path];
    if (hit != null && DateTime.now().isBefore(hit.$1)) return hit.$2;
    final url = await _db.storage
        .from('chat')
        .createSignedUrl(path, 60 * 60 * 6);
    _urlCache[path] = (DateTime.now().add(const Duration(hours: 5)), url);
    return url;
  }

  @override
  Future<String> uploadImage(
    Uint8List bytes,
    String ext, {
    String prefix = '',
  }) async {
    final clean = ext.toLowerCase().replaceAll('.', '');
    final path = '$myId/$prefix${DateTime.now().microsecondsSinceEpoch}.$clean';
    await _db.storage
        .from('media')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: mimeFor(clean)),
        );
    return _db.storage.from('media').getPublicUrl(path);
  }

  @override
  Future<void> cleanupOldFiles() async {
    final now = DateTime.now();
    // Historias vencidas: se borran la foto y la historia.
    final expired = await _db
        .from('stories')
        .select('id, media_url')
        .eq('author_id', myId)
        .lt('expires_at', now.toUtc().toIso8601String());
    final storyFiles = [
      for (final r in expired) ?mediaPathFromUrl(r['media_url'] as String?),
    ];
    if (storyFiles.isNotEmpty) {
      await _db.storage.from('media').remove(storyFiles);
    }
    if (expired.isNotEmpty) {
      await _db.from('stories').delete().inFilter('id', [
        for (final r in expired) r['id'] as String,
      ]);
    }
    // Archivos del chat de más de 30 días.
    final convs = await _db
        .from('conversation_members')
        .select('conversation_id')
        .eq('user_id', myId);
    for (final c in convs) {
      final folder = '${c['conversation_id']}/$myId';
      final files = await _db.storage.from('chat').list(path: folder);
      final old = [
        for (final f in files)
          if (DateTime.tryParse(f.createdAt ?? '') case final at?
              when now.difference(at) > Message.filesLast)
            '$folder/${f.name}',
      ];
      if (old.isNotEmpty) await _db.storage.from('chat').remove(old);
    }
  }
}

/// Quita la @ y los caracteres que rompen el filtro de búsqueda.
String cleanPeopleQuery(String query) => query
    .trim()
    .replaceFirst(RegExp(r'^@+'), '')
    .replaceAll(RegExp(r'[%,()*\\]'), '');

/// Primero quien coincide exacto con el usuario, luego quien empieza igual.
List<Profile> sortPeopleResults(List<Profile> people, String query) {
  final q = query.toLowerCase();
  int rank(Profile p) {
    final u = p.username.toLowerCase();
    final n = (p.displayName ?? '').toLowerCase();
    if (u == q) return 0;
    if (u.startsWith(q)) return 1;
    if (n.startsWith(q)) return 2;
    return 3;
  }

  return [...people]..sort((a, b) => rank(a).compareTo(rank(b)));
}

/// Tus historias primero; luego las que no viste; luego las más recientes.
List<List<Story>> sortStoryGroups(List<List<Story>> groups, String myId) =>
    [...groups]..sort((a, b) {
      if (a.first.author.id == myId) return -1;
      if (b.first.author.id == myId) return 1;
      final aSeen = a.every((s) => s.seen);
      final bSeen = b.every((s) => s.seen);
      if (aSeen != bSeen) return aSeen ? 1 : -1;
      return b.last.createdAt.compareTo(a.last.createdAt);
    });

/// Ruta dentro del bucket `media` a partir de su enlace público.
String? mediaPathFromUrl(String? url) {
  if (url == null) return null;
  const marker = '/object/public/media/';
  final i = url.indexOf(marker);
  if (i == -1) return null;
  return Uri.decodeComponent(url.substring(i + marker.length).split('?').first);
}

String mimeFor(String ext) => switch (ext.toLowerCase()) {
  'jpg' || 'jpeg' => 'image/jpeg',
  'png' => 'image/png',
  'webp' => 'image/webp',
  'gif' => 'image/gif',
  'heic' => 'image/heic',
  'm4a' || 'aac' => 'audio/mp4',
  'mp3' => 'audio/mpeg',
  'ogg' || 'opus' => 'audio/ogg',
  'pdf' => 'application/pdf',
  'txt' => 'text/plain',
  'zip' => 'application/zip',
  'doc' => 'application/msword',
  'docx' =>
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls' => 'application/vnd.ms-excel',
  'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'ppt' => 'application/vnd.ms-powerpoint',
  'pptx' =>
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  _ => 'application/octet-stream',
};

/// Ordena filas por `created_at` del más viejo al más nuevo (estable).
List<Map<String, dynamic>> sortByCreatedAt(List<Map<String, dynamic>> rows) =>
    [...rows]..sort(
      (a, b) =>
          DateTime.parse(a['created_at'] as String)
              .compareTo(DateTime.parse(b['created_at'] as String)),
    );

/// Cuánto dura "Escuchando ahora" sin que llegue una canción nueva (por si
/// la app se cerró sin avisar).
const nowPlayingFresh = Duration(minutes: 12);

/// Lee `now_playing` si se actualizó hace poco.
Track? nowPlayingFrom(Map<String, dynamic>? row, DateTime now) {
  final json = row?['now_playing'];
  final at = DateTime.tryParse('${row?['now_playing_at']}');
  if (json is! Map<String, dynamic> || at == null) return null;
  if (now.difference(at) > nowPlayingFresh) return null;
  return Track.fromJson(json);
}
