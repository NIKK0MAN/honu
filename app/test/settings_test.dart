// Settings against a fake Jellyfin server on localhost.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/desktop_bridge.dart';
import 'package:honu/core/downloads.dart';
import 'package:honu/core/updates.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/core/session/settings.dart';
import 'package:honu/features/onboarding/services.dart';
import 'package:honu/features/settings/settings_page.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

class _MemoryVault implements TokenVault {
  final map = <String, String>{};
  @override
  Future<String?> read(String key) async => map[key];
  @override
  Future<void> write(String key, String token) async => map[key] = token;
  @override
  Future<void> delete(String key) async => map.remove(key);
}

final _posts = <String, Object?>{};

Future<HttpServer> _fakeServer() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final body = await utf8.decoder.bind(req).join();
    if (req.method == 'POST') {
      _posts[req.uri.path] = body.isEmpty ? null : jsonDecode(body);
    }
    final reply = switch (req.uri.path) {
      '/Users/u' => {
        'Id': 'u',
        'Configuration': {
          'AudioLanguagePreference': 'eng',
          'HidePlayedInLatest': true,
        },
      },
      '/System/Info/Public' => {
        'ServerName': 'Living Room',
        'Version': '12.4.0',
        'Id': 's',
      },
      _ => <String, Object?>{},
    };
    req.response.write(jsonEncode(reply));
    await req.response.close();
  });
  return server;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 15; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await t.pump();
  }
}

