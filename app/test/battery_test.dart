// What Honu leaves alone to save a phone's battery: the screen isn't kept on
// for music, nothing redraws a page at rest, and with the phone locked the
// server is asked only what's still needed.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/playback/devices.dart';
import 'package:honu/core/playback/jams.dart';
import 'package:honu/core/playback/keep_awake.dart';
import 'package:honu/core/playback/music.dart';
import 'package:honu/core/playback/parties.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/core/session/settings.dart';
import 'package:honu/features/music/album_page.dart';
import 'package:honu/features/music/mini_player.dart';
import 'package:honu/features/onboarding/services.dart';
import 'package:honu/features/social/social.dart';
import 'package:honu/phone/phone_mini_player.dart';
import 'package:honu/phone/phone_now_playing.dart';
import 'package:honu/phone/phone_ui.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/paced_ticker.dart';
import 'package:honu/ui/pod.dart';
import 'package:honu/ui/pod_lane.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// No network: notes what was asked for.
class _Asked extends Fake implements HttpClient {
  _Asked(this.paths);
  final List<String> paths;
  @override
  set connectionTimeout(Duration? _) {}
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    paths.add(url.path);
    throw const SocketException('none');
  }

  @override
  void close({bool force = false}) {}
}

class _FakeAudio extends Fake
    with MockPlatformInterfaceMixin
    implements VideoPlayerPlatform {
  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions o) async => 1;
  @override
  Stream<VideoEvent> videoEventsFor(int id) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(minutes: 4),
      size: Size.zero,
    ),
  );
  @override
  Future<void> play(int id) async {}
  @override
  Future<void> pause(int id) async {}
  @override
  Future<Duration> getPosition(int id) async => Duration.zero;
  @override
  Future<void> setMixWithOthers(bool mix) async {}
  @override
  Future<void> setPreventsDisplaySleepDuringVideoPlayback(
    int id,
    bool on,
  ) async {}
  @override
  Future<void> setLooping(int id, bool l) async {}
  @override
  Future<void> setVolume(int id, double v) async {}
  @override
  Future<void> setPlaybackSpeed(int id, double s) async {}
  @override
  Future<void> dispose(int id) async {}
}

class _Playing extends MusicPlayer {
  @override
  MediaItem get current => MediaItem({'Id': 's', 'Type': 'Audio'});
  bool on = true;
  @override
  bool get playing => on;
}

/// A song playing, reporting its place when told to.
class _Song extends MusicPlayer {
  Duration at = const Duration(seconds: 30),
      length = const Duration(minutes: 4);
  final _jf = _server();
  @override
  final MediaItem current = MediaItem({
    'Id': 's',
    'Type': 'Audio',
    'Name': 'S',
  });
  @override
  MediaItem? get playingFrom => null;
  @override
  List<MediaItem> get queue => [current];
  @override
  Jellyfin get jellyfin => _jf;
  bool on = true;
  @override
  bool get playing => on;
  @override
  Future<void> toggle() async {
    on = !on;
    notifyListeners();
  }

  @override
  VideoPlayerValue get value => VideoPlayerValue(
    duration: length,
    position: at,
    isInitialized: true,
    isPlaying: on,
  );
  @override
  void seekTo(Duration d) {
    at = d;
    notifyListeners();
  }

  void report() {
    at += const Duration(seconds: 1);
    notifyListeners();
  }
}

/// How far round Now Playing's seek ring is drawn.
double _ring(WidgetTester t) {
  final arc = t
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .firstWhere((p) => '${p.painter.runtimeType}' == '_SeekArc');
  return (arc.painter as dynamic).progress as double;
}

/// How often the ring moves in [ms], on a 120 Hz screen; [idle]: no frame
/// is asked for in between.
Future<int> _ringSteps(
  WidgetTester t, {
  int ms = 1000,
  bool idle = false,
}) async {
  var steps = 0;
  for (var i = 0; i < ms * 120 ~/ 1000; i++) {
    final was = _ring(t);
    await t.pump(const Duration(microseconds: 8333));
    if (_ring(t) != was) steps++;
    if (idle && i > 0) expect(t.binding.hasScheduledFrame, isFalse);
  }
  return steps;
}

final _asked = <String>[];

Jellyfin _server() => HttpOverrides.runZoned(
  () => Jellyfin('http://x', deviceId: 'd', token: 't', userId: 'u'),
  createHttpClient: (_) => _Asked(_asked),
);

