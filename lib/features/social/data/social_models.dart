import '../../music/data/music_source.dart';

class Profile {
  const Profile({
    required this.id,
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.bio,
    this.favoriteTrack,
    this.lastSeenAt,
  });

  final String id;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final String? bio;
  final Track? favoriteTrack;

  /// Última vez que abrió la app ("Activo hace 5 min").
  final DateTime? lastSeenAt;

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
    lastSeenAt: j['last_seen_at'] == null
        ? null
        : DateTime.tryParse(j['last_seen_at'] as String),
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
    this.overlays = const [],
    this.seen = false,
  });

  final String id;
  final Profile author;
  final DateTime createdAt;
  final String? mediaUrl;

  /// Color en formato '#RRGGBB' cuando no hay foto.
  final String? backgroundColor;

  /// Texto de las historias antiguas (las nuevas usan [overlays]).
  final String? text;
  final Track? track;

  /// Textos y sticker de música colocados encima de la imagen.
  final List<StoryLayer> overlays;

  /// Si ya la viste.
  final bool seen;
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
    this.overlays = const [],
    this.playlist,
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
  final List<StoryLayer> overlays;

  /// Lista de reproducción compartida en la publicación.
  final SharedPlaylist? playlist;

  Post copyWith({bool? likedByMe, int? likeCount}) => Post(
    id: id,
    author: author,
    createdAt: createdAt,
    track: track,
    mediaUrl: mediaUrl,
    caption: caption,
    likeCount: likeCount ?? this.likeCount,
    commentCount: commentCount,
    likedByMe: likedByMe ?? this.likedByMe,
    overlays: overlays,
    playlist: playlist,
  );
}

/// Lista de reproducción publicada en Social.
class SharedPlaylist {
  const SharedPlaylist({required this.id, required this.name});
  final String id;
  final String name;
}

/// Texto o sticker de música encima de una historia o publicación. La
/// posición va de 0 a 1 (relativa a la imagen) para verse igual en
/// cualquier pantalla.
class StoryLayer {
  const StoryLayer({
    required this.type,
    this.text = '',
    this.x = 0.5,
    this.y = 0.5,
    this.scale = 1,
    this.rotation = 0,
    this.color = '#FFFFFF',
    this.style = 0,
    this.font = 0,
  });

  /// 'text' o 'song'.
  final String type;
  final String text;
  final double x;
  final double y;
  final double scale;

  /// En radianes.
  final double rotation;

  /// '#RRGGBB'.
  final String color;

  /// Texto: 0 = sin fondo, 1 = caja, 2 = caja translúcida.
  /// Música: 0 = tarjeta, 1 = mini, 2 = solo portada.
  final int style;
  final int font;

  bool get isSong => type == 'song';

  StoryLayer copyWith({
    String? text,
    double? x,
    double? y,
    double? scale,
    double? rotation,
    String? color,
    int? style,
    int? font,
  }) => StoryLayer(
    type: type,
    text: text ?? this.text,
    x: x ?? this.x,
    y: y ?? this.y,
    scale: scale ?? this.scale,
    rotation: rotation ?? this.rotation,
    color: color ?? this.color,
    style: style ?? this.style,
    font: font ?? this.font,
  );

  Map<String, dynamic> toJson() => {
    'type': type,
    if (text.isNotEmpty) 'text': text,
    'x': x,
    'y': y,
    'scale': scale,
    'rotation': rotation,
    'color': color,
    'style': style,
    'font': font,
  };

  factory StoryLayer.fromJson(Map<String, dynamic> j) => StoryLayer(
    type: j['type'] as String? ?? 'text',
    text: j['text'] as String? ?? '',
    x: (j['x'] as num?)?.toDouble() ?? 0.5,
    y: (j['y'] as num?)?.toDouble() ?? 0.5,
    scale: (j['scale'] as num?)?.toDouble() ?? 1,
    rotation: (j['rotation'] as num?)?.toDouble() ?? 0,
    color: j['color'] as String? ?? '#FFFFFF',
    style: (j['style'] as num?)?.toInt() ?? 0,
    font: (j['font'] as num?)?.toInt() ?? 0,
  );

