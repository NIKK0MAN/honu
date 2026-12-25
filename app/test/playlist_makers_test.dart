// Who made a playlist (its owner, plus a count of the other editors), and
// the songs' format in an album's pod.
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/music/album_page.dart';
import 'package:honu/features/music/playlist_makers.dart';

MediaItem song(Map<String, Object> extra) =>
    MediaItem({'Id': 's', 'Type': 'Audio', ...extra});

void main() {
  test('the owner, then a count of the other editors', () {
    expect(const PlaylistMakers('ALEX', []).line, 'ALEX');
    expect(const PlaylistMakers('ALEX', ['Ana', 'Bo']).line, 'ALEX +2');
  });

  test('a song\'s format: its codec, else its container', () {
    Map<String, Object> audio(String codec) => {
      'MediaStreams': [
        {'Type': 'Audio', 'Codec': codec},
      ],
    };
    // An .m4a is AAC or ALAC: the codec says which.
    expect(song({'Container': 'm4a', ...audio('alac')}).audioFormat, 'ALAC');
    expect(song({'Container': 'm4a', ...audio('aac')}).audioFormat, 'AAC');
    expect(song({'Container': 'flac', ...audio('flac')}).audioFormat, 'FLAC');
    expect(
      song({'Container': 'wav', ...audio('pcm_s16le')}).audioFormat,
      'WAV',
    );
    expect(song({'Container': 'ogg', ...audio('opus')}).audioFormat, 'Opus');
    // No streams: the container.
    expect(song({'Container': 'mp3'}).audioFormat, 'MP3');
    expect(song({}).audioFormat, isNull);
  });

  test('an album\'s formats: one, two, or Mixed', () {
    final flac = song({'Container': 'flac'});
    final mp3 = song({'Container': 'mp3'});
    final ogg = song({'Container': 'ogg'});
    expect(songFormats([flac, flac]), 'FLAC');
    expect(songFormats([flac, mp3, flac]), 'FLAC/MP3');
    expect(songFormats([flac, mp3, ogg]), 'Mixed');
    expect(songFormats([song({})]), isNull);
  });
}
