// On the phone, away from the server or with it half there.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/downloads.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/playback/music.dart';
import 'package:honu/core/playback/native_song.dart';
import 'package:honu/phone/phone_details.dart';
import 'package:honu/features/downloads/download_parts.dart';
import 'package:honu/phone/phone_menu.dart';
import 'package:honu/phone/phone_search.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

MediaItem _episode(int season, int number) => MediaItem({
  'Id': 's${season}e$number',
  'Type': 'Episode',
  'Name': 'Part $number',
  'SeriesId': 'show',
  'SeriesName': 'Tide',
  'ParentIndexNumber': season,
  'IndexNumber': number,
});

void main() {
  setUpAll(() => HttpOverrides.global = null);
  setUp(() => phoneLayout = true);
  tearDown(() => phoneLayout = false);

  Jellyfin away() =>
      Jellyfin('http://127.0.0.1:1', deviceId: 'd', token: 't', userId: 'u');

  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  test('offline, the next episode is the very next one saved', () async {
    final dir = await Directory.systemTemp.createTemp('honu-next');
    addTearDown(() => dir.delete(recursive: true));
    File('${dir.path}/downloads.json').writeAsStringSync(
      jsonEncode([
        for (final e in [_episode(1, 10), _episode(1, 2), _episode(1, 4)])
          {'item': e.raw, 'bytes': 1, 'done': true},
        {'item': _episode(1, 3).raw, 'bytes': 0, 'done': false},
      ]),
    );
    final saved = Downloads(dir.path);
    expect(
      [for (final e in Downloads.inOrder(saved.all)) e.id],
      ['s1e2', 's1e4', 's1e10'],
    );
    expect(saved.episodeAfter(_episode(1, 1))?.id, 's1e2');
    expect(saved.episodeAfter(_episode(1, 2)), isNull, reason: 'not here yet');
  });

  testWidgets('offline, a saved series lists its episodes', (t) async {
    phone(t);
    final jf = away();
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => openSaved(context, jf, [
              for (final n in [3, 1, 2]) Download(_episode(1, n), done: true),
            ], offline: true),
            child: const Text('Tide'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Tide'));
    await t.pumpAndSettle();
    final tops = [
      for (final n in [1, 2, 3]) t.getTopLeft(find.text('S1 E$n · Part $n')).dy,
    ];
    expect(tops, [...tops]..sort());
  });

  testWidgets("a call pauses the song in Honu too, then it carries on", (
    t,
  ) async {
    const channel = MethodChannel('honu/song');
    final asked = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (c) async {
      asked.add(c.method);
      return c.method == 'open' ? 240000 : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final song = NativeSongController(Uri.parse('http://x/song'));
    await song.initialize();
    await song.play();
    Future<void> ios(String method) => messenger.handlePlatformMessage(
      'honu/song',
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, 0)),
      (_) {},
    );
    await ios('paused');
    expect(song.value.isPlaying, isFalse);
    asked.clear();
    await ios('resume');
    expect(song.value.isPlaying, isTrue);
    expect(asked, ['play']);
    await song.dispose();
  });

  testWidgets('a song cut off and then paused stays paused, and plays on '
      'from there', (t) async {
    nativeMusic = true;
    addTearDown(() => nativeMusic = false);
    const channel = MethodChannel('honu/song');
    final asked = <String>[];
    var online = true;
    final seeks = <Object?>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (c) async {
      asked.add(c.method);
      if (c.method == 'seek') seeks.add(c.arguments);
      if (c.method == 'open' && !online) throw PlatformException(code: 'gone');
      return switch (c.method) {
        'open' => 240000,
        'position' => 90000,
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final jf = away();
    final music = MusicPlayer();
    await music.play(jf, [
      MediaItem({'Id': 't1', 'Type': 'Audio', 'Name': 'Fog'}),
    ], here: true);
    await t.pump(const Duration(seconds: 1));
    expect(music.playing, isTrue);
    online = false;
    // Songs count up from the app's start: every one so far is told.
    for (var id = 0; id < 9; id++) {
      await messenger.handlePlatformMessage(
        'honu/song',
        const StandardMethodCodec().encodeMethodCall(MethodCall('cut', id)),
        (_) {},
      );
    }
    await t.pump(const Duration(seconds: 6));
    expect(asked.where((m) => m == 'open').length, greaterThan(2));
    music.pause();
    online = true;
    asked.clear();
    await t.pump(const Duration(seconds: 20));
    expect(asked, isNot(contains('open')));
    expect(music.playing, isFalse);
    music.resume();
    await t.pump(const Duration(seconds: 1));
    expect(music.playing, isTrue);
    expect('${seeks.last}', contains('90000'));
    await music.stop();
    await t.pump(const Duration(seconds: 1));
    jf.close();
  });

  testWidgets('a held playlist shows its menu before the server answers', (
    t,
  ) async {
    phone(t);
    final jf = away();
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPhoneAlbumMenu(
              context,
              jf,
              MediaItem({'Id': 'p', 'Type': 'Playlist', 'Name': 'Rain'}),
            ),
            child: const Text('hold'),
          ),
        ),
      ),
    );
    await t.tap(find.text('hold'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Add to favourites'), findsOneWidget);
    expect(find.text('Edit playlist'), findsNothing);
    await settle(t);
    jf.close();
  });

  testWidgets('search offline says so, not "check the spelling"', (t) async {
    phone(t);
    final jf = away();
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: PhoneSearch(jellyfin: jf),
      ),
    );
    await t.enterText(find.byType(TextField), 'tide');
    await t.pump(const Duration(milliseconds: 400));
    await settle(t);
    expect(find.text('Couldn’t search'), findsOneWidget);
    expect(find.textContaining('spelling'), findsNothing);
    jf.close();
  });

  testWidgets("a season that doesn't load never shows another's episodes", (
    t,
  ) async {
    phone(t);
    final gate = Completer<void>();
    final server = (await t.runAsync(() async {
      final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      s.listen((r) async {
        final path = r.uri.path;
        Object reply = {'Items': <Object>[]};
        if (path == '/Shows/show/Seasons') {
          reply = {
            'Items': [
              for (final n in [1, 2])
                {
                  'Id': 'sea$n',
                  'Type': 'Season',
                  'Name': 'Season $n',
                  'IndexNumber': n,
                },
            ],
          };
        } else if (path == '/Shows/show/Episodes') {
          if (r.uri.queryParameters['seasonId'] == 'sea2') {
            await gate.future;
            r.response.statusCode = 500;
          }
          reply = {
            'Items': [_episode(1, 1).raw],
          };
        } else if (path.endsWith('/Items/show')) {
          reply = {'Id': 'show', 'Type': 'Series', 'Name': 'Tide'};
        }
        r.response.write(jsonEncode(reply));
        await r.response.close();
      });
      return s;
    }))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: PhoneDetails(
          jellyfin: jf,
          item: MediaItem({'Id': 'show', 'Type': 'Series', 'Name': 'Tide'}),
        ),
      ),
    );
    await settle(t);
    final first = find.textContaining('Part 1', skipOffstage: false);
    expect(first, findsWidgets);
    final second = find.text('Season 2', skipOffstage: false);
    await t.ensureVisible(second);
    await t.pumpAndSettle();
    await t.tap(second);
    await t.pump(const Duration(milliseconds: 400));
    expect(first, findsNothing, reason: 'on its way');
    gate.complete();
    await settle(t);
    expect(first, findsWidgets, reason: 'back to the season that loaded');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16)); // kept connections let go
    jf.close();
    await t.runAsync(() => server.close(force: true));
  });
}
