import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Un enlace de audio o video listo para reproducir, con las cabeceras
/// HTTP que YouTube exige para ese enlace.
class MediaLink {
  const MediaLink(this.url, {this.headers, this.label = ''});
  final Uri url;
  final Map<String, String>? headers;

  /// De dónde salió (para mostrar el motivo si falla).
  final String label;
}

/// Audio y video (con sonido) disponibles para un video de YouTube.
class StreamSet {
  const StreamSet({required this.audio, required this.video});
  final List<MediaLink> audio;
  final List<MediaLink> video;
}

/// Enlaces de YouTube obtenidos con **NewPipe Extractor**, la librería de la
/// app NewPipe (código nativo de Android, ver `NewPipeBridge.kt`).
/// Se actualiza a menudo cuando YouTube cambia algo.
class NewPipeStreams {
  NewPipeStreams({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('musicapp/newpipe');

  final MethodChannel _channel;
  final _cache = <String, (DateTime, StreamSet)>{};

  /// Los enlaces de YouTube caducan a las ~6 horas.
  static const _ttl = Duration(hours: 1);

  /// Solo existe en Android.
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<StreamSet> fetch(String videoId) async {
    final hit = _cache[videoId];
    if (hit != null && DateTime.now().difference(hit.$1) < _ttl) return hit.$2;
    final raw = await _channel.invokeMapMethod<String, dynamic>('streams', {
      'id': videoId,
    });
    if (raw == null) throw PlatformException(code: 'newpipe');
    final set = StreamSet(
      audio: _links(raw['audio'], 'NewPipe audio'),
      video: _links(raw['video'], 'NewPipe video'),
    );
    _cache[videoId] = (DateTime.now(), set);
    return set;
  }

  /// Olvida los enlaces guardados (por ejemplo, si caducaron).
  void forget(String videoId) => _cache.remove(videoId);

  static List<MediaLink> _links(Object? list, String label) => [
    for (final m in (list as List? ?? const []).cast<Map>())
      if (m['url'] case final String url)
        MediaLink(
          Uri.parse(url),
          headers: (m['headers'] as Map?)?.cast<String, String>(),
          label: label,
        ),
  ];
}
