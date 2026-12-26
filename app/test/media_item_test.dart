import 'package:honu/features/details/person_page.dart';
import 'package:honu/ui/pod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';

MediaItem _film(Map<String, Object?> video) => MediaItem({
  'Id': 'f',
  'Type': 'Movie',
  'MediaSources': [
    {
      'MediaStreams': [
        {'Type': 'Video', ...video},
      ],
    },
  ],
});

void main() {
  test('quality label follows the server, then width or height', () {
    expect(
      _film({'Width': 1440, 'Height': 1080, 'DisplayTitle': '1080p H264 SDR'})
          .videoLabel,
      '1080p',
    );
    expect(_film({'Width': 1920, 'Height': 800}).videoLabel, '1080p');
    expect(_film({'Width': 1440, 'Height': 1080}).videoLabel, '1080p');
    expect(_film({'Width': 1280, 'Height': 536}).videoLabel, '720p');
    expect(
      _film({'Width': 3840, 'Height': 1600, 'VideoRange': 'HDR'}).videoLabel,
      '4K HDR',
    );
  });

  test('a book\'s ISBN and publisher, a film\'s director', () {
    final book = MediaItem({
      'Id': 'b',
      'Type': 'Book',
      'ProviderIds': {'ISBN': '9781613745618'},
      'Studios': [
        {'Name': 'Lawrence Hill Books'},
      ],
    });
    expect(book.isbn, '9781613745618');
    expect(book.studios, ['Lawrence Hill Books']);
    final film = MediaItem({
      'Id': 'f',
      'Type': 'Movie',
      'People': [
        {'Id': 'g', 'Name': 'Gil Junger', 'Type': 'Director'},
        {'Name': 'Kirsten Smith', 'Type': 'Writer'},
      ],
    });
    expect(film.directors.single.name, 'Gil Junger');
    expect(MediaItem({'Id': 'x'}).isbn, isNull);
  });

  test('device names garbled on the way in are repaired', () {
    expect(
      repairText('Alex\u00e2\u0080\u0099s MacBook Pro'),
      'Alex\u2019s MacBook Pro',
    );
    expect(repairText('Living room'), 'Living room');
    expect(repairText('Café'), 'Café', reason: 'not repairable: left as is');
  });

  test('overview: HTML becomes plain text, every entity decoded', () {
    String? overview(String text) => MediaItem({'Overview': text}).overview;
    expect(
      overview('<p>It&rsquo;s here.&#160;Now</p><p>Q&amp;A &lt;3</p>'),
      "It\u2019s here. Now\nQ&A <3",
    );
    expect(overview('Tom &amp; Jerry'), 'Tom & Jerry', reason: 'no tags');
    expect(overview('Plain'), 'Plain');
  });

  test('Apple’s song address: the file if Apple plays it, else AAC as HLS', () {
    final jf = Jellyfin('http://srv', deviceId: 'd', token: 't', userId: 'u');
    final q = Uri.parse(
      jf.appleAudioUrl(MediaItem({'Id': 's', 'Type': 'Audio'})),
    );
    expect(q.path, '/Audio/s/universal');
    expect(q.queryParameters['api_key'], 't');
    expect(q.queryParameters['Container'], contains('flac'));
    expect(q.queryParameters['TranscodingProtocol'], 'hls');
    expect(q.queryParameters['AudioCodec'], 'aac');
    // Full quality: a FLAC's ~1,000 kbps is under the cap.
    expect(
      int.parse(q.queryParameters['MaxStreamingBitrate']!),
      greaterThan(10000000),
    );
  });

  test('lengths, years and roles read one way', () {
    String length(int minutes) => shortLength(Duration(minutes: minutes));
    expect([length(48), length(60), length(126)], ['48 min', '1h', '2h 6m']);

    MediaItem of(String type, int year, [String? status]) =>
        MediaItem({'Type': type, 'ProductionYear': year, 'Status': ?status});
    expect(of('Series', 2022, 'Continuing').years, '2022 – now');
    expect(of('Book', 101).year, isNull, reason: "a file's nonsense");
    expect(of('Book', 1965).year, 1965);

    MediaItem by(List<String> roles) => MediaItem({
      'People': [
        for (final r in roles) {'Id': 'p', 'Type': r},
        {'Id': 'other', 'Type': 'Writer'},
      ],
    });
    expect(personRoles('p', null), 'Actor');
    expect(personTitles('Actor, Director'), 'Appears in');
    expect(personTitles('Director, Writer'), 'Worked on');
    expect(
      personRoles('p', [
        by(['Director']),
        by(['Director', 'Actor']),
        by(['Producer']),
      ]),
      'Director, Actor',
    );
  });

  test('pictures are asked for as WebP, but not one the system shows', () {
    final jf = Jellyfin('http://h', deviceId: 'd');
    const cover = ('a', 'Primary', 't');
    expect(jf.imageUrl(cover, maxWidth: 480), contains('format=Webp'));
    expect(
      jf.imageUrl(cover, maxWidth: 600, jpeg: true),
      isNot(contains('Webp')),
    );
  });

  test('libraries follow the tabs, whatever order the server sends', () {
    Library lib(String name, String? type) =>
        (id: name, name: name, collectionType: type);
    final shown = shownLibraries([
      lib('Books', 'books'),
      lib('Collections', 'boxsets'),
      lib('Kids', 'movies'),
      lib('Movies', 'movies'),
      lib('Music', 'music'),
      lib('Shows', 'tvshows'),
    ]);
    expect(
      [for (final l in shown) l.name],
      ['Kids', 'Movies', 'Shows', 'Music', 'Books'],
    );
  });
}
