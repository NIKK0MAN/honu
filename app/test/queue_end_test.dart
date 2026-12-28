// The end of the music queue: the music clears (mini player gone, lock
// screen cleared) and Now Playing closes itself on the phone and on the
// TV/desktop, leaving anything opened over it. Repeat carries on.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/playback/music.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/core/session/settings.dart';
import 'package:honu/features/music/album_page.dart';
import 'package:honu/features/onboarding/services.dart';
import 'package:honu/phone/phone_now_playing.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// A player whose song can be ended ([end]: the newest one finishes).
class _FakeAudio extends VideoPlayerPlatform with MockPlatformInterfaceMixin {
  var opened = 0;

  /// Songs wait here to open, while set (a slow server).
  Completer<void>? slow;
  final played = <int>[];

  /// Songs (by their address) that don't open.
  bool Function(String uri)? fails;
  final _uris = <int, String>{};
  var at = Duration.zero; // how far songs have played
  var _id = 0;
  final _events = <int, StreamController<VideoEvent>>{};

  void end() =>
      _events[_id]!.add(VideoEvent(eventType: VideoEventType.completed));

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource d) async {
    opened++;
    final id = ++_id;
    _events[id] = StreamController<VideoEvent>();
    _uris[id] = d.uri ?? '';
    return id;
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions o) =>
      create(o.dataSource);
  @override
  Stream<VideoEvent> videoEventsFor(int id) {
    if (fails?.call(_uris[id]!) ?? false) {
      return Stream.error(PlatformException(code: 'open', message: 'no'));
    }
    (slow?.future ?? Future<void>.value()).then(
      (_) => _events[id]!.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(minutes: 3),
          size: Size.zero,
        ),
      ),
    );
    return _events[id]!.stream;
  }

  @override
  Future<void> play(int id) async => played.add(id);
  @override
  Future<void> pause(int id) async {}
  @override
  Future<void> seekTo(int id, Duration to) async {}
  @override
  Future<Duration> getPosition(int id) async => at;
  @override
  Future<void> setLooping(int id, bool l) async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<void> setVolume(int id, double v) async {}
  @override
  Future<void> setPlaybackSpeed(int id, double s) async {}
  @override
  Future<void> dispose(int id) async {}
  @override
  Widget buildView(int id) => const SizedBox();
  @override
  Widget buildViewWithOptions(VideoViewOptions o) => const SizedBox();
}

class _NoVault implements TokenVault {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String token) async {}
  @override
  Future<void> delete(String key) async {}
}

Jellyfin _jf() =>
    Jellyfin('http://127.0.0.1:9', deviceId: 'd', token: 't', userId: 'u');