void main() {
  setUp(() => phoneLayout = true);
  tearDown(() => phoneLayout = false);

  testWidgets('locked, the server is hardly asked; back on, as before', (
    t,
  ) async {
    await HttpOverrides.runZoned(() async {
      final jf = _server();
      final social = Social(jf);
      devices.attach(jf);
      jams.attach(jf, MusicPlayer());
      parties.attach(jf, const Stream.empty());
      social.start();
      Future<int> minute() async {
        _asked.clear();
        await t.pump(const Duration(minutes: 1));
        return _asked.length;
      }

      final on = await minute();
      expect(on, lessThanOrEqualTo(31), reason: 'nothing on: 10 s apart');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await minute();
      expect(_asked.toSet(), {'/HonuSocial/Friends'});
      expect(_asked.length, inInclusiveRange(2, 3), reason: 'still online');
      // TV and desktop carry on in the background.
      phoneLayout = false;
      expect(await minute(), closeTo(on, 2));
      phoneLayout = true;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      // And up to 4 check-ins just back: nothing answers here.
      expect(await minute(), inInclusiveRange(on - 2, on + 4));
      devices.detach();
      jams.detach();
      parties.detach();
      social.dispose();
      await t.pump(const Duration(seconds: 1));
    }, createHttpClient: (_) => _Asked(_asked));
  });

  testWidgets('a page at rest isn\'t redrawn by its pull-to-refresh mark', (
    t,
  ) async {
    final done = Completer<void>();
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: PhoneRefresh(
          onRefresh: () => done.future,
          child: ListView(children: const [SizedBox(height: 2000)]),
        ),
      ),
    );
    await t.pump(const Duration(seconds: 1));
    expect(t.binding.transientCallbackCount, 0);
    // Pulled and let go: it beats until the refresh is done, then rests.
    await t.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await t.pump(const Duration(seconds: 1));
    var beats = 0;
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 8));
      beats += t.binding.transientCallbackCount;
    }
    expect(beats, greaterThan(0)); // paced: between beats nothing waits
    done.complete();
    await t.pumpAndSettle();
    expect(t.binding.transientCallbackCount, 0);
  });

  testWidgets('the desktop\'s disc doesn\'t turn unseen on a phone', (t) async {
    final music = _Playing();
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: MiniPlayerHost(
          music: music,
          lane: PodLane(),
          navigatorKey: GlobalKey(),
          child: const SizedBox(),
        ),
      ),
    );
    music.notifyListeners();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(t.binding.transientCallbackCount, 0);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'the mini player\'s disc turns at 60 redraws a second, only while '
    'it\'s seen and playing',
    (t) async {
      final music = _Playing();
      Widget page({bool covered = false}) => MaterialApp(
        theme: honuTheme(),
        home: TickerMode(
          enabled: !covered,
          child: Center(
            child: SizedBox.square(
              dimension: 70,
              child: PhoneMiniDisc(music: music),
            ),
          ),
        ),
      );
      // How often it steps in a second on a 120 Hz screen; in between, no
      // frame is asked for (once it's faded in or out).
      Future<int> second() async {
        double turn() => t
            .widget<RotationTransition>(
              find.descendant(
                of: find.byType(PhoneMiniDisc),
                matching: find.byType(RotationTransition),
              ),
            )
            .turns
            .value;
        var steps = 0;
        await t.pump(const Duration(milliseconds: 300));
        await t.pump(const Duration(milliseconds: 300));
        for (var i = 0; i < 120; i++) {
          final was = turn();
          await t.pump(const Duration(microseconds: 8333));
          if (turn() != was) steps++;
          expect(t.binding.hasScheduledFrame, isFalse);
        }
        return steps;
      }

      await t.pumpWidget(page());
      expect(await second(), closeTo(60, 2));
      await t.pumpWidget(page(covered: true));
      expect(await second(), 0);
      await t.pumpWidget(page());
      expect(await second(), closeTo(60, 2));
      music.on = false;
      music.notifyListeners();
      expect(await second(), 0);
      music.on = true;
      music.notifyListeners();
      expect(await second(), closeTo(60, 2));
      // Gone mid-turn: nothing left waiting.
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('untouched, the disc slows smoothly to rest upright; a touch '
      'sets it going', (t) async {
    // Coming to rest from all round the turn.
    for (final extra in [0, 700, 1900, 2900, 4100, 5300]) {
      final music = _Playing();
      await t.pumpWidget(
        MaterialApp(
          theme: honuTheme(),
          home: Center(
            child: SizedBox.square(
              dimension: 70,
              child: PhoneMiniDisc(music: music),
            ),
          ),
        ),
      );
      double turn() => t
          .widget<RotationTransition>(
            find.descendant(
              of: find.byType(PhoneMiniDisc),
              matching: find.byType(RotationTransition),
            ),
          )
          .turns
          .value;
      // How far it goes each tenth of a second.
      Future<List<double>> watch(int seconds) async {
        final steps = <double>[];
        for (var i = 0; i < seconds * 10; i++) {
          final was = turn();
          for (var k = 0; k < 6; k++) {
            await t.pump(const Duration(microseconds: 16667));
          }
          steps.add((turn() - was) % 1);
        }
        return steps;
      }

      const full = 0.1 / 6;
      await t.pump(Duration(milliseconds: 1000 + extra));
      await t.tapAt(const Offset(5, 5)); // anywhere: 30 s from now
      expect(await watch(29), everyElement(closeTo(full, 0.007)));
      final slowing = await watch(18);
      for (var i = 1; i < slowing.length; i++) {
        // Never a jump, never faster again (a redraw early or late aside).
        expect(slowing[i], lessThan(slowing[i - 1] + 0.007));
        expect(slowing[i], greaterThan(slowing[i - 1] - 0.007));
      }
      expect(turn() % 1, 0, reason: 'upright');
      expect(await watch(2), everyElement(0));
      expect(t.binding.hasScheduledFrame, isFalse);

      await t.tapAt(const Offset(5, 5));
      expect(await watch(3), everyElement(closeTo(full, 0.007)));
      // Paused while slowing, it still ends upright.
      await watch(29);
      music.on = false;
      music.notifyListeners();
      await watch(18);
      expect(turn() % 1, 0, reason: 'upright, paused');
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Now Playing rests while paused, and goes on after', (t) async {
    phoneLayout = desktopLayout = true;
    addTearDown(() => phoneLayout = desktopLayout = false);
    t.view.physicalSize = const Size(402, 874);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final music = _Song();
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: PhoneNowPlaying(music: music),
      ),
    );
    await t.pump(const Duration(milliseconds: 500));
    expect(await _ringSteps(t), greaterThan(4));
    music.toggle();
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(t.binding.transientCallbackCount, 0);
    expect(await _ringSteps(t, ms: 200), 0);
    // On from where the ring had run to.
    music.at += const Duration(seconds: 2);
    music.toggle();
    expect(await _ringSteps(t), greaterThan(4));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets("the perched disc leaves what's just above it alone", (t) async {
    phoneLayout = desktopLayout = true;
    addTearDown(() => phoneLayout = desktopLayout = false);
    t.view.physicalSize = const Size(402, 874);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    phoneMiniMusic.value = _Song();
    addTearDown(() => phoneMiniMusic.value = null);
    var more = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Stack(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => more++,
              child: const SizedBox.expand(),
            ),
            const Center(
              child: PhonePod(
                width: 354,
                nest: true,
                pod: HonuPod(circle: SizedBox(), content: SizedBox()),
              ),
            ),
          ],
        ),
      ),
    );
    await t.pump();
    final disc = t.getRect(find.byType(PhoneMiniDisc));
    await t.tapAt(disc.topCenter - const Offset(0, 6));
    await t.pump();
    expect(more, 1);
    // Beside it still counts as the disc.
    await t.tapAt(disc.centerLeft - const Offset(8, 0));
    await t.pump(); // measured offstage first, for the disc's flight
    await t.pump(const Duration(milliseconds: 500));
    expect(more, 1);
    expect(find.byType(PhoneNowPlaying), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Now Playing out loud: the wheel is four buttons and a slider', (
    t,
  ) async {
    phoneLayout = desktopLayout = true;
    addTearDown(() => phoneLayout = desktopLayout = false);
    t.view.physicalSize = const Size(402, 874);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: PhoneNowPlaying(music: _Song()),
      ),
    );
    await t.pump(const Duration(milliseconds: 500));
    for (final name in ['Menu', 'Previous', 'Pause', 'Next']) {
      final said = t.getSemantics(find.bySemanticsLabel(name));
      expect(said.flagsCollection.isButton, isTrue, reason: name);
    }
    // On one line, however wide its letters.
    expect(t.getSize(find.text('MENU')).height, lessThan(20));
    final said = t.getSemantics(find.bySemanticsLabel('Position'));
    expect(said.value, contains('of 4 minutes'));
    expect(said.flagsCollection.isSlider, isTrue);
    expect(find.bySemanticsLabel('Add to favourites'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Now Playing redraws only as its ring moves', (t) async {
    phoneLayout = desktopLayout = true;
    addTearDown(() => phoneLayout = desktopLayout = false);
    t.view.physicalSize = const Size(402 * 3, 874 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final nav = GlobalKey<NavigatorState>();
    final music = _Song();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        theme: honuTheme(),
        home: PhoneNowPlaying(music: music),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    music.notifyListeners();
    await settle();
    // A 4 minute song: half a pixel a step. The closed tray's equaliser asks
    // for no frames (in between, none is asked for).
    music.report();
    expect(await _ringSteps(t, idle: true), inInclusiveRange(20, 30));
    // An hour of it: hardly any.
    music.length = const Duration(hours: 1);
    music.report();
    await settle();
    music.report();
    expect(await _ringSteps(t, idle: true), lessThan(6));
    music.length = const Duration(minutes: 4);
    music.report();
    await settle();

    // A finger on the wheel: the ring is there on the very next frame.
    final menu = t.getCenter(find.text('MENU'));
    final centre = t.getCenter(find.textContaining(' / 4:00'));
    final finger = await t.startGesture(menu);
    for (final at in [0.1, 0.2, 0.3]) {
      final a = at * 2 * math.pi;
      await finger.moveTo(
        centre +
            Offset(math.sin(a), -math.cos(a)) * (centre.dy - menu.dy).abs(),
      );
      await t.pump(const Duration(milliseconds: 8));
      expect(_ring(t), closeTo(at, 0.001));
    }
    await finger.up();
    await t.pump(const Duration(milliseconds: 8));
    expect(_ring(t), closeTo(0.3, 0.001));

    // Another page over it: nothing.
    nav.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold()),
    );
    await settle();
    await settle();
    expect(t.binding.transientCallbackCount, 0);
    for (var i = 0; i < 60; i++) {
      await t.pump(const Duration(milliseconds: 8));
      expect(t.binding.hasScheduledFrame, isFalse);
    }
    await t.pumpWidget(const SizedBox());
  });

  test('only the song\'s clock moving on is not a change', () {
    final music = _Song();
    var ticks = 0, changes = 0;
    music.addListener(() => ticks++);
    music.changes.addListener(() => changes++);
    music.report();
    changes = 0;
    music
      ..report()
      ..report();
    expect((ticks, changes), (3, 0));
    music.toggle();
    expect(changes, 1);
  });

  testWidgets('desktop Now Playing: the clock and lyrics follow the song, the '
      'page itself rests', (t) async {
    phoneLayout = false;
    desktopLayout = true;
    addTearDown(() => desktopLayout = false);
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final blocked = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = blocked);
    final server = (await t.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    addTearDown(() => server.close(force: true));
    server.listen((r) {
      r.response
        ..write(
          jsonEncode(
            r.uri.path.endsWith('/Lyrics')
                ? {
                    'Lyrics': [
                      {'Start': 0, 'Text': 'One'},
                      {'Start': 320000000, 'Text': 'Two'},
                    ],
                  }
                : {'Id': 's', 'Type': 'Audio', 'Name': 'S', 'Items': []},
          ),
        )
        ..close();
    });
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final music = _Song();
    await t.pumpWidget(
      HonuServices(
        store: ProfileStore(dir, SecureTokenVault(dir)),
        settings: HonuSettings(dir),
        music: music,
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          theme: honuTheme(),
          home: AlbumPage(jellyfin: jf, album: music.current, queueOnly: true),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 30));
    }
    await t.tap(find.text('Lyrics'));
    await t.pump(const Duration(milliseconds: 500));
    final lyrics = find.byWidgetPredicate(
      (w) => '${w.runtimeType}' == '_LyricsView',
    );
    expect(find.text('0:30 / 4:00'), findsOneWidget);
    music.report(); // its first: everything is new
    await t.pump();
    final page = t.widget(find.byType(Scaffold));
    music.report();
    await t.pump();
    expect(find.text('0:32 / 4:00'), findsOneWidget);
    expect((t.widget(lyrics) as dynamic).position, music.at);
    expect(t.widget(find.byType(Scaffold)), same(page), reason: 'not redrawn');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16));
  });

  testWidgets('two paced tickers share their redraws', (t) async {
    final at = <String, List<Duration>>{'a': [], 'b': []};
    final a = PacedTicker(
      (d) => at['a']!.add(t.binding.currentFrameTimeStamp),
      fps: 30,
    );
    final b = PacedTicker(
      (d) => at['b']!.add(t.binding.currentFrameTimeStamp),
      fps: 24,
    );
    a.start();
    await t.pump(const Duration(milliseconds: 17));
    b.start();
    for (var i = 0; i < 120; i++) {
      await t.pump(const Duration(microseconds: 8333));
    }
    a.dispose();
    b.dispose();
    expect(at['a']!.length, closeTo(30, 2));
    expect(at['b']!.skip(2).toSet().difference(at['a']!.toSet()), isEmpty);
  });

  testWidgets('music keeps a TV or desktop awake, not a phone', (t) async {
    VideoPlayerPlatform.instance = _FakeAudio();
    final jf = _server();
    final song = MediaItem({'Id': 's', 'Type': 'Audio'});
    for (final phone in [true, false]) {
      phoneLayout = phone;
      final music = MusicPlayer();
      await music.play(jf, [song], here: true);
      expect(music.playing, isTrue);
      expect(awake, !phone);
      await music.stop();
      expect(awake, isFalse);
    }
    // A film or trailer still does, on a phone too.
    phoneLayout = true;
    keepAwake(song, true);
    expect(awake, isTrue);
    keepAwake(song, false);
  });
}
