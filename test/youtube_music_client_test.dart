import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/features/music/data/youtube_music_client.dart';

Map<String, dynamic> _runs(String t) => {
  'runs': [
    {'text': t},
  ],
};

Map<String, dynamic> _thumb(String url) => {
  'musicThumbnailRenderer': {
    'thumbnail': {
      'thumbnails': [
        {'url': url},
      ],
    },
  },
};

Map<String, dynamic> _listItem({
  required List<String> cols,
  String? videoId,
  String? browseId,
  String? duration,
}) => {
  'musicResponsiveListItemRenderer': {
    'thumbnail': _thumb('https://yt3.googleusercontent.com/x=w60-h60-l90-rj'),
    'flexColumns': [
      for (final c in cols)
        {
          'musicResponsiveListItemFlexColumnRenderer': {'text': _runs(c)},
        },
    ],
    'fixedColumns': [
      if (duration != null)
        {
          'musicResponsiveListItemFixedColumnRenderer': {
            'text': _runs(duration),
          },
        },
    ],
    'playlistItemData': ?(videoId == null ? null : {'videoId': videoId}),
    'navigationEndpoint': ?(browseId == null
        ? null
        : {
            'browseEndpoint': {'browseId': browseId},
          }),
  },
};

Map<String, dynamic> _shelf(List<Map<String, dynamic>> items) => {
  'contents': {
    'sectionListRenderer': {
      'contents': [
        {
          'musicShelfRenderer': {'contents': items},
        },
      ],
    },
  },
};

void main() {
  test('canciones: título, artista y duración', () {
    final songs = YoutubeMusicClient.parseSearch(
      _shelf([
        _listItem(
          cols: ['Soy Peor', 'Bad Bunny • Soy Peor • 4:18', '1396 M'],
          videoId: 'De7tGWrL9Sg',
        ),
        _listItem(cols: ['Sin id', 'X • 1:00']),
      ]),
      'music_songs',
    );
    expect(songs, hasLength(1));
    expect(songs.first['id'], 'De7tGWrL9Sg');
    expect(songs.first['title'], 'Soy Peor');
    expect(songs.first['artist'], 'Bad Bunny');
    expect(songs.first['duration'], 258);
    expect(songs.first['thumb'], contains('googleusercontent'));
  });

  test('artistas y álbumes', () {
    final artists = YoutubeMusicClient.parseSearch(
      _shelf([
        _listItem(cols: ['Bad Bunny', 'Artista • 148 M'], browseId: 'UCabc'),
      ]),
      'music_artists',
    );
    expect(artists.single['name'], 'Bad Bunny');
    expect(artists.single['id'], 'UCabc');

    final albums = YoutubeMusicClient.parseSearch(
      _shelf([
        _listItem(
          cols: ['Un Verano Sin Ti', 'Álbum • Bad Bunny • 2022'],
          browseId: 'MPREb_x',
        ),
        _listItem(cols: ['Lista', 'Lista • Alguien'], browseId: 'VLPL1'),
      ]),
      'music_albums',
    );
    expect(albums.single['id'], 'MPREb_x');
    expect(albums.single['artist'], 'Bad Bunny');
  });

  test('canciones de un álbum con el artista del álbum', () {
    final tracks = YoutubeMusicClient.parseAlbumTracks({
      'header': {
        'musicResponsiveHeaderRenderer': {
          'title': _runs('Un Verano Sin Ti'),
          'straplineTextOne': _runs('Bad Bunny'),
          'thumbnail': _thumb('https://yt3.googleusercontent.com/a=w544'),
        },
      },
      ..._shelf([
        _listItem(cols: ['Moscow Mule', ''], videoId: 'v1', duration: '4:06'),
      ]),
    });
    expect(tracks.single['artist'], 'Bad Bunny');
    expect(tracks.single['duration'], 246);
  });

  test('radio y sugerencias', () {
    final radio = YoutubeMusicClient.parseRadio({
      'x': [
        {
          'playlistPanelVideoRenderer': {
            'videoId': 'v2',
            'title': _runs('Amorfoda'),
            'longBylineText': _runs('Bad Bunny • Amorfoda • 2018'),
            'lengthText': _runs('2:34'),
            'thumbnail': {
              'thumbnails': [
                {'url': 'https://yt3.googleusercontent.com/b=w60'},
              ],
            },
          },
        },
      ],
    });
    expect(radio.single['artist'], 'Bad Bunny');
    expect(radio.single['duration'], 154);

    final s = YoutubeMusicClient.parseSuggestions({
      'contents': [
        {
          'searchSuggestionRenderer': {
            'suggestion': {
              'runs': [
                {'text': 'bad bu'},
                {'text': 'nny'},
              ],
            },
          },
        },
      ],
    });
    expect(s, ['bad bunny']);
  });
}
