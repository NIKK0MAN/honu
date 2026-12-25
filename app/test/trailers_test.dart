import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/playback/trailers.dart';

void main() {
  test('YouTube playlist trimmed to 1080p H.264 and its soundtrack', () {
    const master = '''#EXTM3U
#EXT-X-INDEPENDENT-SEGMENTS
#EXT-X-MEDIA:URI="https://a/233",TYPE=AUDIO,GROUP-ID="233",NAME="Low",DEFAULT=YES
#EXT-X-MEDIA:URI="https://a/234",TYPE=AUDIO,GROUP-ID="234",NAME="High",DEFAULT=YES,YT-EXT-AUDIO-CONTENT-ID="en"
#EXT-X-STREAM-INF:BANDWIDTH=388284,CODECS="avc1.4D4015,mp4a.40.5",RESOLUTION=426x240,AUDIO="233"
https://v/240
#EXT-X-STREAM-INF:BANDWIDTH=3740409,CODECS="avc1.640028,mp4a.40.2",RESOLUTION=1920x1080,AUDIO="234"
https://v/1080avc
#EXT-X-STREAM-INF:BANDWIDTH=1783844,CODECS="vp09.00.40.08,mp4a.40.2",RESOLUTION=1920x1080,AUDIO="234"
https://v/1080vp9
#EXT-X-STREAM-INF:BANDWIDTH=9000000,CODECS="avc1.640033,mp4a.40.2",RESOLUTION=3840x2160,AUDIO="234"
https://v/2160
''';
    final out = trimHls(master)!;
    expect(out, contains('https://v/1080avc'));
    expect(out, isNot(contains('https://v/240')));
    expect(out, isNot(contains('vp09')), reason: 'H.264 only (hardware)');
    expect(out, isNot(contains('2160')), reason: 'no more than 1080p');
    expect(out, contains('https://a/234'), reason: 'its own soundtrack');
    expect(out, isNot(contains('https://a/233')));
    expect(out.startsWith('#EXTM3U'), isTrue);
    expect(trimHls('#EXTM3U\n'), isNull);
  });

  test("subtitles: the video's own first, else automatic English", () {
    final own = trailerSubtitles({
      'subtitles': {
        'en': [
          {'ext': 'json3', 'name': 'English', 'url': 'j'},
          {'ext': 'vtt', 'url': 'v'},
        ],
        'live_chat': [
          {'ext': 'vtt', 'url': 'chat'},
        ],
      },
    });
    expect(own, [(name: 'English', url: 'v')]);
    final auto = trailerSubtitles({
      'automatic_captions': {
        'en': [
          {'ext': 'srt', 'name': 'English', 'url': 's'},
        ],
        'fr': [
          {'ext': 'vtt', 'url': 'f'},
        ],
      },
    });
    expect(auto, [(name: 'English (automatic)', url: 's')]);
  });
}
