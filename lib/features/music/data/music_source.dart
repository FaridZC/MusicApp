/// Una canción, venga de la fuente que venga.
///
/// [source] + [sourceId] identifican la canción en su fuente (por ejemplo
/// 'youtube' + id del video). El resto de la app (listas, historias,
/// mensajes) solo guarda estos dos campos y los datos para mostrarla,
/// así que cambiar de fuente no obliga a tocar esas partes.
class Track {
  const Track({
    required this.source,
    required this.sourceId,
    required this.title,
    required this.artist,
    this.artworkUrl,
    this.duration,
  });

  final String source;
  final String sourceId;
  final String title;
  final String artist;
  final String? artworkUrl;
  final Duration? duration;

  String get key => '$source:$sourceId';

  Map<String, dynamic> toJson() => {
    'source': source,
    'source_id': sourceId,
    'title': title,
    'artist': artist,
    'artwork_url': artworkUrl,
    'duration_seconds': duration?.inSeconds,
  };

  factory Track.fromJson(Map<String, dynamic> json) => Track(
    source: json['source'] as String,
    sourceId: json['source_id'] as String,
    title: json['title'] as String,
    artist: json['artist'] as String,
    artworkUrl: json['artwork_url'] as String?,
    duration: json['duration_seconds'] == null
        ? null
        : Duration(seconds: json['duration_seconds'] as int),
  );

  @override
  bool operator ==(Object other) => other is Track && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// Capacidades que cambian según la fuente. La interfaz las usa para
/// mostrar u ocultar opciones (por ejemplo, el botón de descargar).
class MusicSourceCapabilities {
  const MusicSourceCapabilities({
    required this.backgroundPlayback,
    required this.offlineDownloads,
    required this.requiresVisiblePlayer,
  });

  final bool backgroundPlayback;
  final bool offlineDownloads;
  final bool requiresVisiblePlayer;
}

/// Contrato que cumple cualquier fuente de música (YouTube hoy; Apple Music,
/// Spotify, Audius, etc. en el futuro).
abstract class MusicSource {
  /// Identificador corto que se guarda en la base de datos, p. ej. 'youtube'.
  String get id;

  MusicSourceCapabilities get capabilities;

  Future<List<Track>> search(String query, {int limit = 20});

  /// Canciones más populares de un país (código ISO, p. ej. 'PE').
  Future<List<Track>> topTracks({required String region, int limit = 25});

  /// Canciones parecidas a una dada; sirve para sugerencias del feed y la cola.
  Future<List<Track>> related(Track track, {int limit = 20});
}

/// Un artista (en YouTube, su canal).
class Artist {
  const Artist({required this.id, required this.name, this.imageUrl});
  final String id;
  final String name;
  final String? imageUrl;
}

/// Fuentes que pueden buscar artistas y listar sus canciones.
abstract interface class ArtistCatalog {
  Future<List<Artist>> searchArtists(String query, {int limit = 6});

  /// Canciones más populares del artista.
  Future<List<Track>> artistTracks(
    String artistId, {
    String? name,
    int limit = 40,
  });
}

/// Un álbum (o EP / sencillo) de YouTube Music.
class Album {
  const Album({
    required this.id,
    required this.title,
    required this.artist,
    this.artworkUrl,
    this.trackCount,
  });

  /// Id de la lista de YouTube ("OLAK5uy_…").
  final String id;
  final String title;
  final String artist;
  final String? artworkUrl;
  final int? trackCount;

  @override
  bool operator ==(Object other) => other is Album && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Fuentes que conocen álbumes: buscarlos, listar los de un artista, sus
/// canciones y encontrar el álbum de una canción.
abstract interface class AlbumCatalog {
  /// Si en este dispositivo hay álbumes (en Android, con NewPipe).
  bool get supportsAlbums;

  Future<List<Album>> searchAlbums(String query, {int limit = 8});

  /// Álbumes del artista (canal "UC…"), del más nuevo al más viejo.
  Future<List<Album>> artistAlbums(String artistId);

  Future<List<Track>> albumTracks(Album album);

  /// El álbum de [track], o null si no se encuentra.
  Future<Album?> albumOf(Track track);
}
