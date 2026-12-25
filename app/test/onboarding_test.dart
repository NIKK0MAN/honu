// Onboarding flow against a tiny fake Jellyfin server on localhost.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/core/session/settings.dart';
import 'package:honu/features/onboarding/services.dart';
import 'package:honu/features/onboarding/sign_in_page.dart';
import 'package:honu/features/onboarding/welcome_page.dart';
import 'package:honu/phone/phone_ui.dart';
import 'package:honu/phone/phone_sign_in.dart';
import 'package:honu/ui/field.dart';
import 'package:honu/ui/theme.dart';
import 'package:honu/ui/tv_canvas.dart';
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

/// Fake server: takes alex's password "hi" only. Quick Connect is switched
/// off, unless [quick]: then it's approved as soon as it's asked.
Future<HttpServer> _fakeServer({bool quick = false}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final path = req.uri.path;
    if (path == '/System/Info/Public') {
      req.response.write(
        jsonEncode({
          'Id': 'srv',
          'ServerName': 'Living Room',
          'Version': '12.4.0',
        }),
      );
    } else if (path == '/Users/AuthenticateByName' &&
            await _said(req, {'Username': 'alex', 'Pw': 'hi'}) ||
        quick &&
            path == '/Users/AuthenticateWithQuickConnect' &&
            await _said(req, {'Secret': 'shh'})) {
      req.response.write(
        jsonEncode({
          'AccessToken': 'key',
          'User': {'Id': 'u1', 'Name': 'alex'},
        }),
      );
    } else if (quick && path == '/QuickConnect/Initiate') {
      req.response.write(jsonEncode({'Secret': 'shh', 'Code': '123456'}));
    } else if (quick &&
        path == '/QuickConnect/Connect' &&
        req.uri.queryParameters['secret'] == 'shh') {
      req.response.write(jsonEncode({'Authenticated': true}));
    } else {
      req.response.statusCode = 401;
    }
    await req.response.close();
  });
  return server;
}

Future<bool> _said(HttpRequest req, Map<String, String> body) async =>
    mapEquals(jsonDecode(await utf8.decodeStream(req)) as Map, body);

/// Signed in: on Home, with the profile and its key kept.
void _expectSignedIn(ProfileStore store) {
  expect(find.text('HOME'), findsOneWidget);
  expect(store.profiles.single.userName, 'alex');
  expect((store.vault as _MemoryVault).map.values, ['key']);
}

/// Lets real network I/O (the fake server) and the widget tree take turns
/// until the screen has caught up.
Future<void> _settleIo(WidgetTester t) async {
  for (var i = 0; i < 20; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await t.pump();
  }
}

