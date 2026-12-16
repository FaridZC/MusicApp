import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/features/music/data/youtube_direct_source.dart';

void main() {
  test('elige la lista HLS de solo audio de mejor calidad', () {
    const master = '''
#EXTM3U
#EXT-X-MEDIA:URI="https://m.example/itag/233/index.m3u8",TYPE=AUDIO,GROUP-ID="233",NAME="Default"
#EXT-X-MEDIA:URI="https://m.example/itag/234/index.m3u8",TYPE=AUDIO,GROUP-ID="234",NAME="Default"
#EXT-X-MEDIA:URI="https://m.example/vtt/index.m3u8",TYPE=SUBTITLES,GROUP-ID="vtt"
#EXT-X-STREAM-INF:BANDWIDTH=1,AUDIO="234"
https://m.example/itag/230/index.m3u8
''';
    expect(
      hlsAudioPlaylist(master).toString(),
      'https://m.example/itag/234/index.m3u8',
    );
    expect(hlsAudioPlaylist('#EXTM3U\n'), isNull);
  });
}