final _songs = [
  for (final (i, n) in ['Morning Fog', 'Lily Pads'].indexed)
    MediaItem({'Id': 't$i', 'Type': 'Audio', 'Name': n}),
];

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('the end of the queue clears it; repeat carries on', (t) async {
    final audio = _FakeAudio();
    VideoPlayerPlatform.instance = audio;
    final jf = _jf();
    final music = MusicPlayer();
    Future<void> settle() => t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    Future<void> end() async {
      audio.end();
      await settle();
    }

    await t.runAsync(() => music.play(jf, _songs, here: true));
    await settle();
    await end();
    expect(music.current?.name, 'Lily Pads', reason: 'on to the next');
    // Paused, it stays.
    music.pause();
    await settle();
    expect(music.active, isTrue, reason: 'a paused song stays');
    music.resume();
    await end();
    expect(music.active, isFalse, reason: 'the queue ran out');
    expect(music.queue, isEmpty);

    // Repeat one: the same song again.
    await t.runAsync(() => music.play(jf, _songs, here: true));
    await settle();
    music.repeat = MusicRepeat.one;
    final before = audio.opened;
    await end();
    expect(music.index, 0);
    expect(audio.opened, before + 1, reason: 'opened again');
    expect(music.active, isTrue);

    // Repeat all: the last song's end starts the queue over.
    music.repeat = MusicRepeat.all;
    music.jumpTo(1);
    await settle();
    await end();
    expect(music.index, 0);
    expect(music.active, isTrue);

    // Next on the last song: over too, or round again on repeat all.
    music.jumpTo(1);
    await settle();
    music.next();
    await settle();
    expect(music.index, 0);
    music.repeat = MusicRepeat.off;
    music.jumpTo(1);
    await settle();
    music.next();
    await settle();
    expect(music.active, isFalse, reason: 'next past the last ends it');
    jf.close();
  });

  testWidgets('hosting a jam, the end keeps the pod; a song added plays', (
    t,
  ) async {
    final audio = _FakeAudio();
    VideoPlayerPlatform.instance = audio;
    final jf = _jf();
    final music = MusicPlayer()..holdAtEnd = () => true;
    Future<void> settle() => t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );

    await t.runAsync(() => music.play(jf, [_songs[0]], here: true));
    await settle();
    audio.end();
    await settle();
    expect(music.active, isTrue, reason: 'the pod stays for the jam');
    expect(music.current?.name, 'Morning Fog');
    // A friend adds a song: it plays straight away.
    final before = audio.opened;
    music.addToQueue(jf, [_songs[1]]);
    await settle();
    expect(music.current?.name, 'Lily Pads');
    expect(audio.opened, before + 1);
    // Next past the last: held too, not cleared.
    music.next();
    await settle();
    expect(music.active, isTrue);
    expect(music.playing, isFalse);
    // The last song played again: an added one waits its turn.
    music.toggle();
    await settle();
    music.addToQueue(jf, [_songs[0]]);
    await settle();
    expect(music.current?.name, 'Lily Pads');
    music.next();
    await settle();
    // The jam over: the end clears it again.
    music.holdAtEnd = null;
    music.next();
    await settle();
    expect(music.active, isFalse);
    jf.close();
  });

  test('the seek ring waits for a song behind it, but follows a move', () {
    const song = Duration(seconds: 100);
    expect(seekRing(.015, .002, song), .015); // ran on, the song stalled
    expect(seekRing(.015, .016, song), .016);
    expect(seekRing(.5, .1, song), .1); // moved back
  });

  test('a slow song is the current one at once, and can be paused', () async {
    final audio = _FakeAudio()..slow = Completer();
    VideoPlayerPlatform.instance = audio;
    final jf = _jf();
    final music = MusicPlayer();
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 30));
    await music.play(jf, _songs, here: true, wait: false);
    expect(music.current?.name, 'Morning Fog');
    expect(music.starting, isTrue);
    expect(music.playing, isFalse);
    // Skipped while opening: only the second one plays.
    music.next();
    audio.slow!.complete();
    await settle();
    expect(music.current?.name, 'Lily Pads');
    expect(music.playing, isTrue);
    expect(audio.played, [2]);
    // Told to play, nothing heard yet: still on its way.
    expect(music.starting, isTrue);
    audio.at = const Duration(milliseconds: 200);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(music.starting, isFalse);
    // Paused while opening: it opens, but doesn't start.
    audio.slow = Completer();
    music.previous();
    expect(music.starting, isTrue);
    music.toggle();
    expect(music.starting, isFalse);
    audio.slow!.complete();
    await settle();
    expect(music.playing, isFalse);
    expect(audio.played, [2]);
    music.toggle();
    await settle();
    expect(music.playing, isTrue);
    await music.stop();
    jf.close();
  });

  for (final there in [false, true]) {
    testWidgets('the next song won\'t open, the server '
        '${there ? 'there: passed over' : 'away: tried again'}', (t) async {
      final audio = _FakeAudio();
      VideoPlayerPlatform.instance = audio;
      final server = (await t.runAsync(
        () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      ))!;
      server.listen((r) {
        if (there) {
          r.response.write('{"Id":"s","ServerName":"S","Version":"12"}');
        } else {
          r.response.statusCode = 503;
        }
        r.response.close();
      });
      final jf = Jellyfin(
        'http://127.0.0.1:${server.port}',
        deviceId: 'd',
        token: 't',
        userId: 'u',
      );
      Future<void> settle() async {
        for (var i = 0; i < 5; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump(const Duration(milliseconds: 20));
        }
      }

      final music = MusicPlayer();
      final three = [
        ..._songs,
        MediaItem({'Id': 't2', 'Type': 'Audio', 'Name': 'Reeds'}),
      ];
      unawaited(music.play(jf, three, here: true));
      await settle();
      expect(music.playing, isTrue);
      audio.fails = (uri) => uri.contains('t1');
      audio.end();
      await settle();
      expect(music.current?.name, 'Lily Pads');
      expect(music.playing, isFalse);
      for (var i = 0; i < 3; i++) {
        await t.pump(const Duration(seconds: 5));
        await settle();
      }
      if (!there) {
        expect(music.current?.name, 'Lily Pads', reason: 'keeps its place');
        audio.fails = null; // back
        await t.pump(const Duration(seconds: 5));
        await settle();
      }
      expect(music.current?.name, there ? 'Reeds' : 'Lily Pads');
      expect(music.playing, isTrue);
      // The last one won't play: the queue ends, as after any last song.
      if (there) {
        unawaited(music.play(jf, _songs, here: true));
        await settle();
        audio.end();
        for (var i = 0; i < 3; i++) {
          await settle();
          await t.pump(const Duration(seconds: 5));
        }
        expect(music.active, isFalse);
      }
      await music.stop();
      await settle();
      jf.close();
      await t.runAsync(() => server.close(force: true));
    });
  }

  testWidgets('phone Now Playing closes, leaving a page opened over it', (
    t,
  ) async {
    phoneLayout = desktopLayout = true;
    addTearDown(() => phoneLayout = desktopLayout = false);
    t.view.physicalSize = const Size(402, 874);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final audio = _FakeAudio();
    VideoPlayerPlatform.instance = audio;
    final jf = _jf();
    final music = MusicPlayer();
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        theme: honuTheme(),
        home: const Text('Home'),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    // Alone: the queue ends and the page closes.
    await t.runAsync(() => music.play(jf, [_songs[0]], here: true));
    openPhoneNowPlaying(nav.currentContext!, music);
    await settle();
    expect(find.byType(PhoneNowPlaying), findsOneWidget);
    audio.end();
    await settle();
    expect(find.byType(PhoneNowPlaying, skipOffstage: false), findsNothing);
    expect(find.text('Home'), findsOneWidget);

    // A page opened over it (its album, a sheet) stays; Now Playing goes.
    await t.runAsync(() => music.play(jf, [_songs[0]], here: true));
    openPhoneNowPlaying(nav.currentContext!, music);
    await settle();
    nav.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Text('Over')),
    );
    await settle();
    audio.end();
    await settle();
    expect(find.byType(PhoneNowPlaying, skipOffstage: false), findsNothing);
    expect(find.text('Over'), findsOneWidget);
    nav.currentState!.pop();
    await settle();
    expect(find.text('Home'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.runAsync(music.stop);
    jf.close();
  });

  testWidgets('TV/desktop Now Playing closes when the queue ends', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final audio = _FakeAudio();
    VideoPlayerPlatform.instance = audio;
    final jf = _jf();
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final music = MusicPlayer();
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      HonuServices(
        store: ProfileStore(dir, _NoVault()),
        settings: HonuSettings(dir),
        music: music,
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          navigatorKey: nav,
          theme: honuTheme(),
          home: const Text('Home'),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await t.runAsync(() => music.play(jf, _songs, here: true));
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => AlbumPage(
          jellyfin: jf,
          album: MediaItem({'Id': 't0', 'Type': 'Audio', 'Name': 'Fog'}),
          queueOnly: true,
        ),
      ),
    );
    await settle();
    expect(find.byType(AlbumPage), findsOneWidget);
    // Moving between songs keeps it open.
    audio.end();
    await settle();
    expect(music.current?.name, 'Lily Pads');
    expect(find.byType(AlbumPage), findsOneWidget);
    audio.end();
    await settle();
    expect(find.byType(AlbumPage, skipOffstage: false), findsNothing);
    expect(find.text('Home'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    jf.close();
  });
}
