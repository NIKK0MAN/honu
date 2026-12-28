// Jams: the host's device does what guests ask and says who
// added each song; a guest sees the jam as the host's device, and their own
// music comes back, paused, when the jam is over.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/desktop_bridge.dart';
import 'package:honu/core/playback/remote.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/playback/devices.dart';
import 'package:honu/core/playback/jams.dart';
import 'package:honu/core/playback/music.dart';
import 'package:honu/core/playback/volume.dart';
import 'package:honu/features/music/jam_faces.dart';
import 'package:honu/features/music/jam_sheet.dart';
import 'package:honu/features/social/presence.dart';
import 'package:honu/features/social/social.dart';
import 'package:flutter/services.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/nav.dart';
import 'package:honu/ui/sheet.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _FakeAudio extends VideoPlayerPlatform with MockPlatformInterfaceMixin {
  final opened = <String>[];
  var _id = 0;
  final _events = <int, StreamController<VideoEvent>>{};

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource d) async {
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
  @override
  Future<void> seekTo(int id, Duration to) async {}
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

Map<String, Object?> _jam(String role, {List<String> items = const []}) => {
  'Id': 'j1',
  'Host': {'Id': role == 'host' ? 'u' : 'h', 'Name': 'Alex'},
  'DeviceId': role == 'host' ? 'd' : 'box',
  'GuestsControl': false,
  'Members': [
    {'Id': 'g1', 'Name': 'Mika'},
    if (role == 'member') {'Id': 'u', 'Name': 'Me'},
  ],
  'Invited': const [],
  'Items': [
    for (final (i, id) in items.indexed)
      {'ItemId': id, 'AddedBy': i == 1 ? 'g1' : null},
  ],
  'Index': 0,
  'PositionMs': 1000,
  'Playing': true,
  'Volume': 60,
  'AgeMs': 0,
  'Role': role,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  late HttpServer server;
  late Jellyfin jf;
  var listed = <Map<String, Object?>>[];
  var todo = <Map<String, Object?>>[];
  final posted = <String>[];
  final acks = <int>[], stopped = <String>[], states = <List?>[];
  final playing = <bool>[]; // as the host said, each time
  var over = false; // the jam, when joined
  String? have; // the queues said to be here already
  final asked = <String>[], missing = <String>{};

  setUp(() async {
    VideoPlayerPlatform.instance = _FakeAudio();
    listed = [];
    todo = [];
    posted.clear();
    acks.clear();
    states.clear();
    playing.clear();
    asked.clear();
    stopped.clear();
    over = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      final path = req.uri.path;
      if (path == '/HonuSocial/Jams') have = req.uri.queryParameters['have'];
      if (req.method != 'GET') posted.add('${req.method} $path');
      if (path == '/Items') asked.add('${req.uri}');
      final Object? reply = switch (path) {
        '/HonuSocial/Jams' => listed,
        '/Sessions' || '/HonuSocial/Queues' => const [], // no other devices
        '/HonuSocial/Jam/j1/State' => () {
          final said = jsonDecode(body) as Map;
          acks.add(said['Ack'] as int);
          states.add((said['State'] as Map)['Items'] as List?);
          playing.add((said['State'] as Map)['Playing'] as bool);
          final t = todo;
          todo = [];
          return t;
        }(),
        '/HonuSocial/Jam/j1/Join' => over ? null : _jam('member'),
        '/HonuSocial/Jam' => () {
          listed = [_jam('host')];
          return _jam('host');
        }(),
        '/Items' => {
          'Items': [
            for (final id in req.uri.queryParameters['ids']!.split(','))
              if (!missing.contains(id))
                {'Id': id, 'Type': 'Audio', 'Name': 'Song $id'},
          ],
        },
        _ => <String, Object?>{},
      };
      if (path == '/Sessions/Playing/Stopped') {
        stopped.add((jsonDecode(body) as Map)['ItemId'] as String);
      }
      if (reply == null) req.response.statusCode = 404;
      req.response.write(jsonEncode(reply));
      await req.response.close();
    });
    jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
  });

  tearDown(() async {
    jams.detach();
    await server.close(force: true);
  });

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 300));

  test('the host adds guests\' songs and knows who added them', () async {
    final music = MusicPlayer();
    await music.play(jf, [
      MediaItem({'Id': 's1', 'Type': 'Audio'}),
    ], here: true);
    listed = [
      _jam('host', items: ['s1']),
    ];
    todo = [
      {
        'Seq': 1,
        'By': 'g1',
        'Kind': 'Add',
        'ItemIds': ['s2'],
      },
      // A guest allowed to control turns it down.
      {'Seq': 2, 'By': 'g1', 'Kind': 'Volume', 'Volume': 40},
    ];
    jams.attach(jf, music);
    // Both done, however busy the machine (5 seconds at most).
    for (var i = 0; i < 50 && appVolume.value != 0.4; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect([for (final s in music.queue) s.id], ['s1', 's2']);
    expect(appVolume.value, 0.4);
    appVolume.value = 1;
    expect(jams.addedBy(music, 1), 'Mika');
    expect(jams.addedBy(music, 0), isNull, reason: 'the host\'s own');
    expect(jams.offer, isNull);
    expect(music.holdAtEnd?.call(), isTrue, reason: 'hosting: the pod stays');
    await music.stop();
  });

  test('media keys are the film\'s while one is open over music', () async {
    final music = MusicPlayer();
    await music.play(jf, [
      MediaItem({'Id': 's1', 'Type': 'Audio'}),
    ], here: true);
    final keys = NowPlayingBridge(music), film = <Object?>[];
    filmCommands = (c) => film.add(c.data['Command']);
    addTearDown(() => filmCommands = null);
    music.underVideo = true;
    for (final key in ['play', 'pause', 'toggle', 'next']) {
      keys.apply(key, null);
    }
    expect(film, ['Unpause', 'Pause', 'PlayPause']);
    expect(music.playing, isTrue, reason: 'the pause key left it alone');
    music.underVideo = false;
    keys.apply('pause', null);
    expect(film, hasLength(3), reason: 'no film: the music\'s again');
    expect(music.playing, isFalse);
    await music.stop();
  });

  test('a jam goes on with the host\'s phone locked', () async {
    phoneLayout = true;
    final binding = TestWidgetsFlutterBinding.instance;
    addTearDown(() {
      phoneLayout = false;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    listed = [_jam('host')];
    jams.attach(jf, MusicPlayer());
    await settle();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    final before = acks.length;
    await Future<void>.delayed(const Duration(milliseconds: 2300));
    expect(acks.length, greaterThan(before));
  });

  test(
    'a guest: the jam is the host\'s device; own music back, paused',
    () async {
      final music = MusicPlayer();
      await music.play(jf, [
        MediaItem({'Id': 's9', 'Type': 'Audio'}),
      ], here: true);
      devices.attach(jf);
      jams.attach(jf, music);
      await settle();
      listed = [
        _jam('member', items: ['s1', 's2']),
      ];
      await jams.join(Jam.fromJson(_jam('none')));
      expect(music.active, isFalse, reason: 'own music paused away');
      await settle();
      final d = devices.elsewhere!;
      expect(d.name, 'Alex');
      expect(d.queue, ['s1', 's2']);
      expect(d.playing?.id, 's1');
      expect(d.volume, 0.6, reason: 'the host\'s volume');
      expect(jams.addedBy(music, 1), isNull, reason: 'not the guest\'s queue');

      // A song from the album menu goes to the jam.
      expect(
        await devices.sendSongs('PlayLast', [
          MediaItem({'Id': 's3'}),
        ], 0),
        isTrue,
      );
      expect(posted, contains('POST /HonuSocial/Jam/j1/Command'));

      listed = []; // the host ended it
      await jams.lookNow();
      expect(music.current?.id, 's9');
      expect(music.playing, isFalse);
      devices.detach();
      await music.stop();
    },
  );

  test('the host sends its queue again only once it changes', () async {
    final music = MusicPlayer();
    await music.play(jf, [
      MediaItem({'Id': 's1', 'Type': 'Audio'}),
    ], here: true);
    const rev = '61616161616161616161616161616161';
    listed = [
      {
        ..._jam('host', items: ['s1']),
        'ItemsRev': rev,
      },
    ];
    jams.attach(jf, music);
    await settle();
    await jams.lookNow();
    expect(states.first, isNotNull);
    expect(states.last, isNull, reason: 'the same songs');
    // The server leaves out what this one has: it's still known.
    listed = [
      {...listed.single, 'Items': null},
    ];
    await jams.lookNow();
    expect(jams.hosting!.items.single.id, 's1');
    expect(have, rev);
    music.addToQueue(jf, [
      MediaItem({'Id': 's2', 'Type': 'Audio'}),
    ]);
    await jams.lookNow();
    expect(states.last, hasLength(2));
    // An older Honu Social needs it every time.
    listed = [
      _jam('host', items: ['s1', 's2']),
    ];
    await jams.lookNow();
    expect(states.last, hasLength(2));
    await music.stop();
  });

  group('a guest\'s press', () {
    // The host's report, made [age] ago.
    Map<String, Object?> report({bool playing = true, int age = 0}) => {
      ..._jam('member', items: ['s1', 's2']),
      'GuestsControl': true,
      'Playing': playing,
      'AgeMs': age,
    };

    setUp(() async {
      listed = [report()];
      jams.attach(jf, MusicPlayer());
      await settle();
    });

    test('shows at once, and an older report doesn\'t undo it', () async {
      expect(jams.guestDevice!.paused, isFalse);
      unawaited(jams.control('PlayPause'));
      expect(jams.guestDevice!.paused, isTrue, reason: 'before any answer');
      final at = jams.positionNow();
      await settle();
      expect(jams.positionNow(), at, reason: 'the clock stands still too');
      listed = [report(age: 1500)]; // made before the press
      await jams.lookNow();
      expect(jams.guestDevice!.paused, isTrue);
      listed = [report()]; // after it, but the host hasn't got to it
      await jams.lookNow();
      expect(jams.guestDevice!.paused, isTrue);
      listed = [report(playing: false)]; // done
      await jams.lookNow();
      listed = [report()]; // the host plays on: that's news
      await jams.lookNow();
      expect(jams.guestDevice!.paused, isFalse);
    });

    test('the next song and the volume show at once', () async {
      unawaited(jams.control('Next'));
      expect(jams.guestDevice!.queueIndex, 1);
      expect(jams.guestDevice!.playing?.id, 's2');
      expect(jams.positionNow(), lessThan(const Duration(seconds: 1)));
      unawaited(jams.control('Volume', volume: 20));
      expect(jams.guestDevice!.volume, 0.2);
      expect(jams.guestDevice!.queueIndex, 1);
      await settle();
    });

    test('never carried out: back to the truth', () async {
      unawaited(jams.control('PlayPause'));
      await Future<void>.delayed(const Duration(seconds: 4));
      expect(jams.guestDevice!.paused, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(jams.guestDevice!.paused, isFalse);
    });
  });

  test('the host tells of a pause at once, not at the next round', () async {
    final music = MusicPlayer();
    await music.play(jf, [
      MediaItem({'Id': 's1', 'Type': 'Audio'}),
    ], here: true);
    listed = [
      _jam('host', items: ['s1']),
    ];
    todo = [
      {'Seq': 9, 'By': 'g1', 'Kind': 'PlayPause'},
    ];
    jams.attach(jf, music);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(music.playing, isFalse);
    expect(playing, [true, false]);
    await music.stop();
  });

  test('joining a jam that is over leaves your music playing', () async {
    final music = MusicPlayer();
    await music.play(jf, [
      MediaItem({'Id': 's9', 'Type': 'Audio'}),
    ], here: true);
    jams.attach(jf, music);
    await settle();
    over = true;
    await jams.join(Jam.fromJson(_jam('none')));
    expect(music.current?.id, 's9');
    expect(music.playing, isTrue);
    await music.stop();
  });

  test('the song that stops is the one reported as stopped', () async {
    MediaItem song(String id) => MediaItem({'Id': id, 'Type': 'Audio'});
    final music = MusicPlayer();
    await music.play(jf, [song('a1'), song('a2')], here: true);
    await music.play(jf, [song('b1'), song('b2')], here: true);
    music.removeAt(0);
    await settle();
    expect(stopped, ['a1', 'b1']);
    await music.stop();
  });

  test('an invite offers the jam pod; Decline turns it down', () async {
    listed = [_jam('invited')];
    jams.attach(jf, MusicPlayer());
    await settle();
    expect(jams.offer?.invited, isTrue);
    expect(jams.offer?.jam.hostName, 'Alex');
    await jams.dismiss(jams.offer!.jam);
    expect(jams.offer, isNull);
    expect(posted, contains('POST /HonuSocial/Jam/j1/Leave'));
    await jams.lookNow();
    expect(jams.offer, isNull, reason: 'still listed a moment: stays hidden');

    // Declined by accident: the host invites again, and it shows again.
    listed = [];
    await jams.lookNow();
    listed = [_jam('invited')];
    await jams.lookNow();
    expect(jams.offer?.invited, isTrue);
  });

  testWidgets('Start a jam: choose who to invite, then Start', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final social = Social(jf)
      ..friends = [
        Friend({'Id': 'f1', 'Name': 'Ola', 'Status': 'online'}),
      ];
    Social.current = social;
    addTearDown(() => Social.current = null);
    await t.runAsync(() async {
      jams.attach(jf, MusicPlayer());
      await settle();
    });
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showHonuSheet<void>(context, const JamSheet()),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Start a jam'), findsOneWidget);
    await t.tap(find.text('Ola'));
    await t.pump();
    await t.tap(find.text('Start'));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump();
    }
    expect(
      posted,
      containsAllInOrder([
        'POST /HonuSocial/Jam',
        'POST /HonuSocial/Jam/j1/Invite/f1',
      ]),
    );
    expect(find.text('Start a jam'), findsNothing, reason: 'closed');
    jams.detach();
    jf.close();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16)); // idle connections close
  });

  testWidgets('an invite opens as the host\'s pod; Join is a bumper stop', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    listed = [_jam('invited')];
    final social = Social(jf)
      ..available = true
      ..friends = [
        Friend({'Id': 'h', 'Name': 'Alex', 'Status': 'online'}),
      ];
    await t.runAsync(() async {
      jams.attach(jf, MusicPlayer());
      await settle();
    });
    final key = GlobalKey<PresenceState>();
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: Presence(
                  key: key,
                  social: social,
                  onSettings: () async {},
                  onOpen: (_) {},
                  onProfile: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Alex'), findsOneWidget, reason: 'the host\'s pod');
    expect(find.text('Join'), findsOneWidget);
    expect(
      key.currentState!.order.length,
      2,
      reason: 'only Join and Decline while it shows',
    );
    // Do not disturb hides it; back to Online, it's there again.
    Future<void> status(HonuStatus to) async {
      // As setStatus does, without the server (its timers on this clock).
      social.mine = to;
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      social.notifyListeners();
      await t.pump(const Duration(seconds: 1));
    }

    await status(HonuStatus.doNotDisturb);
    expect(find.text('Join'), findsNothing, reason: 'hidden in DND');
    await status(HonuStatus.online);
    expect(find.text('Join'), findsOneWidget, reason: 'back after DND');
    key.currentState!.order.first.requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump();
    }
    expect(posted, contains('POST /HonuSocial/Jam/j1/Join'));
    jams.detach();
    jf.close();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16));
  });

  test('a song the server doesn\'t have is asked for once', () async {
    listed = [
      _jam('member', items: ['gone']),
    ];
    missing.add('gone');
    addTearDown(missing.clear);
    jams.attach(jf, MusicPlayer());
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    for (var i = 0; i < 3; i++) {
      await jams.lookNow();
      await settle();
    }
    expect(asked.where((a) => a.contains('gone')), hasLength(1));
  });

  for (final phone in [false, true]) {
    testWidgets('more people than a pod holds: "+N" lists them, a guest too '
        '(${phone ? 'phone' : 'desktop'})', (t) async {
      desktopLayout = !phone;
      phoneLayout = phone;
      t.view.physicalSize = phone
          ? const Size(402, 874)
          : const Size(1920, 1080);
      t.view.devicePixelRatio = 1;
      addTearDown(() {
        desktopLayout = phoneLayout = false;
        t.view.reset();
      });
      listed = [
        {
          ..._jam('member'),
          'Members': [
            for (final n in ['Mika', 'Kai', 'Noor', 'Theo', 'Sam'])
              {'Id': n, 'Name': n},
          ],
        },
      ];
      Future<void> wait() async {
        for (var i = 0; i < 10; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump(const Duration(milliseconds: 100));
        }
      }

      devices.attach(jf);
      jams.attach(jf, MusicPlayer());
      await wait();
      expect(jams.joined, isNotNull);
      await t.pumpWidget(
        MaterialApp(
          theme: honuTheme(),
          home: const Scaffold(body: Center(child: JamFaces())),
        ),
      );
      expect(JamFaces.count, 4);
      expect(find.text('+3'), findsOneWidget);
      await t.tap(find.text('+3'));
      await wait();
      expect(find.text('Jam · 6 people'), findsOneWidget);
      expect(find.text('Sam'), findsOneWidget);
      expect(t.takeException(), isNull);
      jams.detach();
      devices.detach();
      jf.close();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 16));
    });
  }
}
