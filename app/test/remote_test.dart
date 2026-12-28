// Commands from your other devices applied to the music here.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/playback/devices.dart';
import 'package:honu/core/playback/music.dart';
import 'package:honu/core/playback/remote.dart';
import 'package:honu/core/playback/remote_music.dart';
import 'package:honu/core/playback/volume.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _FakeAudio extends VideoPlayerPlatform with MockPlatformInterfaceMixin {
  final calls = <String>[];
  var _id = 0;
  final _events = <int, StreamController<VideoEvent>>{};

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource d) async {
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
  Future<void> play(int id) async => calls.add('play');
  @override
  Future<void> pause(int id) async => calls.add('pause');
  @override
  Future<void> seekTo(int id, Duration to) async =>
      calls.add('seek ${to.inSeconds}');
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

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('another device hands music over, then controls it', (t) async {
    final audio = _FakeAudio();
    VideoPlayerPlatform.instance = audio;
    final server = (await t.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final ids = req.uri.queryParameters['ids']?.split(',') ?? const [];
        req.response.write(
          jsonEncode(
            req.uri.path == '/Items'
                ? {
                    'Items': [
                      for (final id in ids)
                        {'Id': id, 'Type': 'Audio', 'Name': 'Song $id'},
                    ],
                  }
                : {},
          ),
        );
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
    final music = MusicPlayer();
    // "Continue here": the queue from the other device, at its song and
    // moment.
    await t.runAsync(
      () => applyRemote(music, jf, (
        type: 'Play',
        data: {
          'PlayCommand': 'PlayNow',
          'ItemIds': ['a', 'b', 'c'],
          'StartIndex': 1,
          'StartPositionTicks': 600000000, // 60 s
        },
      )),
    );
    expect(music.current?.id, 'b');
    expect(audio.calls, contains('seek 60'));
    await t.runAsync(
      () => applyRemote(music, jf, (
        type: 'Playstate',
        data: {'Command': 'Pause'},
      )),
    );
    expect(audio.calls.last, 'pause');
    await t.runAsync(
      () => applyRemote(music, jf, (
        type: 'Playstate',
        data: {'Command': 'Seek', 'SeekPositionTicks': 900000000},
      )),
    );
    expect(audio.calls.last, 'seek 90');
    // Volume, from your other device's Now Playing (passed on to here).
    expect(remoteCommands, contains('GeneralCommand'));
    await t.runAsync(
      () => applyRemote(music, jf, (
        type: 'GeneralCommand',
        data: {
          'Name': 'SetVolume',
          'Arguments': {'Volume': '40'},
        },
      )),
    );
    expect(appVolume.value, 0.4);
    // Not full volume, and nothing thrown.
    for (final odd in [
      {'Volume': 'NaN'},
      {'Volume': null},
      'loud',
    ]) {
      await applyRemote(music, jf, (
        type: 'GeneralCommand',
        data: {'Name': 'SetVolume', 'Arguments': odd},
      ));
    }
    expect(appVolume.value, 0.4);
    // A place past the queue's end: its last song.
    await t.runAsync(
      () => applyRemote(music, jf, (
        type: 'Play',
        data: {
          'PlayCommand': 'PlayNow',
          'ItemIds': ['a', 'b', 'c'],
          'StartIndex': 99,
        },
      )),
    );
    expect(music.current?.id, 'c');
    appVolume.value = 1;
    await t.pump(const Duration(milliseconds: 500)); // its report goes out
    await t.runAsync(
      () => applyRemote(music, jf, (
        type: 'Playstate',
        data: {'Command': 'Stop'},
      )),
    );
    expect(music.active, isFalse);
    jf.close();
    await t.runAsync(() => server.close(force: true));
  });

  testWidgets('Continue here takes over the desktop, which stops', (t) async {
    final audio = _FakeAudio();
    VideoPlayerPlatform.instance = audio;
    final asked = <String>[];
    var onlyAfter = false;
    final server = (await t.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        asked.add('${req.method} ${req.uri.path}');
        if (req.uri.queryParameters['playCommand'] case final c?) {
          asked.add('$c ${req.uri.queryParameters['itemIds']}');
        }
        if (req.uri.path.endsWith('/Command')) {
          asked.add(await utf8.decoder.bind(req).join());
        }
        final ids = req.uri.queryParameters['ids']?.split(',') ?? const [];
        req.response.write(
          jsonEncode(switch (req.uri.path) {
            '/Sessions' => [
              {
                'Id': 'desk',
                'UserId': 'u',
                'DeviceId': 'other',
                'DeviceName': 'Desktop',
                'SupportsRemoteControl': true,
                'NowPlayingItem': {'Id': 'b', 'Type': 'Audio', 'Name': 'B'},
                'PlayState': {
                  'PositionTicks': 300000000,
                  'IsPaused': true,
                  'VolumeLevel': 70,
                },
                // Some apps report only what comes after the song.
                'NowPlayingQueue': [
                  if (!onlyAfter) {'Id': 'a'},
                  if (!onlyAfter) {'Id': 'b'},
                  {'Id': 'c'},
                ],
              },
              // This device, and someone else's: neither is listed.
              {
                'Id': 'me',
                'UserId': 'u',
                'DeviceId': 'd',
                'SupportsRemoteControl': true,
              },
              {
                'Id': 'x',
                'UserId': 'v',
                'DeviceId': 'y',
                'SupportsRemoteControl': true,
              },
            ],
            '/Items' => {
              'Items': [
                for (final id in ids)
                  {'Id': id, 'Type': 'Audio', 'Name': 'Song $id'},
              ],
            },
            _ => {},
          }),
        );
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
    final music = MusicPlayer();
    final found = (await t.runAsync(jf.otherDevices))!;
    expect(found.map((d) => d.name), ['Desktop']);
    final mine = Devices();
    await t.runAsync(() async {
      mine.attach(jf);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    expect(mine.elsewhere?.name, 'Desktop');
    // Now Playing for it, from this device: its song and queue, and the
    // buttons control it.
    await t.runAsync(() async {
      devices.attach(jf);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    final remote = (await t.runAsync(() async {
      final r = RemoteMusic();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      return r;
    }))!;
    expect(remote.current?.id, 'b');
    expect(remote.queue.map((s) => s.id), ['a', 'b', 'c']);
    expect(remote.index, 1);
    expect(remote.playing, isFalse, reason: 'paused there');
    await t.runAsync(() async {
      remote.toggle();
      // Past its follow-up refresh too.
      await Future<void>.delayed(const Duration(milliseconds: 900));
    });
    expect(asked, contains('POST /Sessions/desk/Playing/PlayPause'));
    // Its volume: as it reported it; set here, sent there.
    expect(remote.volume?.value, 0.7);
    await t.runAsync(() async {
      remote.volume!.value = 0.3;
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    expect(
      asked,
      contains(
        jsonEncode({
          'Name': 'SetVolume',
          'Arguments': {'Volume': '30'},
        }),
      ),
    );
    expect(remote.volume?.value, 0.3, reason: 'not reset by an older report');
    remote.dispose();
    // A queue without the playing song: it goes first, marked playing.
    onlyAfter = true;
    final after = (await t.runAsync(() async {
      await Future<void>.delayed(const Duration(seconds: 4)); // next round
      final r = RemoteMusic();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return r;
    }))!;
    expect(after.queue.map((s) => s.id), ['b', 'c']);
    expect(after.index, 0);
    after.dispose();
    onlyAfter = false;
    devices.detach();
    // This device sees the whole queue again before taking it over.
    await t.runAsync(() async {
      mine.lookSoon();
      await Future<void>.delayed(const Duration(milliseconds: 1000));
    });
    // Queued here while the music is on the desktop: it goes there.
    music.elsewhere = mine.sendSongs;
    await t.runAsync(() async {
      music.addToQueue(jf, [
        MediaItem({'Id': 'z', 'Type': 'Audio', 'Name': 'Z'}),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    expect(asked, contains('PlayLast z'));
    expect(music.active, isFalse, reason: 'nothing started here');
    await t.runAsync(() => mine.continueHere(mine.elsewhere!, music));
    expect(asked, contains('POST /Sessions/desk/Playing/Stop'));
    expect(music.current?.id, 'b', reason: 'its song, in its queue');
    expect(music.queue.length, 3);
    expect(audio.calls, contains('seek 30'), reason: 'where it was (paused)');
    mine.detach();
    await t.runAsync(music.stop);
    // Let the last refreshes finish before closing.
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1500)),
    );
    jf.close();
    await t.runAsync(() => server.close(force: true));
  });

  testWidgets("another device's queue: queued here at once, no replays, "
      'no paused flash when the song changes', (t) async {
    VideoPlayerPlatform.instance = _FakeAudio();
    // What the other device reports; changed as the test goes.
    var now = 'b';
    var paused = false;
    var reported = ['b', 'c', 'old'];
    final server = (await t.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final ids = req.uri.queryParameters['ids']?.split(',') ?? const [];
        req.response.write(
          jsonEncode(switch (req.uri.path) {
            '/Sessions' => [
              {
                'Id': 'desk',
                'UserId': 'u',
                'DeviceId': 'other',
                'DeviceName': 'Desktop',
                'SupportsRemoteControl': true,
                'NowPlayingItem': {'Id': now, 'Type': 'Audio', 'Name': now},
                'PlayState': {'PositionTicks': 0, 'IsPaused': paused},
                'NowPlayingQueue': [
                  for (final id in reported) {'Id': id},
                ],
              },
            ],
            '/Items' => {
              'Items': [
                for (final id in ids) {'Id': id, 'Type': 'Audio', 'Name': id},
              ],
            },
            _ => {},
          }),
        );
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
    Future<void> wait(int ms) =>
        t.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
    await t.runAsync(() async => devices.attach(jf));
    await wait(300);
    final remote = (await t.runAsync(() async => RemoteMusic()))!;
    await wait(300);
    List<String> shown() => [for (final s in remote.queue) s.id];
    expect(shown(), ['b', 'c', 'old']);
    // Queued here: shows at once, before the device reports it.
    await t.runAsync(
      () => devices.sendSongs('PlayLast', [
        MediaItem({'Id': 'z', 'Type': 'Audio', 'Name': 'z'}),
      ], 0),
    );
    await wait(300);
    expect(shown(), ['b', 'c', 'old', 'z']);
    // Next song: it reports paused at the start while loading; still
    // playing here. Its stale report still lists the played song after.
    now = 'c';
    paused = true;
    reported = ['c', 'b', 'old'];
    await wait(2500);
    expect(remote.current?.id, 'c');
    expect(remote.playing, isTrue, reason: 'loading, not paused');
    expect(shown(), ['c', 'old', 'z'], reason: 'b was played');
    remote.dispose();
    devices.detach();
    await wait(1200);
    jf.close();
    await t.runAsync(() => server.close(force: true));
  });

  test(
    'a shared queue (Honu Social) wins over the server\'s stale one',
    () async {
      HttpOverrides.global = null;
      final shared = <Map>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final body = await utf8.decoder.bind(req).join();
        if (req.method == 'POST' && req.uri.path == '/HonuSocial/Queue') {
          shared.add(jsonDecode(body) as Map);
        }
        req.response.write(
          jsonEncode(switch (req.uri.path) {
            '/Sessions' => [
              {
                'Id': 'tv',
                'UserId': 'u',
                'DeviceId': 'box',
                'SupportsRemoteControl': true,
                'NowPlayingItem': {'Id': 'b', 'Type': 'Audio', 'Name': 'B'},
                // From its last stopped song: out of date.
                'NowPlayingQueue': [
                  {'Id': 'a'},
                  {'Id': 'b'},
                ],
              },
            ],
            '/HonuSocial/Queues' => [
              {
                'DeviceId': 'box',
                'ItemIds': ['a', 'b', 'x', 'b'],
                'Index': 1,
                'PositionMs': 30000,
                'Playing': true,
                'AgeMs': 2000,
              },
            ],
            _ => {},
          }),
        );
        await req.response.close();
      });
      final jf = Jellyfin(
        'http://127.0.0.1:${server.port}',
        deviceId: 'mac',
        token: 't',
        userId: 'u',
      );
      final d = (await jf.otherDevices()).single;
      expect(d.queue, ['a', 'b', 'x', 'b']);
      expect(d.queueIndex, 1);
      // Where it was when shared, moved on by the time since (playing).
      expect(d.position, const Duration(seconds: 32));
      expect(d.paused, isFalse);
      await jf.shareQueue(
        ['x', 'y'],
        1,
        position: const Duration(seconds: 5),
        playing: true,
      );
      expect(shared.single, {
        'DeviceId': 'mac',
        'ItemIds': ['x', 'y'],
        'Index': 1,
        'PositionMs': 5000,
        'Playing': true,
      });
      jf.close();
      await server.close();
    },
  );

  testWidgets('moving the music away: shown on the other device at once', (
    t,
  ) async {
    VideoPlayerPlatform.instance = _FakeAudio();
    var tvPlays = false; // the TV reports the song only after a moment
    final server = (await t.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final ids = req.uri.queryParameters['ids']?.split(',') ?? const [];
        req.response.write(
          jsonEncode(switch (req.uri.path) {
            '/Sessions' => [
              {
                'Id': 'tv',
                'UserId': 'u',
                'DeviceId': 'box',
                'DeviceName': 'TV',
                'SupportsRemoteControl': true,
                if (tvPlays)
                  'NowPlayingItem': {'Id': 'b', 'Type': 'Audio', 'Name': 'b'},
              },
            ],
            '/Items' => {
              'Items': [
                for (final id in ids) {'Id': id, 'Type': 'Audio', 'Name': id},
              ],
            },
            _ => {},
          }),
        );
        await req.response.close();
      });
      return server;
    }))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'mac',
      token: 't',
      userId: 'u',
    );
    final music = MusicPlayer();
    await t.runAsync(
      () => applyRemote(music, jf, (
        type: 'Play',
        data: {
          'PlayCommand': 'PlayNow',
          'ItemIds': ['a', 'b', 'c'],
          'StartIndex': 1,
        },
      )),
    );
    await t.runAsync(() async {
      devices.attach(jf);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    final tv = devices.all.single;
    expect(devices.elsewhere, isNull);
    await t.runAsync(() => devices.moveTo(tv, music));
    // Before the TV says so: its song, queue and place, playing.
    final shown = devices.elsewhere!;
    expect(shown.playing?.id, 'b');
    expect(shown.queue, ['a', 'b', 'c']);
    expect(shown.queueIndex, 1);
    expect(devices.pausedOf(shown), isFalse);
    expect(music.active, isFalse);
    tvPlays = true;
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2500)),
    );
    expect(devices.elsewhere?.queueIndex, isNull, reason: 'its own report');
    // Between songs (a jump in its queue) it reports nothing for a moment:
    // its music still shows.
    tvPlays = false;
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2500)),
    );
    expect(devices.elsewhere?.playing?.id, 'b');
    devices.detach();
    jf.close();
    await t.runAsync(() => server.close(force: true));
  });

  test('songs sent to play now close a film; to play next wait', () async {
    VideoPlayerPlatform.instance = _FakeAudio();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) {
      r.response
        ..write('{"Items":[{"Id":"a","Type":"Audio","Name":"Song"}]}')
        ..close();
    });
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      userId: 'u',
    );
    final music = MusicPlayer(), film = <Object?>[];
    void open() => filmCommands = (c) {
      film.add(c.data['Command']);
      filmCommands = null; // (it closes)
    };
    addTearDown(() => filmCommands = null);
    open();
    Future<void> send(String how) => applyRemote(music, jf, (
      type: 'Play',
      data: {
        'PlayCommand': how,
        'ItemIds': ['a'],
      },
    ));
    await send('PlayNext');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(film, isEmpty);
    expect(music.current?.name, 'Song');
    expect(music.playing, isFalse, reason: 'not over the film');
    await send('PlayNow');
    expect(film, ['Stop']);
    expect(music.playing, isTrue);
    await music.stop();
  });

  test('a film playing here takes the commands, not the music', () async {
    final jf = Jellyfin('http://127.0.0.1:1', deviceId: 'd', userId: 'u');
    final music = MusicPlayer();
    final got = <String>[];
    filmCommands = (c) =>
        got.add('${c.type} ${c.data['Command'] ?? c.data['Name']}');
    addTearDown(() => filmCommands = null);
    await applyRemote(music, jf, (
      type: 'Playstate',
      data: {'Command': 'Seek'},
    ));
    await applyRemote(music, jf, (
      type: 'GeneralCommand',
      data: {'Name': 'SetSubtitleStreamIndex'},
    ));
    expect(got, ['Playstate Seek', 'GeneralCommand SetSubtitleStreamIndex']);
    expect(music.current, isNull);
  });
}
