import '../../music/data/music_source.dart';

class Profile {
  const Profile({
    required this.id,
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.bio,
    this.favoriteTrack,
  });

  final String id;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final String? bio;
  final Track? favoriteTrack;

  String get name =>
      (displayName == null || displayName!.isEmpty) ? username : displayName!;

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
    id: j['id'] as String,
    username: j['username'] as String,
    displayName: j['display_name'] as String?,
    avatarUrl: j['avatar_url'] as String?,
    bio: j['bio'] as String?,
    favoriteTrack: j['favorite'] == null
        ? null
        : Track.fromJson(j['favorite'] as Map<String, dynamic>),
  );
}

class ProfileStats {
  const ProfileStats({this.posts = 0, this.followers = 0, this.following = 0});
  final int posts;
  final int followers;
  final int following;
}

class Story {
  const Story({
    required this.id,
    required this.author,
    required this.createdAt,
    this.mediaUrl,
    this.backgroundColor,
    this.text,
    this.track,
  });

  final String id;
  final Profile author;
  final DateTime createdAt;
  final String? mediaUrl;

  /// Color en formato '#RRGGBB' cuando no hay foto.
  final String? backgroundColor;
  final String? text;
  final Track? track;
}

class Post {
  const Post({
    required this.id,
    required this.author,
    required this.createdAt,
    this.track,
    this.mediaUrl,
    this.caption,
    this.likeCount = 0,
    this.commentCount = 0,
    this.likedByMe = false,
  });

  final String id;
  final Profile author;
  final DateTime createdAt;
  final Track? track;
  final String? mediaUrl;
  final String? caption;
  final int likeCount;
  final int commentCount;
  final bool likedByMe;
}

class Comment {
  const Comment({
    required this.id,
    required this.author,
    required this.body,
    required this.createdAt,
  });
  final String id;
  final Profile author;
  final String body;
  final DateTime createdAt;
}

class Conversation {
  const Conversation({
    required this.id,
    required this.other,
    required this.lastMessageAt,
    this.lastMessage,
  });
  final String id;
  final Profile other;
  final DateTime lastMessageAt;
  final String? lastMessage;
}

class Message {
  const Message({
    required this.id,
    required this.senderId,
    required this.createdAt,
    this.body,
    this.track,
  });
  final String id;
  final String senderId;
  final DateTime createdAt;
  final String? body;
  final Track? track;
}

/// Una canción sugerida en el feed, generada por la app según lo que escuchas.
class Suggestion {
  const Suggestion({required this.track, required this.reason});
  final Track track;
  final String reason;
}