/// Honu's TV layout is designed at 1920×1080.
void _tvScreen(WidgetTester t) {
  t.view.physicalSize = const Size(1920, 1080);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Widget _wrap(ProfileStore store, Widget home) => HonuServices(
  store: store,
  settings: HonuSettings(store.dir),
  homeBuilder: (_) => const Text('HOME'),
  child: MaterialApp(
    theme: honuTheme(),
    builder: (context, child) => TvCanvas(child: child!),
    home: home,
  ),
);

void main() {
  testWidgets('welcome with no servers found offers to enter an address', (
    t,
  ) async {
    _tvScreen(t);
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    await t.pumpWidget(
      _wrap(
        ProfileStore(dir, _MemoryVault()),
        WelcomePage(discover: () => const Stream.empty()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Pick a server'), findsOneWidget);
    expect(find.text('Add address'), findsOneWidget);
    expect(find.text('NO SERVER FOUND'), findsOneWidget);
  });

  testWidgets('a server used before is listed without discovery', (t) async {
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    _tvScreen(t);
    HttpOverrides.global = null;
    final server = await t.runAsync(_fakeServer);
    addTearDown(() => server!.close(force: true));
    final store = ProfileStore(dir, _MemoryVault());
    final url = 'http://127.0.0.1:${server!.port}';
    // Signed in once, then the profile removed: the server is remembered.
    final saved = await t.runAsync(
      () => store.save(
        Jellyfin(url, deviceId: store.deviceId, token: 't', userId: 'u1')
          ..userName = 'alex',
        serverName: 'Living Room',
        serverId: 'srv',
      ),
    );
    await t.runAsync(() => store.remove(saved!));
    await t.pumpWidget(
      _wrap(store, WelcomePage(discover: () => const Stream.empty())),
    );
    await _settleIo(t);
    expect(find.text('Living Room'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16)); // past any connection timers
  });

  testWidgets('a wrong password outlines the field and explains', (t) async {
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    _tvScreen(t);
    // flutter_test blocks real HTTP by default; this test talks to a real
    // (fake) server on localhost.
    HttpOverrides.global = null;
    final server = await t.runAsync(_fakeServer);
    addTearDown(() => server!.close(force: true));
    final store = ProfileStore(dir, _MemoryVault());
    final jf = Jellyfin(
      'http://127.0.0.1:${server!.port}',
      deviceId: store.deviceId,
    );
    final info = (await t.runAsync(jf.publicInfo))!;
    await t.pumpWidget(
      _wrap(store, SignInPage(jellyfin: jf, server: info, username: 'alex')),
    );
    await _settleIo(t);
    await t.tap(find.text('SIGN IN')); // the keyboard's action key
    await _settleIo(t);
    expect(find.text('Wrong password.'), findsOneWidget);
    expect(t.widget<HonuField>(find.byType(HonuField).last).error, isTrue);
    expect(store.profiles, isEmpty, reason: 'nothing saved on failure');
    // Unmount so no timers outlive the test.
    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.pump(const Duration(seconds: 16)); // past any connection timers
  });

  for (final quick in [false, true]) {
    final how = quick ? 'Quick Connect' : 'the right password';
    testWidgets('TV: $how signs in and is remembered', (t) async {
      final dir = Directory.systemTemp.createTempSync('honu');
      addTearDown(() => dir.deleteSync(recursive: true));
      _tvScreen(t);
      HttpOverrides.global = null;
      final server = await t.runAsync(() => _fakeServer(quick: quick));
      addTearDown(() => server!.close(force: true));
      final store = ProfileStore(dir, _MemoryVault());
      final jf = Jellyfin(
        'http://127.0.0.1:${server!.port}',
        deviceId: store.deviceId,
      );
      final info = (await t.runAsync(jf.publicInfo))!;
      await t.pumpWidget(
        _wrap(store, SignInPage(jellyfin: jf, server: info, username: 'alex')),
      );
      await _settleIo(t);
      if (quick) {
        await t.pump(const Duration(seconds: 2)); // asks if it's approved
      } else {
        await t.tap(find.text('h'));
        await t.tap(find.text('i'));
        await t.tap(find.text('SIGN IN'));
      }
      await _settleIo(t);
      await t.pump(const Duration(seconds: 1)); // the page change
      _expectSignedIn(store);
      await t.pumpWidget(const SizedBox());
      jf.close();
      await t.pump(const Duration(seconds: 16));
    });

    testWidgets('phone: $how signs in and is remembered', (t) async {
      final dir = Directory.systemTemp.createTempSync('honu');
      addTearDown(() => dir.deleteSync(recursive: true));
      t.view.physicalSize = const Size(402, 874);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      HttpOverrides.global = null;
      final server = await t.runAsync(() => _fakeServer(quick: quick));
      addTearDown(() => server!.close(force: true));
      final store = ProfileStore(dir, _MemoryVault());
      final url = 'http://127.0.0.1:${server!.port}';
      await t.pumpWidget(
        HonuServices(
          store: store,
          settings: HonuSettings(store.dir),
          homeBuilder: (_) => const Text('HOME'),
          child: MaterialApp(
            theme: honuTheme(),
            home: PhoneSignInPage(address: url, username: 'alex'),
          ),
        ),
      );
      if (quick) {
        await t.tap(find.text('Use Quick Connect instead'));
        await _settleIo(t);
        expect(find.text('123 456'), findsOneWidget);
        await t.pump(const Duration(seconds: 2));
      } else {
        await t.enterText(find.byType(PhoneField).last, 'hi');
        await t.tap(find.widgetWithText(PhoneButton, 'Sign in'));
      }
      await _settleIo(t);
      await t.pump(const Duration(seconds: 1));
      _expectSignedIn(store);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 16));
    });
  }

  testWidgets('TV canvas lays out 1920 wide whatever the window', (t) async {
    t.view.physicalSize = const Size(1280, 800); // Gaming Mode default
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late Size seen;
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => TvCanvas(child: child!),
        home: Builder(
          builder: (context) {
            seen = MediaQuery.sizeOf(context);
            return const SizedBox.expand();
          },
        ),
      ),
    );
    expect(seen, const Size(1920, 1200));
  });

  testWidgets('sign in fits at 1280×800 without overlapping', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    HttpOverrides.global = null;
    final server = await t.runAsync(_fakeServer);
    addTearDown(() => server!.close(force: true));
    final store = ProfileStore(dir, _MemoryVault());
    final jf = Jellyfin(
      'http://127.0.0.1:${server!.port}',
      deviceId: store.deviceId,
    );
    final info = (await t.runAsync(jf.publicInfo))!;
    await t.pumpWidget(_wrap(store, SignInPage(jellyfin: jf, server: info)));
    await _settleIo(t);
    // Title sits above the username field (no overlap).
    final title = t.getRect(find.text('Sign in').first);
    final field = t.getRect(find.byType(HonuField).first);
    expect(title.bottom, lessThan(field.top));
    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.pump(const Duration(seconds: 16));
  });

  testWidgets('typing fills the username, Next moves to the password', (
    t,
  ) async {
    _tvScreen(t);
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    HttpOverrides.global = null;
    final server = await t.runAsync(_fakeServer);
    addTearDown(() => server!.close(force: true));
    final store = ProfileStore(dir, _MemoryVault());
    final jf = Jellyfin(
      'http://127.0.0.1:${server!.port}',
      deviceId: store.deviceId,
    );
    final info = (await t.runAsync(jf.publicInfo))!;
    await t.pumpWidget(_wrap(store, SignInPage(jellyfin: jf, server: info)));
    await _settleIo(t);
    await t.tap(find.text('h'));
    await t.tap(find.text('i'));
    await t.tap(find.text('NEXT'));
    await t.pump();
    await t.tap(find.text('x'));
    await t.pump();
    final fields = t.widgetList<HonuField>(find.byType(HonuField)).toList();
    expect(fields.first.value, 'hi');
    expect(fields.first.active, isFalse);
    expect(fields.last.value, 'x');
    expect(fields.last.active, isTrue);
    expect(find.text('SIGN IN'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.pump(const Duration(seconds: 16));
  });
}
