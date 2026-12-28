// The player with a fake video engine and a fake Jellyfin server.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/jellyfin/live.dart';
import 'package:honu/core/playback/parties.dart';
import 'package:honu/core/playback/remote.dart';
import 'package:honu/core/playback/sync_play.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/core/session/settings.dart';
import 'package:honu/features/onboarding/services.dart';
import 'package:honu/features/player/party_corner.dart';
import 'package:honu/features/player/player_page.dart';
import 'package:honu/phone/phone_ui.dart' show PhoneLoading;
import 'package:honu/ui/controls.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/plastic.dart';
import 'package:honu/ui/pod.dart';
import 'package:honu/ui/reload_on_save.dart' show userDataChanged;
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Plays nothing; reports a 60-minute 1080p file and tracks position.
class _FakeVideo extends VideoPlayerPlatform with MockPlatformInterfaceMixin {
  var _events = StreamController<VideoEvent>();

  /// Never gets as far as playing (a broken file, a dead server).
  bool stuck = false;

  /// Players made and not closed.
  final open = <int>{};
  var _made = 0;
  Duration position = Duration.zero;
  bool playing = false;

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource dataSource) async {
    uri = dataSource.uri;
    _events = StreamController<VideoEvent>(); // each player its own events
    position = Duration.zero;
    open.add(++_made);
    return _made;
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) =>
      create(options.dataSource);

  /// What the player was asked to open.
  String? uri;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    if (stuck) return _events.stream;
    final events = _events;
    scheduleMicrotask(
      () => events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(minutes: 60),
          size: const Size(1920, 1080),
        ),
      ),
    );
    return _events.stream;
  }

  @override
  Future<void> play(int playerId) async => playing = true;
  @override
  Future<void> pause(int playerId) async => playing = false;
  @override
  Future<void> seekTo(int playerId, Duration to) async => position = to;
  @override
  Future<Duration> getPosition(int playerId) async => position;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      this.speed = speed;
  double speed = 1;
  @override
  Future<void> dispose(int playerId) async => open.remove(playerId);
  @override
  Widget buildView(int playerId) => const SizedBox();
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

/// Plays by a clock: a jump takes [load] to land, sound and picture start a
/// little late, and it says where it is a picture at a time.
class _MovingVideo extends _FakeVideo {
  _MovingVideo(this.now, this.load, {required this.saysAtOnce});
  final DateTime Function() now;
  final Duration load;

  /// As the iPhone's player: a jump is "done" before it has landed.
  final bool saysAtOnce;
  int jumps = 0, pauses = 0;
  double volume = 1;
  Duration _from = Duration.zero;
  DateTime? _since;

  @override
  Duration get position {
    final since = _since;
    if (since == null || !playing || now().isBefore(since)) return _from;
    final ms = _from + now().difference(since) * speed;
    return ms - Duration(milliseconds: ms.inMilliseconds % 41);
  }

  @override
  set position(Duration to) => _from = to;

  void _again([Duration after = Duration.zero]) {
    final at = position, since = _since;
    _from = at;
    final next = now().add(after);
    _since = since != null && since.isAfter(next) ? since : next;
  }

  @override
  Future<void> play(int playerId) async {
    if (playing) return;
    _again(const Duration(milliseconds: 150));
    playing = true;
  }

  @override
  Future<void> pause(int playerId) async {
    if (playing) pauses++;
    _again();
    playing = false;
  }

  @override
  Future<void> seekTo(int playerId, Duration to) async {
    jumps++;
    _from = to;
    _since = now().add(load);
    if (!saysAtOnce) await Future<void>.delayed(load);
  }

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {
    _again();
    this.speed = speed;
  }

  @override
  Future<void> setVolume(int playerId, double volume) async =>
      this.volume = volume;
}

final _reports = <String, Map>{};
Map? _askedHow;
final _played = <String>[];
var _parties = const <Map>[];

/// What was asked of the watch party's group.
final _group = <(String, String)>[];

/// PlaybackInfo waits for it (a slow server).
Completer<void>? _slow;
Map<String, String>? _askedQuery;

/// Where the server says credits start (null: it doesn't know).
Duration? _credits;

