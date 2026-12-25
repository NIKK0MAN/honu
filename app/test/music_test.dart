// Music: an album page plays, becomes Now Playing, and the queue moves on.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/playback/music.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/core/session/settings.dart';
import 'package:honu/features/music/album_page.dart';
import 'package:honu/features/music/mini_player.dart';
import 'package:honu/features/music/music_view.dart';
import 'package:honu/features/onboarding/services.dart';
import 'package:honu/phone/phone_album.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/pod.dart';
import 'package:honu/ui/pod_lane.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _FakeAudio extends VideoPlayerPlatform with MockPlatformInterfaceMixin {
  final opened = <String>[];

  /// Songs wait for it to open (a slow server).
  Completer<void>? slow;
  var _id = 0;
  final _events = <int, StreamController<VideoEvent>>{};

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource d) async {
    await slow?.future;
    opened.add(d.uri!);
    final id = ++_id;
    _events[id] = StreamController<VideoEvent>();
    return id;
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions o) =>
      create(o.dataSource);
  @override
  Stream<VideoEvent> videoEventsFor(int id) {
    scheduleMicrotask(
      () => _events[id]!.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(minutes: 4),
          size: Size.zero,
        ),
      ),
    );
    return _events[id]!.stream;
  }

  @override
  Future<void> play(int id) async {}
  @override
  Future<void> pause(int id) async {}
  final seeks = <Duration>[];
  @override
  Future<void> seekTo(int id, Duration to) async => seeks.add(to);
  @override
  Future<Duration> getPosition(int id) async => Duration.zero;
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

Future<HttpServer> _fakeServer() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final q = req.uri.queryParameters;
    final reply = switch (req.uri.path) {
      '/Items/al1' => {
        'Id': 'al1',
        'Type': 'MusicAlbum',
        'Name': 'Still Water',
        'AlbumArtist': 'Lowland Choir',
        'ProductionYear': 2024,
      },
      '/Items' when q['parentId'] == 'al1' => {
        'Items': [
          for (final (i, n) in [
            'Morning Fog',
            'Still Water',
            'Lily Pads',
          ].indexed)
            {
              'Id': 't$i',
              'Type': 'Audio',
              'Name': n,
              'IndexNumber': i + 1,
              'RunTimeTicks': 1920000000,
              'Container': 'flac',
            },
        ],
      },
      _ => <String, Object?>{},
    };
    req.response.write(jsonEncode(reply));
    await req.response.close();
  });
  return server;
}

