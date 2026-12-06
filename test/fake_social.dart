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
  }) async => stories.add(
    Story(
      id: 's${_n++}',
      author: me,
      createdAt: DateTime.now(),
      backgroundColor: backgroundColor,
      text: text,
      track: track,
    ),
  );

  Post _withLike(Post p) => Post(
    id: p.id,
    author: p.author,
    createdAt: p.createdAt,
    track: p.track,
    caption: p.caption,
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
  }) async => posts.add(
    Post(
      id: 'p${_n++}',
      author: me,
      createdAt: DateTime.now(),
      caption: caption,
      track: track,
    ),
  );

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
    String? body,
    Track? track,
  }) async {
    final list = messagesByConv.putIfAbsent(conversationId, () => [])
      ..add(
        Message(
          id: 'm${_n++}',
          senderId: myId,
          createdAt: DateTime.now(),
          body: body,
          track: track,
        ),
      );
    _ctrl(conversationId).add(List.of(list));
  }

  @override
  Future<String> uploadImage(Uint8List bytes, String ext) async =>
      'https://img/$ext';
}