  static List<StoryLayer> listFrom(dynamic json) => [
    if (json is List)
      for (final o in json)
        if (o is Map) StoryLayer.fromJson(o.cast<String, dynamic>()),
  ];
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
    this.unread = 0,
  });
  final String id;
  final Profile other;
  final DateTime lastMessageAt;
  final String? lastMessage;

  /// Mensajes de la otra persona que aún no leíste.
  final int unread;
}

enum MessageKind { text, track, image, file, voice, post, listen }

class Message {
  const Message({
    required this.id,
    required this.senderId,
    required this.createdAt,
    this.kind = MessageKind.text,
    this.body,
    this.track,
    this.mediaPath,
    this.fileName,
    this.fileSize,
    this.durationMs,
    this.postId,
    this.post,
    this.replyToId,
    this.deleted = false,
  });
  final String id;
  final String senderId;
  final DateTime createdAt;
  final MessageKind kind;
  final String? body;
  final Track? track;

  /// Ruta del archivo en el bucket privado `chat` (foto, archivo o voz).
  final String? mediaPath;
  final String? fileName;
  final int? fileSize;
  final int? durationMs;
  final String? postId;
  final Post? post;
  final String? replyToId;

  /// "Eliminado para todos".
  final bool deleted;

  /// Los archivos del chat se borran a los 30 días.
  static const filesLast = Duration(days: 30);
  bool get expired =>
      mediaPath != null && DateTime.now().difference(createdAt) > filesLast;

  /// Texto corto para la lista de chats o la cita al responder.
  String get preview => deleted
      ? 'Mensaje eliminado'
      : switch (kind) {
          MessageKind.text => body ?? '',
          MessageKind.track => '🎵 ${track?.title ?? 'Canción'}',
          MessageKind.image => '📷 Foto',
          MessageKind.file => '📎 ${fileName ?? 'Archivo'}',
          MessageKind.voice => '🎤 Nota de voz',
          MessageKind.post => '🖼️ Publicación',
          MessageKind.listen => '🎧 Escuchar juntos',
        };

  static MessageKind kindFrom(String? s) => MessageKind.values.firstWhere(
    (k) => k.name == s,
    orElse: () => MessageKind.text,
  );
}

/// Compatibilidad musical con otra persona.
class MusicMatch {
  const MusicMatch({
    this.percent = 0,
    this.artists = const [],
    this.tracks = const [],
  });
  final int percent;
  final List<String> artists;
  final List<Track> tracks;
}

/// Una canción sugerida en el feed, generada por la app según lo que escuchas.
class Suggestion {
  const Suggestion({required this.track, required this.reason});
  final Track track;
  final String reason;
}

/// Un aviso de la Actividad: alguien te siguió, le gustó o comentó tu
/// publicación (los de chat solo van como push).
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.actor,
    required this.createdAt,
    this.postId,
    this.conversationId,
    this.body,
    this.read = false,
  });
  final String id;
  final String kind;
  final Profile actor;
  final DateTime createdAt;
  final String? postId;
  final String? conversationId;
  final String? body;
  final bool read;

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
    id: j['id'] as String,
    kind: j['kind'] as String,
    actor: Profile.fromJson(j['actor'] as Map<String, dynamic>),
    createdAt: DateTime.parse(j['created_at'] as String),
    postId: j['post_id'] as String?,
    conversationId: j['conversation_id'] as String?,
    body: j['body'] as String?,
    read: j['read_at'] != null,
  );
}

/// Qué avisos push quiere recibir la persona.
const pushKinds = {
  'follow': 'Nuevos seguidores',
  'message': 'Mensajes',
  'like': 'Me gusta',
  'comment': 'Comentarios',
  'listen': 'Invitaciones a Escuchar juntos',
};