void main() {
  test('a song shows its album cover over the art inside its file', () {
    MediaItem song(Map<String, Object> extra) => MediaItem({
      'Id': 's1',
      'Type': 'Audio',
      'AlbumId': 'a1',
      'AlbumPrimaryImageTag': 'new',
      'ImageBlurHashes': {
        'Primary': {'old': 'oldBlur', 'new': 'newBlur'},
      },
      ...extra,
    });
    // A cover changed in Honu is the album's; the file's art is the old one.
    final s = song({
      'ImageTags': {'Primary': 'old'},
    });
    expect(s.cover, ('a1', 'Primary', 'new'));
    expect(s.artBlurHash, 'newBlur');
    // No album cover: the song's own art still shows.
    expect(
      MediaItem({
        'Id': 's2',
        'Type': 'Audio',
        'ImageTags': {'Primary': 'old'},
      }).cover,
      ('s2', 'Primary', 'old'),
    );
    // An album keeps its own.
    expect(
      MediaItem({
        'Id': 'a1',
        'Type': 'MusicAlbum',
        'ImageTags': {'Primary': 'new'},
      }).cover,
      ('a1', 'Primary', 'new'),
    );
  });

  setUpAll(() => HttpOverrides.global = null);

  testWidgets('the song\'s length is the server\'s, not the player\'s guess', (
    t,
  ) async {
    // The player guesses 4:00 (as Apple's does for some MP3s); the server
    // measured 3:34. Seeking near the end must not run the time past it.
    VideoPlayerPlatform.instance = _FakeAudio();
    final jf = Jellyfin(
      'http://127.0.0.1:9',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final music = MusicPlayer();
    await t.runAsync(
      () => music.play(jf, [
        MediaItem({
          'Id': 't1',
          'Type': 'Audio',
          'Name': 'Morning Fog',
          'RunTimeTicks': 2140000000, // 3:34
        }),
      ], here: true),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect(music.value.duration, const Duration(minutes: 3, seconds: 34));
    music.seekTo(const Duration(minutes: 3, seconds: 50));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect(music.value.position, lessThanOrEqualTo(music.value.duration));
    await t.runAsync(music.stop);
    jf.close();
  });

  testWidgets('phone album: its pod pauses the album that plays', (t) async {
    phoneLayout = desktopLayout = true;
    addTearDown(() => phoneLayout = desktopLayout = false);
    t.view.physicalSize = const Size(402, 874);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    VideoPlayerPlatform.instance = _FakeAudio();
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final music = MusicPlayer();
    final album = MediaItem({
      'Id': 'al1',
      'Type': 'MusicAlbum',
      'Name': 'Still Water',
    });
    await t.pumpWidget(
      HonuServices(
        store: ProfileStore(dir, _NoVault()),
        settings: HonuSettings(dir),
        music: music,
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          theme: honuTheme(),
          home: PhoneAlbum(jellyfin: jf, album: album),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 30));
      }
    }

    await settle();
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    // A song from this album playing (back from Now Playing): Pause.
    final songs = [
      MediaItem({'Id': 't0', 'Type': 'Audio', 'Name': 'Morning Fog'}),
    ];
    await t.runAsync(() => music.play(jf, songs, from: album, here: true));
    await settle();
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Pause'));
    await settle();
    expect(music.playing, isFalse, reason: 'paused, not started again');
    expect(find.bySemanticsLabel('Play'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async {
      await music.stop();
      jf.close();
      await server.close();
    });
  });

  testWidgets('album: play, Now Playing, next song', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final audio = _FakeAudio();
    VideoPlayerPlatform.instance = audio;
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final music = MusicPlayer();
    await t.pumpWidget(
      HonuServices(
        store: ProfileStore(dir, _NoVault()),
        settings: HonuSettings(dir),
        music: music,
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          theme: honuTheme(),
          home: AlbumPage(
            jellyfin: jf,
            album: MediaItem({
              'Id': 'al1',
              'Type': 'MusicAlbum',
              'Name': 'Still Water',
            }),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        // Time moves on too: pod menus grow and shrink over 220 ms.
        await t.pump(const Duration(milliseconds: 30));
      }
    }

    await settle();
    expect(find.text('Lily Pads'), findsOneWidget);
    expect(find.text('ALBUM · 3 SONGS · 9 MIN · FLAC'), findsOneWidget);
    // The pod says it too.
    expect(find.text('3 songs · 9 min · FLAC'), findsOneWidget);
    expect(find.bySemanticsLabel('Shuffle'), findsOneWidget);

    // On TV the page opens on the first song, not Play.
    expect(
      Focus.of(t.element(find.text('Morning Fog'))).hasPrimaryFocus,
      isTrue,
    );

    await t.tap(find.text('Still Water').last); // the second song
    await settle();
    expect(music.current?.name, 'Still Water');
    expect(audio.opened.single, endsWith('/Audio/t1/stream?static=true'));
    expect(
      find.bySemanticsLabel('Pause'),
      findsOneWidget,
      reason: 'Now Playing',
    );

    // The speaker button's menu: Shuffle, Repeat, Instant mix above the
    // devices; the D-pad moves in it.
    await t.tap(find.bySemanticsLabel('Playing on'));
    await settle();
    expect(find.text('Shuffle'), findsOneWidget);
    expect(find.text('PLAYING ON'), findsOneWidget, reason: 'devices below');
    expect(find.text('This device'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle();
    expect(music.repeat, MusicRepeat.all, reason: 'Down reached Repeat');
    music.repeat = MusicRepeat.off;
    await t.binding.handlePopRoute(); // B closes the menu, not the page
    await settle();
    expect(find.text('Shuffle'), findsNothing);
    expect(find.text('Still Water'), findsWidgets);

    // Queue tab: the playing song first, then what's up next.
    await t.tap(find.text('Queue'));
    await settle();
    expect(find.text('UP NEXT · 1 SONG'), findsOneWidget);
    expect(find.text('Morning Fog'), findsNothing, reason: 'already played');
    // Stop lives at the end of the queue, not in the pod.
    expect(find.text('Stop and clear queue'), findsOneWidget);
    await t.tap(find.text('Album'));
    await settle();

    // TV: along the tabs with Left and Right; Left from the first, or Up,
    // reaches Back (which nothing else passes through); Down returns.
    String? focusedLabel() => FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<HonuFocusable>()
        ?.semanticLabel;
    FocusNode tabOf(String name) => Focus.of(t.element(find.text(name).first));
    tabOf('Album').requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    expect(tabOf('Queue').hasPrimaryFocus, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(focusedLabel(), 'Back');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(tabOf('Album').hasPrimaryFocus, isTrue, reason: 'the open tab');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    expect(focusedLabel(), 'Back');

    // Switching lists with focus on a song leaves exactly one highlighted
    // row, also after moving down (no ghost from the other list).
    int lit() => t
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byType(TrackRow),
            matching: find.byType(CustomPaint),
          ),
        )
        .where((p) => p.painter.runtimeType.toString() == '_FacePainter')
        .length;
    Focus.of(t.element(find.text('Lily Pads'))).requestFocus();
    await settle();
    expect(lit(), 1);
    // A song lit: the seek bar stays hidden, and Left never lands on it.
    double seekShown() => t
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.bySemanticsLabel('Seek'),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(seekShown(), 0);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    expect(focusedLabel(), isNot('Seek'));
    Focus.of(t.element(find.text('Lily Pads'))).requestFocus();
    await settle();
    for (final step in [1, -1, 1]) {
      Actions.invoke(
        FocusManager.instance.primaryFocus!.context!,
        TabIntent(step),
      );
      await settle();
      expect(lit(), 1, reason: 'after switching list ($step)');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle();
      expect(lit(), 1, reason: 'after moving down ($step)');
    }
    // Triangle / Y (P): from deep in the list straight to the pod's Play,
    // and again back to the song.
    final song = FocusManager.instance.primaryFocus;
    Actions.invoke(song!.context!, const PodIntent());
    await t.pump();
    expect(focusedLabel(), anyOf('Pause', 'Play'));
    // Down from Play stays on Play (it used to drop to the first song).
    Actions.invoke(
      FocusManager.instance.primaryFocus!.context!,
      const DirectionalFocusIntent(TraversalDirection.down),
    );
    await t.pump();
    expect(focusedLabel(), anyOf('Pause', 'Play'));
    // Along the pod from Play: previous, next, volume (on TV too), Playing
    // on (no Settings for someone who isn't an admin: Library is all it has).
    for (final want in ['Previous', 'Next', 'Volume', 'Playing on']) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      expect(focusedLabel(), want);
    }
    for (var i = 0; i < 4; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pump();
    }
    expect(focusedLabel(), anyOf('Pause', 'Play'));
    // Left of Play: the song's timeline over the art lights up; Right goes
    // back to Play. (The gamepad sends the move itself, not a key.)
    Actions.invoke(
      FocusManager.instance.primaryFocus!.context!,
      const DirectionalFocusIntent(TraversalDirection.left),
    );
    await t.pump();
    expect(focusedLabel(), 'Seek');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    expect(focusedLabel(), anyOf('Pause', 'Play'));
    expect(audio.seeks, isEmpty, reason: 'only lit: no seeking');
    // Anything in the pod lit: the seek bar shows.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle();
    expect(focusedLabel(), 'Previous');
    expect(seekShown(), 1);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    // Select starts moving along it; Back stops, still on it.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle();
    expect(audio.seeks.last, const Duration(seconds: 10));
    expect(focusedLabel(), 'Seek');
    await t.binding.handlePopRoute();
    await settle();
    expect(focusedLabel(), 'Seek', reason: 'Back stopped moving, page stays');
    expect(find.bySemanticsLabel('Previous'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    expect(focusedLabel(), anyOf('Pause', 'Play'));
    Actions.invoke(
      FocusManager.instance.primaryFocus!.context!,
      const PodIntent(),
    );
    await t.pump();
    expect(FocusManager.instance.primaryFocus, song);

    await t.tap(find.text('Album'));
    await settle();

    // X on a song: Play next puts it after the current one.
    final fog = music.queue.first;
    music.playNext(jf, [fog]);
    expect(music.queue.map((s) => s.name), [
      'Morning Fog',
      'Still Water',
      'Morning Fog',
      'Lily Pads',
    ]);
    music.removeAt(0); // before the current song: the current one stays
    expect(music.current?.name, 'Still Water');
    music.addToQueue(jf, [fog]);
    expect(music.queue.last.name, 'Morning Fog');
    // Moving songs: the current one keeps playing wherever it lands.
    music.move(0, 1); // Still Water (playing) down a place
    expect(music.queue.map((s) => s.name).take(2), [
      'Morning Fog',
      'Still Water',
    ]);
    expect(music.current?.name, 'Still Water');
    music.move(1, -1); // and back up
    expect(music.queue.first.name, 'Still Water');
    expect(music.current?.name, 'Still Water');
    music.move(0, -1); // off the top: nothing happens
    expect(music.queue.first.name, 'Still Water');
    // A dragged song dropped further along, then back (queue drag).
    final order = music.queue.map((s) => s.name).toList();
    music.reorder(1, 3);
    expect(music.queue.map((s) => s.name), [
      order[0],
      order[2],
      order[3],
      order[1],
    ]);
    music.reorder(3, 1);
    expect(music.queue.map((s) => s.name), order);
    expect(music.current?.name, 'Still Water');

    music.next();
    await settle();
    expect(music.current?.name, 'Morning Fog');
    expect(music.playingFrom, isNull, reason: 'added on its own, no album');

    // A song added from another album: Now Playing opens that album.
    music.addToQueue(jf, [
      MediaItem({'Id': 'x', 'Name': 'Elsewhere', 'AlbumId': 'al9'}),
    ]);
    music.jumpTo(music.queue.length - 1);
    await settle();
    expect(music.playingFrom?.id, 'al9');
    music.jumpTo(0);
    await settle();
    expect(music.playingFrom?.id, 'al1', reason: 'started from the album');

    // Shuffle keeps the playing song first and puts the order back when off.
    final before = [for (final t in music.queue) t.id];
    music.shuffle = true;
    expect(music.current?.id, before[music.index == 0 ? 0 : 0]);
    expect(music.index, 0);
    expect({for (final t in music.queue) t.id}, before.toSet());
    music.shuffle = false;
    expect([for (final t in music.queue) t.id], before);

    // Repeat all: next from the last song goes back to the first.
    music.repeat = MusicRepeat.all;
    music.jumpTo(music.queue.length - 1);
    await settle();
    music.next();
    await settle();
    expect(music.index, 0);
    music.repeat = MusicRepeat.off;
    await music.stop();
    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.runAsync(server.close);
  });

  testWidgets('mini player: lane, R3 jump, disc on a pod page', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    VideoPlayerPlatform.instance = _FakeAudio();
    final jf = Jellyfin(
      'http://127.0.0.1:9',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final music = MusicPlayer();
    final lane = PodLane();
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        navigatorObservers: [lane],
        theme: honuTheme(),
        builder: (_, child) => Shortcuts(
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.keyP): PodIntent(),
          },
          child: MiniPlayerHost(
            music: music,
            lane: lane,
            navigatorKey: nav,
            child: child!,
          ),
        ),
        home: const Scaffold(body: Focus(autofocus: true, child: SizedBox())),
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

    double podOpacity() => t
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.text('Lily Pads'),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;

    await music.play(jf, [
      MediaItem({'Id': 't2', 'Type': 'Audio', 'Name': 'Lily Pads'}),
    ]);
    await settle();
    expect(find.text('Lily Pads'), findsOneWidget);
    expect(podOpacity(), 1, reason: 'full mini player on a browse page');

    // P (R3) jumps to play/pause; Esc (B) goes back to the page.
    final page = FocusManager.instance.primaryFocus;
    await t.sendKeyEvent(LogicalKeyboardKey.keyP);
    await t.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'mini play');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(FocusManager.instance.primaryFocus, page);

    // A page with its own pod: the pill goes, the disc stays (nested).
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) =>
            PodPage(lane: lane, mode: LaneMode.nested, child: const Scaffold()),
      ),
    );
    await settle();
    expect(podOpacity(), 0);
    expect(find.bySemanticsLabel('Now playing: Lily Pads'), findsOneWidget);

    // A on the disc opens the queue page: the playing song, then up next.
    await t.sendKeyEvent(LogicalKeyboardKey.keyP); // the nested disc
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle();
    expect(find.text('NOW PLAYING'), findsOneWidget);
    expect(find.text('Lily Pads'), findsWidgets);
    expect(find.text('Album'), findsNothing, reason: 'only the queue');

    await music.stop();
    await t.pumpWidget(const SizedBox());
    jf.close();
  });

  testWidgets('mini player: the disc sits in its circle on a short window', (
    t,
  ) async {
    // A 16:9 laptop less its title bar and taskbar: under 1080 tall.
    t.view.physicalSize = const Size(1920, 960);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    VideoPlayerPlatform.instance = _FakeAudio();
    final jf = Jellyfin(
      'http://127.0.0.1:9',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final music = MusicPlayer();
    final lane = PodLane();
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        navigatorObservers: [lane],
        theme: honuTheme(),
        builder: (_, child) => MiniPlayerHost(
          music: music,
          lane: lane,
          navigatorKey: nav,
          child: child!,
        ),
        home: const Scaffold(body: SizedBox()),
      ),
    );
    await music.play(jf, [
      MediaItem({'Id': 't2', 'Type': 'Audio', 'Name': 'Lily Pads'}),
    ]);
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
    final pod = t.getRect(find.byType(HonuPod));
    final disc = t.getRect(
      find
          .byWidgetPredicate(
            (w) => w is Focus && w.focusNode?.debugLabel == 'mini disc',
          )
          .first,
    );
    // The circle: 130 wide, 10 in from the pod's top-left corner.
    final circle = pod.topLeft + const Offset(75, 75);
    expect((disc.center - circle).distance, lessThan(2));
    expect(pod.bottom, lessThanOrEqualTo(960), reason: 'on screen');

    await music.stop();
    await t.pumpWidget(const SizedBox());
    jf.close();
  });

  testWidgets('music tab: view chips, genre filter in Sort', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final asked = <String>[];
    final server = (await t.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final q = req.uri.queryParameters;
        asked.add('${req.uri.path}?${req.uri.query}');
        final reply = switch (req.uri.path) {
          '/Artists/AlbumArtists' => {
            'TotalRecordCount': 1,
            'Items': [
              {'Id': 'ar1', 'Type': 'MusicArtist', 'Name': 'Lowland Choir'},
            ],
          },
          '/Genres' => {
            'Items': [
              {'Name': 'Jazz'},
            ],
          },
          '/Items'
              when q['includeItemTypes'] == 'MusicAlbum' &&
                  q['startIndex'] != null =>
            {
              'TotalRecordCount': 1,
              'Items': [
                {'Id': 'al1', 'Type': 'MusicAlbum', 'Name': 'Still Water'},
              ],
            },
          '/Items'
              when q['includeItemTypes'] == 'Audio' &&
                  q['startIndex'] != null =>
            {
              'TotalRecordCount': 1,
              'Items': [
                {
                  'Id': 's1',
                  'Type': 'Audio',
                  'Name': 'Lily Pads',
                  'AlbumId': 'al1',
                  'Album': 'Still Water',
                  'ArtistItems': [
                    {'Id': 'ar1', 'Name': 'Lowland Choir'},
                  ],
                },
              ],
            },
          _ => {'Items': <Object>[], 'TotalRecordCount': 0},
        };
        req.response.write(jsonEncode(reply));
        await req.response.close();
      });
      return server;
    }))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    await t.pumpWidget(
      HonuServices(
        store: ProfileStore(dir, _NoVault()),
        settings: HonuSettings(dir),
        music: MusicPlayer(),
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          theme: honuTheme(),
          home: Scaffold(
            body: MusicView(
              jellyfin: jf,
              library: (id: 'mu', name: 'Music', collectionType: 'music'),
            ),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await settle();
    for (final chip in ['For you', 'Albums', 'Artists', 'Playlists', 'Songs']) {
      expect(find.text(chip), findsOneWidget);
    }
    expect(find.text('Genres'), findsNothing, reason: 'a filter in Sort');
    expect(find.textContaining('Sort ·'), findsNothing, reason: 'For you');

    await t.tap(find.text('Artists'));
    await settle();
    expect(find.text('Lowland Choir'), findsOneWidget);
    expect(find.text('Sort · Name'), findsOneWidget);

    // Down from the view pill: the list's first item; Up: the chosen view.
    String? focused() => FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<HonuFocusable>()
        ?.semanticLabel;
    Focus.of(t.element(find.text('Artists'))).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(focused(), 'Lowland Choir');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(
      FocusManager.instance.primaryFocus,
      Focus.of(t.element(find.text('Artists'))),
      reason: 'back on the chosen view',
    );

    await t.tap(find.text('Albums'));
    await settle();
    expect(find.text('Still Water'), findsOneWidget);
    await t.tap(find.text('Sort · Name'));
    await settle();
    await t.tap(find.text('Jazz'));
    await settle();
    expect(asked.last, contains('genres=Jazz'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle();
    expect(find.text('Sort · Name · 1 filter'), findsOneWidget);

    // Songs: X on a song opens its menu, with its artist and album.
    Focus.of(t.element(find.text('Songs'))).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle();
    Focus.of(t.element(find.text('Lily Pads'))).requestFocus();
    await t.pump();
    Actions.invoke(
      FocusManager.instance.primaryFocus!.context!,
      const MenuIntent(),
    );
    await settle();
    expect(find.text('Play next'), findsOneWidget);
    expect(find.text('Go to artist'), findsOneWidget);
    expect(find.text('Go to album'), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle();

    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.runAsync(server.close);
  });

  testWidgets('long album: Triangle, then along the pod to Playing on', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    VideoPlayerPlatform.instance = _FakeAudio();
    final server = (await t.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final q = req.uri.queryParameters;
        final reply = switch (req.uri.path) {
          '/Items/al1' => {'Id': 'al1', 'Type': 'MusicAlbum', 'Name': 'Long'},
          '/Items' when q['parentId'] == 'al1' => {
            'Items': [
              for (var i = 0; i < 24; i++)
                {
                  'Id': 't$i',
                  'Type': 'Audio',
                  'Name': 'Song $i',
                  'IndexNumber': i + 1,
                  'RunTimeTicks': 1920000000,
                },
            ],
          },
          _ => <String, Object?>{},
        };
        req.response.write(jsonEncode(reply));
        await req.response.close();
      });
      return server;
    }))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final music = MusicPlayer();
    await t.pumpWidget(
      HonuServices(
        store: ProfileStore(dir, _NoVault()),
        settings: HonuSettings(dir),
        music: music,
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          theme: honuTheme(),
          home: AlbumPage(
            jellyfin: jf,
            album: MediaItem({
              'Id': 'al1',
              'Type': 'MusicAlbum',
              'Name': 'Long',
            }),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    String? focused() => FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<HonuFocusable>()
        ?.semanticLabel;
    await settle();
    await t.tap(find.text('Song 0'));
    await settle();
    Focus.of(t.element(find.text('Song 2'))).requestFocus();
    await settle();
    Actions.invoke(
      FocusManager.instance.primaryFocus!.context!,
      const PodIntent(),
    );
    await t.pump();
    expect(focused(), anyOf('Pause', 'Play'));
    for (final want in ['Previous', 'Next', 'Volume', 'Playing on']) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      expect(focused(), want, reason: 'songs below the list are skipped');
    }

    await music.stop();
    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.runAsync(server.close);
  });
  testWidgets(
    'long album, slow songs: Pause from the click on, and the list keeps its place',
    (t) async {
      t.view.physicalSize = const Size(1920, 1080);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      desktopLayout = true;
      addTearDown(() => desktopLayout = false);
      final audio = _FakeAudio();
      VideoPlayerPlatform.instance = audio;
      final server = (await t.runAsync(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((req) async {
          final q = req.uri.queryParameters;
          final reply = switch (req.uri.path) {
            '/Items/al1' => {'Id': 'al1', 'Type': 'MusicAlbum', 'Name': 'Long'},
            '/Items' when q['parentId'] == 'al1' => {
              'Items': [
                for (var i = 0; i < 24; i++)
                  {
                    'Id': 't$i',
                    'Type': 'Audio',
                    'Name': 'Song $i',
                    'IndexNumber': i + 1,
                    'RunTimeTicks': 1920000000,
                  },
              ],
            },
            _ => <String, Object?>{},
          };
          req.response.write(jsonEncode(reply));
          await req.response.close();
        });
        return server;
      }))!;
      final jf = Jellyfin(
        'http://127.0.0.1:${server.port}',
        deviceId: 'd',
        token: 't',
        userId: 'u',
      );
      final dir = Directory.systemTemp.createTempSync('honu');
      addTearDown(() => dir.deleteSync(recursive: true));
      final music = MusicPlayer();
      await t.pumpWidget(
        HonuServices(
          store: ProfileStore(dir, _NoVault()),
          settings: HonuSettings(dir),
          music: music,
          homeBuilder: (_) => const SizedBox(),
          child: MaterialApp(
            theme: honuTheme(),
            home: AlbumPage(
              jellyfin: jf,
              album: MediaItem({
                'Id': 'al1',
                'Type': 'MusicAlbum',
                'Name': 'Long',
              }),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump(const Duration(milliseconds: 60));
        }
      }

      await settle();
      ScrollPosition list() =>
          Scrollable.of(t.element(find.text('Song 3'))).position;
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      for (final n in [3, 5, 6]) {
        final open = audio.slow = Completer<void>();
        final at = t.getCenter(find.text('Song $n'));
        await mouse.moveTo(at);
        await mouse.down(at);
        await mouse.up();
        await settle();
        expect(music.playing, isFalse, reason: 'still opening');
        expect(find.bySemanticsLabel('Pause'), findsOneWidget);
        // The page redrawn meanwhile (the pointer onto the art).
        await mouse.moveTo(const Offset(200, 500));
        await settle();
        open.complete();
        await settle();
        expect(music.playing, isTrue);
        expect(find.bySemanticsLabel('Pause'), findsOneWidget);
        final row = t.widget<TrackRow>(
          find.ancestor(
            of: find.text('Song $n'),
            matching: find.byType(TrackRow),
          ),
        );
        expect(
          (row.playing, row.paused),
          (true, false),
          reason: 'its bars move',
        );
        expect(list().pixels, n * 64);
        await t.pump(const Duration(seconds: 4)); // the mouse still
        await settle();
        expect(list().pixels, n * 64, reason: 'not back at the start');
      }

      await music.stop();
      await t.pumpWidget(const SizedBox());
      jf.close();
      await t.runAsync(server.close);
    },
  );
  testWidgets('playlist: Playlist tab, its own Settings in the side panel', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    VideoPlayerPlatform.instance = _FakeAudio();
    final server = (await t.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final reply = switch (req.uri.path) {
          '/Items/pl1' => {'Id': 'pl1', 'Type': 'Playlist', 'Name': 'Pearl'},
          '/Playlists/pl1/Items' => {
            'Items': [
              for (var i = 0; i < 3; i++)
                {
                  'Id': 't$i',
                  'Type': 'Audio',
                  'Name': 'Song $i',
                  'RunTimeTicks': 1920000000,
                },
            ],
          },
          '/Playlists/pl1/Users/u' => {'CanEdit': true},
          // Honu Social: who made it, and who else may edit it.
          '/HonuSocial/PlaylistOwners' => [
            {
              'Id': 'pl1',
              'Owner': 'Alex',
              'Editors': [
                {'Id': 'a', 'Name': 'Ana'},
                {'Id': 'b', 'Name': 'Bo'},
              ],
            },
          ],
          // An admin: the Library panel would offer Images.
          '/Users/Me' => {
            'Policy': {'IsAdministrator': true},
          },
          _ => <String, Object?>{},
        };
        req.response.write(jsonEncode(reply));
        await req.response.close();
      });
      return server;
    }))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final music = MusicPlayer();
    await t.pumpWidget(
      HonuServices(
        store: ProfileStore(dir, _NoVault()),
        settings: HonuSettings(dir),
        music: music,
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          theme: honuTheme(),
          home: AlbumPage(
            jellyfin: jf,
            album: MediaItem({
              'Id': 'pl1',
              'Type': 'Playlist',
              'Name': 'Pearl',
            }),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    await settle();
    // Its maker in the artist's place, the other editors as a count; no
    // format in a playlist's pod.
    expect(find.text('ALEX +2'), findsOneWidget);
    expect(find.textContaining('FLAC'), findsNothing);
    // Not playing: Settings pulls in the playlist's own panel.
    await t.tap(find.bySemanticsLabel('Playlist options'));
    await settle();
    expect(find.text('Edit playlist'), findsOneWidget);
    expect(find.text('Delete playlist'), findsOneWidget);
    // TV's way to everyone who may edit it.
    await t.tap(find.text('Made by'));
    await settle();
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('Bo'), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle();
    // Not the Library's Images: the cover is chosen in Edit playlist.
    expect(find.text('Images'), findsNothing);
    // Back closes it.
    await t.binding.handlePopRoute();
    await settle();
    expect(find.text('Edit playlist'), findsNothing);

    await t.tap(find.text('Song 1'));
    await settle();
    expect(music.current?.name, 'Song 1');
    // Playing: the tabs say Playlist, and the player pod's Settings is the
    // playlist's too.
    expect(find.text('Playlist'), findsWidgets);
    expect(find.text('Album'), findsNothing);
    await t.tap(find.bySemanticsLabel('Options'));
    await settle();
    expect(find.text('Edit playlist'), findsOneWidget);
    expect(find.text('Images'), findsNothing);
    // The playing song's equaliser sits on its art.
    expect(
      find.descendant(
        of: find.byType(ClipRect),
        matching: find.byType(MusicEqualiser),
      ),
      findsOneWidget,
    );

    await music.stop();
    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.runAsync(server.close);
  });
}
