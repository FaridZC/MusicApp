import 'dart:async';
import 'dart:typed_data';

import 'package:music_app/features/music/data/music_source.dart';
import 'package:music_app/features/social/data/social_models.dart';
import 'package:music_app/features/social/data/social_repository.dart';

const me = Profile(id: 'me', username: 'farid');
const sister = Profile(id: 'sis', username: 'hermana', displayName: 'Hermana');

/// Repositorio social en memoria para pruebas.
class FakeSocialRepository implements SocialRepository {
  final profiles = <String, Profile>{'me': me, 'sis': sister};
  final follows = <String>{};
  final stories = <Story>[];
  final posts = <Post>[];
  final liked = <String>{};
  final messagesByConv = <String, List<Message>>{};
  final _streams = <String, StreamController<List<Message>>>{};
  var _n = 0;

  @override
  String get myId => 'me';

  @override
  Future<Profile> profile(String id) async => profiles[id]!;

  @override
  Future<ProfileStats> stats(String id) async => ProfileStats(
    posts: posts.where((p) => p.author.id == id).length,
    followers: id == 'sis' && follows.contains('sis') ? 1 : 0,
    following: id == 'me' ? follows.length : 0,
  );

  @override
  Future<List<Profile>> searchProfiles(String query) async => profiles.values
      .where((p) => p.id != myId && p.username.contains(query))
      .toList();

  @override
  Future<void> updateProfile({
    String? displayName,
    String? bio,
    String? avatarUrl,
  }) async {}

  @override
  Future<void> setFavoriteTrack(Track? track) async {
    final p = profiles['me']!;
    profiles['me'] = Profile(
      id: p.id,
      username: p.username,
      favoriteTrack: track,
    );
  }

  @override
  Future<bool> isFollowing(String id) async => follows.contains(id);

  @override
  Future<void> setFollowing(String id, bool value) async =>
      value ? follows.add(id) : follows.remove(id);

  bool _visible(String authorId) =>
      authorId == myId || follows.contains(authorId);

  @override
  Future<List<List<Story>>> storyFeed() async {
    final groups = <String, List<Story>>{};
    for (final s in stories.where((s) => _visible(s.author.id))) {
      groups.putIfAbsent(s.author.id, () => []).add(s);
    }
    final mine = groups.remove(myId);
    return [?mine, ...groups.values];
  }

  @override
  Future<void> createStory({
    Uint8List? image,
    String? imageExt,
    String? backgroundColor,
    String? text,
    Track? track,
    List<StoryLayer> overlays = const [],
  }) async => stories.add(
    Story(
      id: 's${_n++}',
      author: me,
      createdAt: DateTime.now(),
      backgroundColor: backgroundColor,
      text: text,
      track: track,
      overlays: overlays,
    ),
  );

  final seenStories = <String>{};
  @override
  Future<void> markStorySeen(String storyId) async => seenStories.add(storyId);

  @override
  Future<List<StoryViewer>> storyViewers(String storyId) async => [];

  @override
  Future<void> deleteStory(String storyId) async =>
      stories.removeWhere((s) => s.id == storyId);

  Post _withLike(Post p) => p.copyWith(
    likeCount: liked.contains(p.id) ? 1 : 0,
    likedByMe: liked.contains(p.id),
  );

  @override
  Future<List<Post>> feed() async => [
    for (final p in posts.reversed)
      if (_visible(p.author.id)) _withLike(p),
  ];

  @override
  Future<List<Post>> postsBy(String authorId) async => [
    for (final p in posts.reversed)
      if (p.author.id == authorId) _withLike(p),
  ];

  @override
  Future<void> createPost({
    Uint8List? image,
    String? imageExt,
    String? caption,
    Track? track,
    List<StoryLayer> overlays = const [],
    String? playlistId,
  }) async => posts.add(
    Post(
      id: 'p${_n++}',
      author: me,
      createdAt: DateTime.now(),
      caption: caption,
      track: track,
      overlays: overlays,
    ),
  );

  @override
  Future<Post> post(String id) async =>
      _withLike(posts.firstWhere((p) => p.id == id));

  @override
  Future<List<Profile>> likers(String postId) async =>
      liked.contains(postId) ? [me] : [];

  final deletedComments = <String>[];
  @override
  Future<void> deleteComment(String id) async => deletedComments.add(id);

  @override
  Future<List<Track>> sharedPlaylistTracks(String playlistId) async => [];

  @override
  Future<void> makePlaylistPublic(String playlistId) async {}

  @override
  Future<void> deletePost(String id) async =>
      posts.removeWhere((p) => p.id == id);

  @override
  Future<void> setLiked(String postId, bool value) async =>
      value ? liked.add(postId) : liked.remove(postId);

  @override
  Future<List<Comment>> comments(String postId) async => [];

  @override
  Future<void> addComment(String postId, String body) async {}

  @override
  Future<List<Conversation>> conversations() async => [
    for (final e in messagesByConv.entries)
      Conversation(id: e.key, other: sister, lastMessageAt: DateTime.now()),
  ];

