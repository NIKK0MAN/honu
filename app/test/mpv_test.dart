// The iPhone's film engine, with a fake iPhone on the other side.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/playback/engine.dart';
import 'package:honu_mpv/honu_mpv.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('honu/mpv');
  final asked = <MethodCall>[];

  /// What the iPhone says about player 7.
  Future<void> says(String what, [Map<String, Object?> more = const {}]) =>
      messenger.handlePlatformMessage(
        'honu/mpv',
        channel.codec.encodeMethodCall(MethodCall(what, {'id': 7, ...more})),
        (_) {},
      );

  setUp(() {
    asked.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call);
      return switch (call.method) {
        'open' => 7,
        'position' => 12.5,
        'tracks' => 'aid=1',
        _ => null,
      };
    });
    VideoPlayerPlatform.instance = HonuMpv();
  });

  Future<VideoPlayerController> film() async {
    final video = VideoPlayerController.networkUrl(
      Uri.parse('http://films.test/a.mkv'),
      httpHeaders: {'Authorization': 'MediaBrowser Client="Honu", Token="t"'},
    );
    final opening = video.initialize();
    await pumpEventQueue();
    await says('ready', {'duration': 60.0, 'width': 1920.0, 'height': 1080.0});
    await opening;
    return video;
  }

  test('opens, waits for the network, and ends', () async {
    final video = await film();
    final open = asked.firstWhere((c) => c.method == 'open');
    expect((open.arguments as Map)['headers'], {
      'Authorization': 'MediaBrowser Client="Honu", Token="t"',
    });
    expect(video.value.duration, const Duration(minutes: 1));
    expect(video.value.size, const Size(1920, 1080));
    expect(await video.position, const Duration(milliseconds: 12500));
    await says('buffering', {'on': true});
    expect(video.value.isBuffering, isTrue);
    await says('buffering', {'on': false});
    expect(video.value.isBuffering, isFalse);
    await says('completed');
    await pumpEventQueue();
    expect(video.value.isCompleted, isTrue);
    await video.dispose();
    await says('buffering', {'on': true}); // late news of a closed film
  });

  test('a file that won’t open fails', () async {
    final video = VideoPlayerController.networkUrl(
      Uri.parse('http://films.test/a.mkv'),
    );
    final failed = expectLater(video.initialize(), throwsA(anything));
    await pumpEventQueue();
    await says('error', {'message': 'loading failed'});
    await failed;
    expect(video.value.hasError, isTrue);
    await video.dispose();
  });

  test('chooses tracks; says once when subtitles have no font', () async {
    final video = await film();
    asked.clear();
    var unreadable = 0;
    chooseTracks(
      video,
      audio: 1,
      subtitle: 2,
      onUnreadable: () => unreadable++,
    );
    await pumpEventQueue();
    expect(
      [for (final c in asked) (c.method, (c.arguments as Map)['track'])],
      [('audio', 1), ('subtitle', 2), ('tracks', null)],
    );
    await says('unreadable');
    await says('unreadable');
    expect(unreadable, 1);

    asked.clear();
    chooseTracks(video, subtitleFile: 'http://films.test/a.ass');
    chooseTracks(video);
    await pumpEventQueue();
    expect((asked[0].arguments as Map)['url'], 'http://films.test/a.ass');
    expect(asked[2].method, 'subtitle');
    expect((asked[2].arguments as Map)['track'], isNull, reason: 'none');
    await says('unreadable'); // of the ones before
    expect(unreadable, 1);
    await video.dispose();
  });
}