Future<HttpServer> _fakeServer() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final body = await utf8.decoder.bind(req).join();
    if (req.uri.path.startsWith('/SyncPlay/')) {
      _group.add((req.uri.path, body));
    }
    if (req.uri.path.endsWith('/PlaybackInfo')) await _slow?.future;
    if (req.uri.path.startsWith('/Sessions/Playing')) {
      _reports[req.uri.path] = jsonDecode(body) as Map;
    }
    if (req.uri.path == '/Shows/s1/Episodes') {
      req.response.write(
        jsonEncode({
          'Items': [
            {'Id': 'e24', 'Type': 'Episode', 'Name': 'The Lighthouse'},
            {'Id': 'e25', 'Type': 'Episode', 'Name': 'Undertow'},
          ],
        }),
      );
    }
    if (req.uri.path.endsWith('/Subtitles/3/0/Stream.vtt')) {
      req.response.write(
        'WEBVTT\n\n00:20:59.000 --> 00:21:30.000\n<i>Hello from the reef</i>\n',
      );
    }
    if (req.uri.path == '/HonuSocial/Parties') {
      req.response.write(jsonEncode(_parties));
    }
    if (req.uri.path == '/Items/c9') {
      req.response.write(
        jsonEncode({
          'Id': 'c9',
          'Type': 'Movie',
          'Name': 'Chaptered',
          'Chapters': [
            {'StartPositionTicks': 0, 'Name': 'Act One'},
            {'StartPositionTicks': 18000000000, 'Name': 'Act Two'},
          ],
        }),
      );
    }
    if (req.uri.path == '/MediaSegments/i7') {
      // An intro from 0:30 to 1:30 (Intro Skipper's mark).
      req.response.write(
        jsonEncode({
          'Items': [
            {'Type': 'Intro', 'StartTicks': 300000000, 'EndTicks': 900000000},
          ],
        }),
      );
    } else if (req.uri.path.startsWith('/MediaSegments')) {
      req.response.write(
        jsonEncode({
          'Items': [
            if (_credits case final at?)
              {
                'Type': 'Outro',
                'StartTicks': at.inMicroseconds * 10,
                'EndTicks': 36000000000,
              },
          ],
        }),
      );
    }
    _played.add(req.uri.path);
    if (req.uri.path.endsWith('/PlaybackInfo')) {
      final ask = _askedHow = jsonDecode(body) as Map;
      _askedQuery = req.uri.queryParameters;
      // Like Jellyfin: over the cap, no direct play, an HLS conversion.
      final capped = (ask['MaxStreamingBitrate'] as int) < 50000000;
      req.response.write(
        jsonEncode({
          'PlaySessionId': 'ps1',
          'MediaSources': [
            {
              'Id': 'src1',
              'SupportsDirectPlay': !capped,
              if (capped) 'TranscodingUrl': '/videos/e24/master.m3u8?x=1',
              'DefaultAudioStreamIndex': 2,
              'DefaultSubtitleStreamIndex': 3,
              'MediaStreams': [
                {'Index': 0, 'Type': 'Video'},
                {'Index': 1, 'Type': 'Audio', 'DisplayTitle': 'Japanese'},
                {'Index': 2, 'Type': 'Audio', 'DisplayTitle': 'English'},
                {
                  'Index': 3,
                  'Type': 'Subtitle',
                  'DisplayTitle': 'English SRT',
                  'IsTextSubtitleStream': true,
                },
                {
                  'Index': 4,
                  'Type': 'Subtitle',
                  'DisplayTitle': 'English PGS',
                  'IsTextSubtitleStream': false,
                },
              ],
            },
          ],
        }),
      );
    }
    await req.response.close();
  });
  return server;
}