  @override
  Future<String> openConversationWith(String userId) async {
    messagesByConv.putIfAbsent('c-$userId', () => []);
    return 'c-$userId';
  }

  StreamController<List<Message>> _ctrl(String id) => _streams.putIfAbsent(
    id,
    () => StreamController<List<Message>>.broadcast(
      onListen: () => scheduleMicrotask(
        () => _streams[id]!.add(List.of(messagesByConv[id] ?? [])),
      ),
    ),
  );

  @override
  Stream<List<Message>> messages(String conversationId) =>
      _ctrl(conversationId).stream;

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
    final list = messagesByConv.putIfAbsent(conversationId, () => [])
      ..add(
        Message(
          id: 'm${_n++}',
          senderId: myId,
          createdAt: DateTime.now(),
          kind: kind,
          body: body,
          track: track,
          mediaPath: mediaPath,
          fileName: fileName,
          fileSize: fileSize,
          durationMs: durationMs,
          replyToId: replyToId,
        ),
      );
    _ctrl(conversationId).add(List.of(list));
  }

  @override
  Future<void> deleteMessage(Message message) async {
    final list = messagesByConv.values.firstWhere(
      (l) => l.any((m) => m.id == message.id),
    );
    final i = list.indexWhere((m) => m.id == message.id);
    list[i] = Message(
      id: message.id,
      senderId: message.senderId,
      createdAt: message.createdAt,
      deleted: true,
    );
  }

  final reactionsList = <Reaction>[];
  @override
  Stream<List<Reaction>> reactions(String conversationId) =>
      Stream.value(reactionsList);

  @override
  Future<void> react(
    String conversationId,
    String messageId,
    String? emoji,
  ) async {
    reactionsList.removeWhere(
      (r) => r.messageId == messageId && r.userId == myId,
    );
    if (emoji != null) {
      reactionsList.add((messageId: messageId, userId: myId, emoji: emoji));
    }
  }

  @override
  Stream<DateTime?> otherReadAt(String conversationId) => Stream.value(null);

  final readConversations = <String>[];
  @override
  Future<void> markRead(String conversationId) async =>
      readConversations.add(conversationId);

  @override
  Future<int> unreadTotal() async => 0;

  @override
  Future<String> uploadChatFile(
    String conversationId,
    Uint8List bytes,
    String ext, {
    String? contentType,
  }) async => '$conversationId/$myId/file.$ext';

  @override
  Future<String> chatFileUrl(String path) async => 'https://files/$path';

  @override
  Future<String> uploadImage(
    Uint8List bytes,
    String ext, {
    String prefix = '',
  }) async => 'https://img/$prefix$ext';

  @override
  Future<void> cleanupOldFiles() async {}

  @override
  Future<bool> followsMe(String id) async => false;

  @override
  Future<List<Profile>> followers(String id) async => [
    if (id == 'sis' && follows.contains('sis')) me,
  ];

  @override
  Future<List<Profile>> following(String id) async => [
    if (id == 'me')
      for (final f in follows) profiles[f]!,
  ];

  @override
  Future<void> ensureProfile() async {}

  final nowPlayingOf = <String, Track?>{};
  @override
  Future<void> setNowPlaying(Track? track) async => nowPlayingOf[myId] = track;
  @override
  Future<Track?> nowPlaying(String userId) async => nowPlayingOf[userId];

  final pushTokens = <String>{};
  @override
  Future<void> savePushToken(String token) async => pushTokens.add(token);
  @override
  Future<void> deletePushToken(String token) async => pushTokens.remove(token);

  final activity = <AppNotification>[];
  @override
  Future<List<AppNotification>> notifications() async => List.of(activity);
  @override
  Future<int> unreadNotifications() async =>
      activity.where((n) => !n.read).length;
  bool activityRead = false;
  @override
  Future<void> markNotificationsRead() async => activityRead = true;

  final prefs = {for (final k in pushKinds.keys) k: true};
  @override
  Future<Map<String, bool>> pushPrefs() async => Map.of(prefs);
  @override
  Future<void> setPushPref(String kind, bool on) async => prefs[kind] = on;

  final mutedChats = <String>{};
  @override
  Future<bool> isChatMuted(String conversationId) async =>
      mutedChats.contains(conversationId);
  @override
  Future<void> setChatMuted(String conversationId, bool muted) async => muted
      ? mutedChats.add(conversationId)
      : mutedChats.remove(conversationId);

  int lastSeenTouches = 0;
  @override
  Future<void> touchLastSeen() async => lastSeenTouches++;

  Map<String, dynamic> settings = {};
  @override
  Future<Map<String, dynamic>> loadSettings() async => settings;

  @override
  Future<void> saveSettings(Map<String, dynamic> value) async =>
      settings = value;

  @override
  Future<List<({String artist, int plays})>> topArtists(String id) async => [];

  @override
  Future<MusicMatch> musicMatch(String otherId) async => const MusicMatch();
}