void main() {
  setUpAll(() => HttpOverrides.global = null);

  test("the Mac's Settings menu: signed in, and nothing over it", () {
    final (home, next, film) = (Object(), Object(), Object());
    expect(settingsMenu, isNull);
    setSettingsMenu(home, () {});
    expect(settingsMenu, isNotNull);
    holdSettingsMenu(film, true);
    expect(settingsMenu, isNull);
    holdSettingsMenu(film, false);
    // Another profile's Home arrives before this one goes.
    setSettingsMenu(next, () {});
    setSettingsMenu(home, null);
    expect(settingsMenu, isNotNull);
    setSettingsMenu(next, null);
    expect(settingsMenu, isNull);
  });

  testWidgets('removing a profile asks first, then deletes its downloads', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = ProfileStore(dir, _MemoryVault());
    final server = (await t.runAsync(_fakeServer))!;
    Jellyfin by(String id, String name) => Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: id,
      userId: id,
    )..userName = name;
    final jf = by('u', 'Mika');
    await t.runAsync(() => store.save(jf, serverName: 'Living Room'));
    await t.runAsync(
      () => store.save(by('v', 'Jo'), serverName: 'Living Room'),
    );
    final kept = Directory('${dir.path}/films')..createSync();
    File('${kept.path}/downloads.json').writeAsStringSync(
      jsonEncode([
        for (final (id, user) in [('f1', 'u'), ('f2', 'v')])
          {
            'item': {'Id': id, 'Type': 'Movie', 'Name': id},
            'user': user,
            'done': true,
          },
      ]),
    );
    for (final id in ['f1', 'f2']) {
      File('${kept.path}/$id').writeAsStringSync('film');
    }
    final before = downloads;
    downloads = Downloads(kept.path)..signedIn('u');
    addTearDown(() => downloads = before);
    await t.pumpWidget(
      HonuServices(
        store: store,
        settings: HonuSettings(dir),
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          theme: honuTheme(),
          home: SettingsPage(jellyfin: jf),
        ),
      ),
    );
    await _settle(t);

    await t.tap(find.text('Remove profile from this device'));
    await t.pumpAndSettle();
    await t.tap(find.text('Keep it'));
    await _settle(t);
    expect(store.profiles, hasLength(2));
    expect(File('${kept.path}/f1').existsSync(), isTrue);

    await t.tap(find.text('Remove profile from this device'));
    await t.pumpAndSettle();
    await t.tap(find.text('Remove profile'));
    await _settle(t);
    expect(store.profiles.single.userName, 'Jo');
    expect(File('${kept.path}/f1').existsSync(), isFalse);
    expect(File('${kept.path}/f2').existsSync(), isTrue, reason: 'Jo\'s');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20)); // idle connections close
  });

  testWidgets('audio language and sign out', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = ProfileStore(dir, _MemoryVault());
    final settings = HonuSettings(dir);
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    )..userName = 'Mika';
    await t.runAsync(() => store.save(jf, serverName: 'Living Room'));
    // A second profile, so signing out goes to Who's watching (Welcome would
    // start network discovery).
    await t.runAsync(
      () => store.save(
        Jellyfin(jf.baseUrl, deviceId: 'd', token: 't2', userId: 'v')
          ..userName = 'Jo',
        serverName: 'Living Room',
      ),
    );
    settings.activeUser = 'u';

    await t.pumpWidget(
      HonuServices(
        store: store,
        settings: settings,
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          theme: honuTheme(),
          home: SettingsPage(jellyfin: jf),
        ),
      ),
    );
    await _settle(t);
    setSettingsMenu(jf, () {});
    addTearDown(() => setSettingsMenu(jf, null));
    expect(settingsMenu, isNull, reason: 'Settings is open already');
    Focus.of(t.element(find.text('Playback').first)).requestFocus();
    await t.pumpAndSettle();
    expect(find.text('ENGLISH'), findsOneWidget, reason: 'from the account');

    // Audio language: the whole configuration goes back, with the change.
    await t.tap(find.text('Audio language'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Japanese'));
    await t.pumpAndSettle();
    await t.tap(find.text('Japanese'));
    await _settle(t);
    final saved = _posts['/Users/Configuration'] as Map;
    expect(saved['AudioLanguagePreference'], 'jpn');
    expect(saved['HidePlayedInLatest'], true, reason: 'nothing else lost');
    await t.pumpAndSettle();
    expect(find.text('Japanese'), findsNothing, reason: 'the level closed');
    expect(find.text('Audio language'), findsOneWidget);

    // The quality limit, the same cap the player's Quality sets.
    expect(find.text('ORIGINAL'), findsOneWidget);
    await t.tap(find.text('Quality limit'));
    await t.pumpAndSettle();
    await t.tap(find.text('10 Mbps'));
    await t.pumpAndSettle();
    expect(settings.maxBitrate(jf.baseUrl), 10000000);
    expect(find.text('10 MBPS'), findsOneWidget);
    // About: version, the update ready to apply, and its notes.
    updateReady.value = ReadyUpdate('0.6.0', 'Honu updates itself.', File('x'));
    updateStatus.value = UpdateStatus.ready;
    addTearDown(() {
      updateReady.value = null;
      updateStatus.value = UpdateStatus.checking;
    });
    Focus.of(t.element(find.text('About').first)).requestFocus();
    await t.pumpAndSettle();
    expect(find.text('DEV'), findsOneWidget, reason: 'this build');
    expect(find.text('0.6.0 READY · RESTART'), findsOneWidget);
    // The rows sit level with the sections on the left.
    final privacy = t.getCenter(find.text('Privacy')).dy;
    expect(
      find
          .text('Subtitles')
          .evaluate()
          .map((e) => t.getCenter(find.byWidget(e.widget)).dy),
      contains(moreOrLessEquals(privacy, epsilon: 1)),
    );
    // Only to read: a version takes no focus.
    expect(Focus.of(t.element(find.text('Version'))).canRequestFocus, isFalse);
    await t.tap(find.text('What’s new'));
    await _settle(t);
    expect(find.text('What’s new in 0.6.0'), findsOneWidget);
    expect(find.text('Honu updates itself.'), findsOneWidget);
    expect(find.text('ABOUT'), findsOneWidget, reason: 'still in About');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Honu updates itself.'), findsNothing);

    Focus.of(t.element(find.text('Profile').first)).requestFocus();
    await t.pumpAndSettle();

    // Sign out: session ended on the server; the profile stays on Who's
    // watching (picking it asks for the password), its token is gone.
    await t.tap(find.text('Sign out'));
    await _settle(t);
    expect(_posts.containsKey('/Sessions/Logout'), isTrue);
    expect(store.profiles.map((p) => p.userName), ['Mika', 'Jo']);
    final mika = store.profiles.first;
    expect(await t.runAsync(() => store.open(mika)), isNull);
    expect(find.text('Jo'), findsOneWidget, reason: "Who's watching");
    expect(find.text('Mika'), findsOneWidget);
    // Removed profiles' servers are still remembered (the server page).
    await t.runAsync(() => store.remove(mika));
    expect(store.servers.map((s) => s.name), contains('Living Room'));
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    // Who's watching loads profile pictures: their kept-alive connection's
    // idle timer runs in the test clock.
    await t.pump(const Duration(seconds: 16));
  });

  test('the licence texts of what the player brings along ship', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final (file, says) in [
      ('LGPL-2.1', 'LESSER GENERAL PUBLIC LICENSE'),
      ('libass', 'libass contributors'),
      ('dav1d', 'VideoLAN'),
      ('PDFium', 'The PDFium Authors'),
    ]) {
      final text = await rootBundle.loadString('assets/licences/$file.txt');
      expect(text, contains(says));
    }
  });
}