void main() {
  setUpAll(() async {
    for (final (family, file) in const [
      ('DM Sans', 'DMSans-Variable'),
      ('DM Mono', 'DMMono-Regular'),
    ]) {
      final font = await File('assets/fonts/$file.ttf').readAsBytes();
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(font)))).load();
    }
  });
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('Next episode keeps the phone sideways', (t) async {
    phoneLayout = true;
    addTearDown(() => phoneLayout = false);
    t.view.physicalSize = t.view.display.size = const Size(844, 390);
    t.view.devicePixelRatio = t.view.display.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(t.view.display.reset);
    final turns = <List<Object?>>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          turns.add(call.arguments as List<Object?>);
        }
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    VideoPlayerPlatform.instance = _FakeVideo();
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    MediaItem episode(String id) => MediaItem({'Id': id, 'Type': 'Episode'});
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        theme: honuTheme(),
        home: PlayerPage(jellyfin: jf, item: episode('e24')),
      ),
    );
    // As Next episode does: the next player replaces this one.
    nav.currentState!.pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PlayerPage(jellyfin: jf, item: episode('e24')),
      ),
    );
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(turns.last, isNot(contains('DeviceOrientation.portraitUp')));
    // Leaving the last player: upright again.
    await t.pumpWidget(const SizedBox());
    expect(turns.last, ['DeviceOrientation.portraitUp']);
    jf.close();
    await t.runAsync(server.close);
  });

  testWidgets('a party plays on while someone joins; a real pause pauses', (
    t,
  ) async {
    final video = _FakeVideo();
    VideoPlayerPlatform.instance = video;
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final live = StreamController<RemoteCommand>.broadcast(sync: true);
    parties.attach(jf, live.stream);
    void tell(String type, Object data) => live.add((
      type: 'SyncPlayGroupUpdate',
      data: {'GroupId': 'g1', 'Type': type, 'Data': data},
    ));
    void say(String command, Duration at) => live.add((
      type: 'SyncPlayCommand',
      data: {
        'GroupId': 'g1',
        'Command': command,
        'When': DateTime.now().toUtc().toIso8601String(),
        'PositionTicks': at.inMicroseconds * 10,
        'PlaylistItemId': 'pl1',
      },
    ));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 20));
      }
    }

    tell('GroupJoined', {'GroupId': 'g1'});
    tell('PlayQueue', {
      'Playlist': [
        {'ItemId': 'm1', 'PlaylistItemId': 'pl1'},
      ],
      'PlayingItemIndex': 0,
    });
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: PlayerPage(
          jellyfin: jf,
          item: MediaItem({'Id': 'm1', 'Type': 'Movie'}),
        ),
      ),
    );
    await settle();
    expect(video.playing, isFalse, reason: 'the group says when');
    const at = Duration(minutes: 5);
    say('Unpause', at);
    await settle();
    expect(video.playing, isTrue);

    // Someone joins: the server pauses, then plays on a little behind.
    video.position = at + const Duration(seconds: 1);
    tell('UserJoined', 'Mika');
    say('Pause', at);
    await settle();
    expect(video.playing, isTrue, reason: 'no pause seen');
    say('Unpause', at);
    await settle();
    expect(video.playing, isTrue);
    expect(video.position, at + const Duration(seconds: 1), reason: 'no jump');

    // A moment's buffering is nobody else's business.
    _played.clear();
    for (final type in [
      VideoEventType.bufferingStart,
      VideoEventType.bufferingEnd,
    ]) {
      video._events.add(VideoEvent(eventType: type));
      await settle();
    }
    expect(_played, isNot(contains('/SyncPlay/Buffering')));

    say('Pause', at);
    await settle();
    expect(video.playing, isFalse, reason: 'someone paused');

    // An app that has everyone wait: the pause comes after all.
    say('Unpause', at);
    await settle();
    await t.pump(const Duration(milliseconds: 1300));
    tell('UserJoined', 'Mika');
    say('Pause', at);
    await settle();
    expect(video.playing, isTrue);
    await t.pump(const Duration(seconds: 2));
    await settle();
    expect(video.playing, isFalse);

    // Starting a party here: the film plays on while the group is made.
    say('Unpause', at);
    await settle();
    await t.pump(const Duration(milliseconds: 1300));
    parties.starting = true;
    tell('PlayQueue', {
      'Playlist': [
        {'ItemId': 'm1', 'PlaylistItemId': 'pl2'},
      ],
      'PlayingItemIndex': 0,
      'StartPositionTicks': at.inMicroseconds * 10,
    });
    await settle();
    expect(video.playing, isTrue, reason: 'no pause for the host');
    expect(_played, contains('/SyncPlay/Ready'));

    await t.pumpWidget(const SizedBox());
    parties.detach();
    await t.pump(const Duration(seconds: 15));
    await t.runAsync(live.close);
    jf.close();
    await t.runAsync(server.close);
  });

  // Both kinds of player, quick and slow: one says a jump is done when it is,
  // the iPhone's at once, and says it's there while it still loads.
  for (final (name, says, load) in [
    ('waits', false, const Duration(milliseconds: 300)),
    ('waits', false, const Duration(seconds: 3)),
    ('says so at once', true, const Duration(milliseconds: 300)),
    ('says so at once', true, const Duration(seconds: 3)),
  ]) {
    testWidgets('joining shows the loading mark until in step, then plays on '
        '(a jump $name, ${load.inMilliseconds} ms)', (t) async {
      final clock = t.binding.clock;
      partyNow = clock.now;
      addTearDown(() => partyNow = DateTime.now);
      final video = _MovingVideo(clock.now, load, saysAtOnce: says);
      VideoPlayerPlatform.instance = video;
      final server = (await t.runAsync(_fakeServer))!;
      final jf = Jellyfin(
        'http://127.0.0.1:${server.port}',
        deviceId: 'd',
        token: 't',
        userId: 'u',
      );
      final live = StreamController<RemoteCommand>.broadcast(sync: true);
      parties.attach(jf, live.stream);
      void tell(String type, Object data) => live.add((
        type: 'SyncPlayGroupUpdate',
        data: {'GroupId': 'g1', 'Type': type, 'Data': data},
      ));
      void say(String command, Duration at, DateTime when) => live.add((
        type: 'SyncPlayCommand',
        data: {
          'GroupId': 'g1',
          'Command': command,
          'When': when.toUtc().toIso8601String(),
          'PositionTicks': at.inMicroseconds * 10,
          'PlaylistItemId': 'pl1',
        },
      ));
      // A second in short steps: what's seen in each.
      final seen = <({bool covered, Duration off})>[];
      Future<void> go(int ms) async {
        for (var i = 0; i < ms ~/ 50; i++) {
          await t.pump(const Duration(milliseconds: 50));
          final loading = find.byType(PhoneLoading).evaluate();
          seen.add((
            covered:
                loading.isNotEmpty &&
                (loading.single.widget as PhoneLoading).moving,
            off: video.position - parties.at,
          ));
        }
      }

      const at = Duration(minutes: 5);
      tell('GroupJoined', {'GroupId': 'g1'});
      tell('PlayQueue', {
        'Playlist': [
          {'ItemId': 'm1', 'PlaylistItemId': 'pl1'},
        ],
        'PlayingItemIndex': 0,
        'StartPositionTicks': at.inMicroseconds * 10,
      });
      say('Unpause', at, clock.now());
      await t.pumpWidget(
        MaterialApp(
          theme: honuTheme(),
          home: PlayerPage(
            jellyfin: jf,
            item: MediaItem({'Id': 'm1', 'Type': 'Movie'}),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await go(50);
      }
      expect(seen.last.covered, isTrue);
      expect(video.volume, 0, reason: 'not heard either');
      await go(14000);
      final shown = seen.indexWhere((s) => !s.covered);
      expect(shown, isNot(-1), reason: 'in step within 15 s');
      final jumps = video.jumps;
      expect(video.volume, greaterThan(0));

      // Someone else joins: the server's clock stops for 800 ms.
      final stopped = parties.at;
      tell('UserJoined', 'Mika');
      say('Pause', stopped, clock.now());
      await go(300);
      say(
        'Unpause',
        stopped,
        clock.now().add(const Duration(milliseconds: 500)),
      );
      await go(40000);
      // Never again a loading mark, a stop or a jump, and always in step.
      for (final s in seen.skip(shown)) {
        expect(s.covered, isFalse);
        expect(s.off.abs(), lessThan(const Duration(milliseconds: 100)));
      }
      expect(video.jumps, jumps);
      expect(video.pauses, 0);
      expect(parties.gliding, Duration.zero, reason: 'the server\u2019s clock');

      // Someone jumps ahead, then pauses while it still loads: paused there,
      // and seen.
      say('Unpause', at * 3, clock.now());
      await go(200);
      expect(seen.last.covered, isTrue);
      say('Pause', at * 3, clock.now());
      await go(6000);
      expect(seen.last.covered, isFalse);
      expect(video.playing, isFalse);
      expect(video._from, at * 3);
      expect(video.volume, greaterThan(0));

      await t.pumpWidget(const SizedBox());
      parties.detach();
      jf.close();
      await t.runAsync(server.close);
    });
  }

  testWidgets('the end of a film closes its page only, controls up or not', (
    t,
  ) async {
    final video = _FakeVideo();
    VideoPlayerPlatform.instance = video;
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(navigatorKey: nav, theme: honuTheme(), home: const Text('1')),
    );
    void go(Widget page) =>
        nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => page));
    go(const Text('details'));
    go(
      PlayerPage(jellyfin: jf, item: MediaItem({'Id': 'm1', 'Type': 'Movie'})),
    );
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(HonuVideoPod), findsOneWidget);
    video.position = const Duration(minutes: 59, seconds: 58);
    await t.pump(const Duration(milliseconds: 600));
    video._events.add(VideoEvent(eventType: VideoEventType.completed));
    await t.pump();
    await t.pump();
    await t.pumpAndSettle();
    expect(find.byType(PlayerPage), findsNothing);
    expect(find.text('details'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.runAsync(server.close);
  });

  testWidgets(
    'who joins and leaves the party shows at the top right, any window',
    (t) async {
      desktopLayout = true;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1440, 900);
      addTearDown(() {
        desktopLayout = phoneLayout = false;
        _parties = const [];
        t.view.reset();
      });
      VideoPlayerPlatform.instance = _FakeVideo();
      final server = (await t.runAsync(_fakeServer))!;
      final jf = Jellyfin(
        'http://127.0.0.1:${server.port}',
        deviceId: 'd',
        token: 't',
        userId: 'u',
      );
      final live = StreamController<RemoteCommand>.broadcast(sync: true);
      void members(List<String> names) => _parties = [
        {
          'Id': 'p1',
          'Host': {'Id': 'h', 'Name': 'Alex'},
          'GroupId': 'g1',
          'Role': 'host',
          'Members': [
            for (final n in names) {'Id': n, 'Name': n},
          ],
        },
      ];
      members(['Mika', 'Theodora', 'Kai', 'Noor', 'Sam']);
      parties.attach(jf, live.stream);
      await t.pumpWidget(
        MaterialApp(
          theme: honuTheme(),
          home: PlayerPage(
            jellyfin: jf,
            item: MediaItem({
              'Id': 'm1',
              'Type': 'Movie',
              'Name': 'The Long Way Round the Lighthouse',
              'ProductionYear': 2024,
            }),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump(const Duration(milliseconds: 20));
        }
      }

      // From here, not from [runAsync]: the timers it starts go by the
      // test's clock.
      Future<void> look() {
        unawaited(parties.lookNow());
        return settle();
      }

      await settle();
      await look();
      for (final (size, phone) in const [
        (Size(1440, 900), false),
        (Size(844, 390), true),
        (Size(420, 860), true),
      ]) {
        phoneLayout = phone;
        t.view.physicalSize = size;
        members(['Mika', 'Kai']);
        await look();
        await t.pump(const Duration(seconds: 5)); // the controls are gone
        await t.pump(const Duration(seconds: 1));

        members(['Mika', 'Kai', 'Theodora']);
        await look();
        await t.pump(const Duration(milliseconds: 300));
        await t.pump(const Duration(milliseconds: 200));
        await settle();
        await t.pump(const Duration(milliseconds: 400));
        expect(find.text('THEODORA JOINED THE PARTY'), findsOneWidget);
        expect(find.bySemanticsLabel('Theodora'), findsOneWidget);

        members(['Mika', 'Kai']);
        await look();
        await t.pump();
        await t.pump(const Duration(milliseconds: 600));
        final line = find.text('THEODORA LEFT THE PARTY');
        expect(line, findsOneWidget);
        expect(
          t
              .widget<AnimatedOpacity>(
                find
                    .ancestor(of: line, matching: find.byType(AnimatedOpacity))
                    .first,
              )
              .opacity,
          1,
        );
        // Opposite the back button: as tall, level with it, as far in.
        final back = t.getRect(find.byType(HonuIconButton));
        final host = t.getRect(find.bySemanticsLabel('Alex').first);
        expect(host.center.dy, moreOrLessEquals(back.center.dy, epsilon: 0.5));
        expect(
          size.width - host.center.dx,
          moreOrLessEquals(back.center.dx, epsilon: 0.5),
        );
        await t.pump(const Duration(milliseconds: 250));
        await t.pump(const Duration(milliseconds: 300));
        await t.pump(const Duration(milliseconds: 300));
        await t.pump(const Duration(milliseconds: 400));
        await t.pump();
        expect(find.bySemanticsLabel('Theodora'), findsNothing);
        await t.pump(const Duration(seconds: 3));
        await settle(); // one line goes, then the next comes
        await settle();
        expect(line, findsNothing);
        expect(find.text('3 WATCHING'), findsOneWidget);

        // More than fit: "+N" ends the row; never "+1", which takes a face's
        // place.
        members(['Mika', 'Kai', for (var i = 0; i < 9; i++) 'Guest $i']);
        await look();
        await t.pump(const Duration(milliseconds: 500));
        await settle();
        await t.pump(const Duration(milliseconds: 600));
        final faces = switch (size.width) {
          1440 => 5,
          _ => 2,
        };
        expect(find.text('+${12 - faces}'), findsOneWidget);
        expect(t.getRect(find.byType(PartyCorner)).left, greaterThan(100));
        members(
          ['Mika', 'Kai', 'Guest 0', 'Guest 1', 'Guest 2'].take(faces).toList(),
        );
        await look();
        await t.pump(const Duration(milliseconds: 1300));
        await settle();
        await t.pump(const Duration(seconds: 4));
        await settle();
        expect(find.textContaining('+'), findsNothing);
      }
      await t.pump(const Duration(seconds: 5));
      _parties = const [];
      await look();
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('THE PARTY ENDED'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 700));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(seconds: 4));
      await settle();
      await settle();
      expect(find.text('THE PARTY ENDED'), findsNothing);

      await t.pumpWidget(const SizedBox());
      parties.detach();
      await t.pump(const Duration(seconds: 15));
      await t.runAsync(live.close);
      jf.close();
      await t.runAsync(server.close);
    },
  );

  testWidgets('a phone: taps hide and show the pod; buttons light only while '
      'pressed', (t) async {
    phoneLayout = touchInUse.value = true;
    addTearDown(() => phoneLayout = touchInUse.value = false);
    t.view.physicalSize = const Size(844, 390);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final video = _FakeVideo();
    VideoPlayerPlatform.instance = video;
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: PlayerPage(
          jellyfin: jf,
          item: MediaItem({'Id': 'e24', 'Type': 'Episode'}),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    bool shown() =>
        t
            .widget<AnimatedOpacity>(
              find
                  .ancestor(
                    of: find.byType(HonuVideoPod),
                    matching: find.byType(AnimatedOpacity),
                  )
                  .first,
            )
            .opacity ==
        1;
    int lit() => t
        .widgetList<PlasticFace>(
          find.descendant(
            of: find.byType(HonuVideoPod),
            matching: find.byType(PlasticFace),
          ),
        )
        .where((f) => f.focused)
        .length;
    Future<void> tap(Offset at) async {
      await t.tapAt(at);
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
    }

    const picture = Offset(422, 150);
    expect(shown(), isTrue);
    expect(lit(), 0, reason: 'play has focus, but nothing is pressed');
    await tap(picture);
    expect(shown(), isFalse);
    await tap(picture);
    expect(shown(), isTrue);

    // The pod's own plastic (its time) keeps it up.
    await tap(t.getCenter(find.byKey(const ValueKey('time'))));
    expect(shown(), isTrue);

    // Lit under the finger, and not after.
    final rewind = find.bySemanticsLabel('Rewind 10 seconds');
    final finger = await t.startGesture(t.getCenter(rewind));
    await t.pump(const Duration(milliseconds: 150));
    expect(lit(), 1);
    await finger.up();
    await t.pump(const Duration(milliseconds: 150));
    expect(lit(), 0);
    expect(shown(), isTrue);

    // A menu open: the first tap closes it, the pod stays.
    await tap(t.getCenter(find.bySemanticsLabel('Settings')));
    expect(find.text('Quality'), findsOneWidget);
    await tap(const Offset(60, 200)); // beside it: it fills the middle
    expect(find.text('Quality'), findsNothing);
    expect(shown(), isTrue);

    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.runAsync(server.close);
  });

  testWidgets('resumes, reports to the server, controls hide and wake', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final video = _FakeVideo();
    VideoPlayerPlatform.instance = video;
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final item = MediaItem({
      'Id': 'e24',
      'Type': 'Episode',
      'Name': 'The Lighthouse',
      'SeriesName': 'Low Tide',
      'ParentIndexNumber': 2,
      'IndexNumber': 4,
      'UserData': {'PlaybackPositionTicks': 12600000000}, // 21 min
    });
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: PlayerPage(jellyfin: jf, item: item),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump();
      }
    }

    await settle();
    expect(video.position, const Duration(minutes: 21), reason: 'resumed');
    expect(video.uri, contains('/Videos/e24/stream?static=true'));
    expect(_askedHow?['DeviceProfile'], isNotNull, reason: 'told the server');
    // HDR: HDR10 and HLG are the player's to tone-map; Dolby Vision
    // alone (profile 5) is the server's to convert.
    final ranges =
        ((((_askedHow!['DeviceProfile'] as Map)['CodecProfiles'] as List).single
                    as Map)['Conditions']
                as List)
            .single['Value']
            .toString()
            .split('|');
    expect(ranges, containsAll(['SDR', 'HDR10', 'HLG', 'DOVIWithHDR10']));
    expect(ranges, isNot(contains('DOVI')));
    expect(video.playing, isTrue);
    expect(find.text('Low Tide'), findsOneWidget);
    expect(find.text('S2 · E4 THE LIGHTHOUSE'), findsOneWidget);
    expect(_reports['/Sessions/Playing']?['ItemId'], 'e24');
    expect(_reports['/Sessions/Playing']?['PlaySessionId'], 'ps1');
    expect(_reports['/Sessions/Playing']?['PlayMethod'], 'DirectPlay');
    // Text subtitles are drawn by Honu, in the profile's style.
    await settle();
    expect(find.text('Hello from the reef'), findsOneWidget);
    expect(
      _reports['/Sessions/Playing']?['PositionTicks'],
      12600000000,
      reason: 'started where it was left',
    );

    // Controls fade after a few quiet seconds; a press brings them back.
    double opacity() =>
        t.widget<AnimatedOpacity>(find.byType(AnimatedOpacity).first).opacity;
    expect(opacity(), 1);
    await t.pump(const Duration(seconds: 5));
    expect(opacity(), 0);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(opacity(), 1);

    // A (Enter) on the focused play/pause pauses and reports it.
    await t.pump(const Duration(milliseconds: 300));
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle();
    expect(video.playing, isFalse);
    expect(_reports['/Sessions/Playing/Progress']?['IsPaused'], isTrue);

    // Settings: the server's picks; an image subtitle asks the server again.
    await t.tap(find.bySemanticsLabel('Settings'));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('ENGLISH SRT'), findsOneWidget, reason: 'default subs');

    // Down walks the menu and stays in the pod (never the scrub bar).
    String? focusedRow() {
      final ctx = FocusManager.instance.primaryFocus?.context;
      if (ctx == null) return null;
      final texts = <String>[];
      void visit(Element e) {
        if (e.widget is Text) texts.add((e.widget as Text).data ?? '');
        e.visitChildElements(visit);
      }

      ctx.visitChildElements(visit);
      return texts.firstOrNull ??
          ctx.findAncestorWidgetOfExactType<Semantics>()?.properties.label;
    }

    expect(focusedRow(), 'Subtitles');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump(const Duration(milliseconds: 400));
    expect(focusedRow(), 'Audio');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump(const Duration(milliseconds: 400));
    expect(focusedRow(), 'Subtitle style');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump(const Duration(milliseconds: 400));
    expect(focusedRow(), 'Quality');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump(const Duration(milliseconds: 400));
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<HonuVideoPod>(),
      isNotNull,
      reason: 'still in the pod, not the scrub bar',
    );
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<HonuFocusable>()
          ?.semanticLabel,
      'Settings',
      reason: 'down from the last row lands on settings, to close it',
    );

    // Into Quality and back: Quality is the row lit again.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump(const Duration(milliseconds: 400));
    expect(focusedRow(), 'Quality');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump(const Duration(milliseconds: 400));
    expect(focusedRow(), 'Original', reason: 'the current quality');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump(const Duration(milliseconds: 400));
    expect(focusedRow(), 'Quality', reason: 'back to where we were');

    // Subtitles opens on the subtitle in use.
    for (var i = 0; i < 3; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    }
    await t.pump(const Duration(milliseconds: 400));
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump(const Duration(milliseconds: 400));
    expect(focusedRow(), 'English SRT');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump(const Duration(milliseconds: 400));

    // Closing with the settings button keeps it focused and lit.
    for (var i = 0; i < 4; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    await t.pump(const Duration(milliseconds: 400));
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400)); // it shrinks away
    expect(find.text('Quality'), findsNothing, reason: 'menu closed');
    final settings = find.byWidgetPredicate(
      (w) => w is HonuFocusable && w.semanticLabel == 'Settings',
    );
    final face = find
        .descendant(of: settings, matching: find.byType(PlasticFace))
        .first;
    expect(t.widget<PlasticFace>(face).focused, isTrue, reason: 'focused');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400)); // grown out
    expect(find.text('ENGLISH'), findsOneWidget, reason: 'default audio');
    await t.tap(find.text('Subtitles'));
    await t.pumpAndSettle();
    await t.tap(find.text('English PGS'));
    await settle();
    expect(_askedHow?['SubtitleStreamIndex'], 4);
    expect(_askedHow?['AudioStreamIndex'], 2, reason: 'audio kept');
    // In the address as well: the server reads them from there.
    expect(_askedQuery?['subtitleStreamIndex'], '4');
    expect(_askedQuery?['audioStreamIndex'], '2');
    expect(_askedQuery?['mediaSourceId'], 'e24', reason: 'needed for tracks');

    // Leaving reports Stopped with the position.
    await t.pumpWidget(const SizedBox());
    await settle();
    expect(_reports['/Sessions/Playing/Stopped']?['ItemId'], 'e24');
    jf.close();
    await t.runAsync(server.close);
  });

  testWidgets('a quality cap plays the server conversion', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final video = _FakeVideo();
    VideoPlayerPlatform.instance = video;
    final server = (await t.runAsync(_fakeServer))!;
    final base = 'http://127.0.0.1:${server.port}';
    final jf = Jellyfin(base, deviceId: 'd', token: 't', userId: 'u');
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = HonuSettings(dir)..setMaxBitrate(base, 4000000);
    await t.pumpWidget(
      HonuServices(
        store: ProfileStore(dir, _NoVault()),
        settings: settings,
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          theme: honuTheme(),
          home: PlayerPage(
            jellyfin: jf,
            item: MediaItem({'Id': 'e24', 'Type': 'Movie', 'Name': 'Reef'}),
          ),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    expect(_askedHow?['MaxStreamingBitrate'], 4000000);
    expect(video.uri, '$base/videos/e24/master.m3u8?x=1');
    expect(_reports['/Sessions/Playing']?['PlayMethod'], 'Transcode');
    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.runAsync(server.close);
  });

  /// A film left at 21 minutes, opened with [video].
  Future<(Jellyfin, HttpServer)> openLeft(
    WidgetTester t,
    _FakeVideo video,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    VideoPlayerPlatform.instance = video;
    _reports.clear();
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: PlayerPage(
          jellyfin: jf,
          item: MediaItem({
            'Id': 'm1',
            'Type': 'Movie',
            'Name': 'Reef',
            'UserData': {'PlaybackPositionTicks': 21 * 60 * 10000000},
          }),
        ),
      ),
    );
    return (jf, server);
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
  }

  testWidgets('a film that never starts keeps its place', (t) async {
    final video = _FakeVideo()..stuck = true;
    final (jf, server) = await openLeft(t, video);
    await settle(t);
    expect(video.uri, isNotNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
    expect(_reports, isEmpty, reason: 'nothing started, nothing stopped');
    jf.close();
    await t.runAsync(server.close);
  });

  testWidgets('a film that breaks off opens again there; an error keeps the '
      'place', (t) async {
    final video = _FakeVideo();
    final (jf, server) = await openLeft(t, video);
    await settle(t);
    int stoppedAt() =>
        _reports['/Sessions/Playing/Stopped']!['PositionTicks'] as int;
    int minutes(int n) => n * 60 * 10000000;
    Future<void> at(int minute) async {
      video.position = Duration(minutes: minute);
      await t.pump(const Duration(milliseconds: 600));
    }

    await at(40);
    video._events.add(VideoEvent(eventType: VideoEventType.completed));
    await settle(t);
    expect(stoppedAt(), minutes(40), reason: 'not the end');
    expect(find.byType(PlayerPage), findsOneWidget);
    expect(video.open, {2}, reason: 'opened again');
    expect(video.position, const Duration(minutes: 40));

    await at(45);
    final bumps = userDataChanged.value;
    video._events.addError(PlatformException(code: 'x', message: 'gone'));
    await settle(t);
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(find.text('Try again'));
    await settle(t);
    expect(stoppedAt(), minutes(45), reason: 'not 0:00');
    expect(userDataChanged.value, bumps + 1, reason: 'pages underneath');
    expect(video.open, {3});
    expect(video.position, const Duration(minutes: 45));
    await t.pumpWidget(const SizedBox());
    await settle(t);
    jf.close();
    await t.runAsync(server.close);
  });

  testWidgets('Skip credits to the very end closes the film', (t) async {
    _credits = const Duration(minutes: 55);
    addTearDown(() => _credits = null);
    final video = _FakeVideo();
    final (jf, server) = await openLeft(t, video);
    await settle(t);
    video.position = const Duration(minutes: 55, seconds: 5);
    await t.pump(const Duration(milliseconds: 600));
    await settle(t);
    await t.tap(find.text('Skip credits'));
    await settle(t);
    await t.pump(const Duration(seconds: 1));
    expect(video._made, 1, reason: 'not opened again');
    expect(find.byType(PlayerPage), findsNothing);
    await t.pumpWidget(const SizedBox());
    await settle(t);
    jf.close();
    await t.runAsync(server.close);
  });

  testWidgets('Stop from another device closes the player at once', (t) async {
    final video = _FakeVideo();
    final (jf, server) = await openLeft(t, video);
    await settle(t);
    filmCommands!((type: 'Playstate', data: {'Command': 'Stop'}));
    await settle(t);
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(PlayerPage), findsNothing);
    await t.pumpWidget(const SizedBox());
    await settle(t);
    jf.close();
    await t.runAsync(server.close);
  });

  testWidgets('skipping while a party\'s film loads moves nobody', (t) async {
    _slow = Completer();
    addTearDown(() => _slow = null);
    final live = StreamController<RemoteCommand>.broadcast(sync: true);
    final video = _FakeVideo();
    final (jf, server) = await openLeft(t, video);
    parties.attach(jf, live.stream);
    live.add((
      type: 'SyncPlayGroupUpdate',
      data: {
        'GroupId': 'g1',
        'Type': 'GroupJoined',
        'Data': {'GroupId': 'g1'},
      },
    ));
    live.add((
      type: 'SyncPlayGroupUpdate',
      data: {
        'GroupId': 'g1',
        'Type': 'PlayQueue',
        'Data': {
          'Playlist': [
            {'ItemId': 'm1', 'PlaylistItemId': 'pl1'},
          ],
          'PlayingItemIndex': 0,
        },
      },
    ));
    await settle(t);
    expect(parties.inParty, isTrue);
    bool seeked() => _group.any((g) => g.$1 == '/SyncPlay/Seek');
    void seek() => filmCommands!((
      type: 'Playstate',
      data: {'Command': 'Seek', 'SeekPositionTicks': 6000000000},
    ));
    _group.clear();
    seek();
    await settle(t);
    expect(seeked(), isFalse);
    _slow!.complete();
    await settle(t);
    seek();
    await settle(t);
    expect(seeked(), isTrue, reason: 'loaded: everyone moves');
    await t.pumpWidget(const SizedBox());
    parties.detach();
    await settle(t);
    await t.pump(const Duration(seconds: 15));
    await t.runAsync(live.close);
    jf.close();
    await t.runAsync(server.close);
  });

  for (final last in [true, false]) {
    testWidgets('a party\'s episode ends, ${last ? 'the last' : 'one more'} '
        'in its queue', (t) async {
      _group.clear();
      t.view.physicalSize = const Size(1920, 1080);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final video = _FakeVideo();
      VideoPlayerPlatform.instance = video;
      final server = (await t.runAsync(_fakeServer))!;
      final jf = Jellyfin(
        'http://127.0.0.1:${server.port}',
        deviceId: 'd',
        token: 't',
        userId: 'u',
      );
      final live = StreamController<RemoteCommand>.broadcast(sync: true);
      parties.attach(jf, live.stream);
      live.add((
        type: 'SyncPlayGroupUpdate',
        data: {
          'GroupId': 'g1',
          'Type': 'GroupJoined',
          'Data': {'GroupId': 'g1'},
        },
      ));
      live.add((
        type: 'SyncPlayGroupUpdate',
        data: {
          'GroupId': 'g1',
          'Type': 'PlayQueue',
          'Data': {
            'Playlist': [
              {'ItemId': 'e24', 'PlaylistItemId': 'pl1'},
              if (!last) {'ItemId': 'e25', 'PlaylistItemId': 'pl2'},
            ],
            'PlayingItemIndex': 0,
          },
        },
      ));
      await t.pumpWidget(
        MaterialApp(
          theme: honuTheme(),
          home: PlayerPage(
            jellyfin: jf,
            // (e25 follows it in the library either way.)
            item: MediaItem({'Id': 'e24', 'Type': 'Episode', 'SeriesId': 's1'}),
          ),
        ),
      );
      await settle(t);
      live.add((
        type: 'SyncPlayCommand',
        data: {
          'GroupId': 'g1',
          'Command': 'Unpause',
          'When': DateTime.now().toUtc().toIso8601String(),
          'PositionTicks': 35750000000, // 59:35
          'PlaylistItemId': 'pl1',
        },
      ));
      await settle(t);
      video.position = const Duration(minutes: 59, seconds: 35);
      await t.pump(const Duration(milliseconds: 600));
      await settle(t);
      expect(find.text('NEXT UP'), last ? findsNothing : findsOneWidget);
      video.position = const Duration(minutes: 59, seconds: 59);
      await t.pump(const Duration(milliseconds: 600));
      video._events.add(VideoEvent(eventType: VideoEventType.completed));
      await settle(t);
      await t.pump(const Duration(seconds: 1));
      final next = _group.where((g) => g.$1 == '/SyncPlay/NextItem').length;
      expect(next, last ? 0 : 1);
      expect(
        find.byType(PlayerPage),
        last ? findsNothing : findsOneWidget,
        reason: last ? 'closed, as when alone' : 'the next one comes',
      );
      await t.pumpWidget(const SizedBox());
      parties.detach();
      await settle(t);
      await t.pump(const Duration(seconds: 15));
      await t.runAsync(live.close);
      jf.close();
      await t.runAsync(server.close);
    });
  }

  testWidgets('changing tracks twice quickly: one player, same place', (
    t,
  ) async {
    final video = _FakeVideo();
    final (jf, server) = await openLeft(t, video);
    await settle(t);
    // A picture subtitle needs the server: the film opens again, twice.
    void subtitle(int i) => filmCommands!((
      type: 'GeneralCommand',
      data: {
        'Name': 'SetSubtitleStreamIndex',
        'Arguments': {'Index': '$i'},
      },
    ));
    subtitle(4);
    await t.pump();
    subtitle(3);
    subtitle(4);
    await settle(t);
    expect(video.open, hasLength(1));
    expect(video.position, const Duration(minutes: 21));
    await t.pumpWidget(const SizedBox());
    await settle(t);
    expect(video.open, isEmpty);
    jf.close();
    await t.runAsync(server.close);
  });

  for (final (where, credits, at) in [
    // No credits known: the card shows at 30 s left.
    ('near the end', null, const Duration(minutes: 59, seconds: 40)),
    (
      'at the credits',
      const Duration(minutes: 57),
      const Duration(minutes: 57, seconds: 5),
    ),
  ]) {
    testWidgets('$where: up next counts down, then plays the next', (t) async {
      _credits = credits;
      addTearDown(() => _credits = null);
      t.view.physicalSize = const Size(1920, 1080);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final video = _FakeVideo();
      VideoPlayerPlatform.instance = video;
      final server = (await t.runAsync(_fakeServer))!;
      final jf = Jellyfin(
        'http://127.0.0.1:${server.port}',
        deviceId: 'd',
        token: 't',
        userId: 'u',
      );
      await t.pumpWidget(
        MaterialApp(
          theme: honuTheme(),
          home: PlayerPage(
            jellyfin: jf,
            item: MediaItem({
              'Id': 'e24',
              'Type': 'Episode',
              'Name': 'The Lighthouse',
              'SeriesName': 'Low Tide',
              'SeriesId': 's1',
            }),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump(const Duration(milliseconds: 100));
        }
      }

      await settle();
      video.position = at;
      await t.pump(const Duration(seconds: 1));
      await settle();
      expect(find.text('NEXT UP'), findsOneWidget);
      expect(find.text('Undertow'), findsOneWidget);
      _played.clear();
      await t.pump(const Duration(seconds: 10));
      await settle();
      expect(
        _played,
        contains('/Items/e25/PlaybackInfo'),
        reason: 'next plays',
      );
      await t.pumpWidget(const SizedBox());
      jf.close();
      await t.runAsync(server.close);
    });
  }

  testWidgets('chapters: the pod menu jumps to one', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final video = _FakeVideo();
    VideoPlayerPlatform.instance = video;
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: PlayerPage(
          jellyfin: jf,
          item: MediaItem({'Id': 'c9', 'Type': 'Movie', 'Name': 'Chaptered'}),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.bySemanticsLabel('Settings'));
    // The menu grows out (one frame to start, one to finish).
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Chapters'), findsOneWidget);
    await t.tap(find.text('Chapters'));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Act One'), findsOneWidget);
    await t.tap(find.text('Act Two'));
    await t.pump(const Duration(milliseconds: 400));
    expect(video.position, const Duration(minutes: 30));
    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.runAsync(server.close);
  });
  testWidgets('an intro: Skip intro in the pod, focused; skipping hides it', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final video = _FakeVideo();
    VideoPlayerPlatform.instance = video;
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: PlayerPage(
          jellyfin: jf,
          item: MediaItem({'Id': 'i7', 'Type': 'Movie', 'Name': 'Opening'}),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    expect(find.text('Skip intro'), findsNothing, reason: 'before it');
    video.position = const Duration(seconds: 40);
    await t.pump(const Duration(seconds: 1));
    await settle();
    expect(
      find.text('Skip intro'),
      findsOneWidget,
      reason: 'in place of the time',
    );
    expect(find.textContaining(' / '), findsNothing);
    // It has focus: OK skips to the end of the intro, and the pod goes.
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle();
    expect(video.position, const Duration(seconds: 90));
    await t.pump(const Duration(seconds: 1));
    await settle();
    expect(find.text('Skip intro'), findsNothing);
    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.runAsync(server.close);
  });
}

class _NoVault implements TokenVault {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String token) async {}
  @override
  Future<void> delete(String key) async {}
}
