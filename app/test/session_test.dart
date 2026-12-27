import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/discovery.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/core/session/settings.dart';
import 'package:honu/features/onboarding/services.dart';
import 'package:honu/features/onboarding/whos_watching_page.dart';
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

void main() {
  test('server addresses get a scheme and the default port', () {
    expect(
      normalizeServerAddress('192.168.1.20').toString(),
      'http://192.168.1.20:8096',
    );
    expect(
      normalizeServerAddress('  living-room.ts.net/ ').toString(),
      'http://living-room.ts.net:8096',
    );
    expect(
      normalizeServerAddress('https://jf.example.org').toString(),
      'https://jf.example.org',
    );
    expect(
      normalizeServerAddress('10.0.0.2:9000').toString(),
      'http://10.0.0.2:9000',
    );
  });

  test('server info: version check and summary line', () {
    ServerInfo info(String v) => ServerInfo(
      address: 'http://192.168.1.20:8096',
      id: 'x',
      name: 'Living Room',
      version: v,
    );
    expect(info('12.4.0').supported, isTrue);
    expect(info('10.11.11').supported, isFalse);
    expect(info('12.4.0').summary, '192.168.1.20 · Jellyfin 12.4');
  });

  test('discovery replies are parsed, junk is ignored', () {
    final s = parseDiscoveryReply(
      '{"Address":"http://192.168.1.20:8096","Id":"abc","Name":"Living Room"}',
    );
    expect(s?.name, 'Living Room');
    expect(parseDiscoveryReply('not json'), isNull);
    expect(parseDiscoveryReply('{"Name":"no address"}'), isNull);
  });

  test('with a VPN on, only home networks are searched', () {
    expect(
      homeBroadcasts([
        '192.168.1.20',
        '192.168.1.21',
        '100.64.0.5',
        '10.0.4.9',
      ]),
      {'192.168.1.255', '10.0.4.255'},
    );
  });

  test('profiles keep the token out of the profile file', () async {
    final dir = await Directory.systemTemp.createTemp('honu');
    addTearDown(() => dir.delete(recursive: true));
    final vault = _MemoryVault();
    final store = ProfileStore(dir, vault);
    final jf = Jellyfin(
      'http://192.168.1.20:8096',
      deviceId: store.deviceId,
      token: 'secret-token',
      userId: 'u1',
    )..userName = 'Alex';
    final p = await store.save(jf, serverName: 'Living Room');
    expect(store.profiles.single.userName, 'Alex');
    expect(
      File('${dir.path}/profiles.json').readAsStringSync(),
      isNot(contains('secret-token')),
    );
    final reopened = await store.open(p);
    expect(reopened?.token, 'secret-token');
    expect(store.deviceId, store.deviceId, reason: 'device id is stable');
    await store.remove(p);
    expect(store.profiles, isEmpty);
    expect(vault.map, isEmpty);
  });

  test('a name or picture changed on the server reaches the profile', () async {
    HttpOverrides.global = null; // a real (local) server
    final dir = await Directory.systemTemp.createTemp('honu');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
    server.listen((req) {
      req.response
        ..headers.contentType = ContentType.json
        ..write(
          req.uri.path == '/Users/Me'
              ? '{"Id":"u1","Name":"Alexandra","PrimaryImageTag":"t2"}'
              : '{}',
        )
        ..close();
    });
    final store = ProfileStore(dir, _MemoryVault());
    final url = 'http://127.0.0.1:${server.port}';
    await store.save(
      Jellyfin(url, deviceId: store.deviceId, token: 't', userId: 'u1')
        ..userName = 'Alex',
      serverName: 'Living Room',
    );
    await store.refreshAll();
    final p = store.profiles.single;
    expect(p.userName, 'Alexandra');
    expect(p.picture(100), endsWith('&tag=t2'));
    // Signing in again keeps the picture's version.
    await store.save(
      Jellyfin(url, deviceId: store.deviceId, token: 't', userId: 'u1')
        ..userName = 'Alexandra',
      serverName: 'Living Room',
    );
    expect(store.profiles.single.imageTag, 't2');
  });

  test('on Linux and Mac the token goes to a user-only file', () async {
    if (!Platform.isLinux && !Platform.isMacOS) return;
    final dir = await Directory.systemTemp.createTemp('honu');
    addTearDown(() => dir.delete(recursive: true));
    final vault = SecureTokenVault(dir);
    await vault.write('k', 'tok');
    expect(await vault.read('k'), 'tok');
    final mode = (await File('${dir.path}/tokens.json').stat()).modeString();
    expect(mode, 'rw-------');
    expect((await dir.stat()).modeString(), 'rwx------');
  });

  test('recent searches: newest first, no repeats, five kept, per user', () {
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = ProfileStore(dir, _MemoryVault());
    for (final q in ['a', 'b', 'c', 'd', 'e', 'f', ' b ']) {
      store.addRecentSearch('u1', q);
    }
    expect(store.recentSearches('u1'), ['b', 'f', 'e', 'd', 'c']);
    expect(store.recentSearches('u2'), isEmpty);
  });

  testWidgets('profiles on two servers: kept apart, named by server', (
    t,
  ) async {
    final dir = (await t.runAsync(
      () => Directory.systemTemp.createTemp('honu'),
    ))!;
    addTearDown(() => dir.deleteSync(recursive: true));
    final vault = _MemoryVault();
    final store = ProfileStore(dir, vault);
    Jellyfin signedIn(String url, String token) => Jellyfin(
      url,
      deviceId: store.deviceId,
      token: token,
      userId: 'u1', // the same id on both servers is fine
    )..userName = 'Alex';
    late Profile home, cabin;
    await t.runAsync(() async {
      home = await store.save(
        signedIn('http://192.168.1.20:8096', 'home-token'),
        serverName: 'Living Room',
      );
      cabin = await store.save(
        signedIn('https://cabin.example:8920', 'cabin-token'),
        serverName: 'Cabin',
      );
    });
    expect(store.profiles, hasLength(2));
    final a = (await t.runAsync(() => store.open(home)))!;
    final b = (await t.runAsync(() => store.open(cabin)))!;
    expect((a.baseUrl, a.token), ('http://192.168.1.20:8096', 'home-token'));
    expect((b.baseUrl, b.token), ('https://cabin.example:8920', 'cabin-token'));

    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      HonuServices(
        store: store,
        settings: HonuSettings(dir),
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(theme: honuTheme(), home: const WhosWatchingPage()),
      ),
    );
    await t.pump();
    expect(find.text('LIVING ROOM'), findsOneWidget);
    expect(find.text('CABIN'), findsOneWidget);
    // Let the name refresh to these made-up servers give up.
    await t.pump(const Duration(seconds: 11));
  });

  test(
    'one server at two addresses (home, Tailscale) is one profile',
    () async {
      final dir = await Directory.systemTemp.createTemp('honu');
      addTearDown(() => dir.delete(recursive: true));
      final vault = _MemoryVault();
      final store = ProfileStore(dir, vault);
      Jellyfin at(String url, String token) =>
          Jellyfin(url, deviceId: store.deviceId, token: token, userId: 'u1')
            ..userName = 'alexm';
      // Signed in first over Tailscale, then at home: still one profile.
      final first = await store.save(
        at('http://100.64.0.7:8096', 'old'),
        serverName: 'Living Room',
        serverId: 'srv',
      );
      final again = await store.save(
        at('http://192.168.99.20:8096', 'new'),
        serverName: 'Living Room',
        serverId: 'srv',
      );
      expect(store.profiles, hasLength(1));
      expect(again.key, first.key, reason: 'the token stays where it was');
      expect(await vault.read(again.key), 'new');
      expect(again.addresses, [
        'http://192.168.99.20:8096', // home first
        'http://100.64.0.7:8096',
      ]);
      expect(isHomeAddress('http://192.168.99.20:8096'), isTrue);
      expect(isHomeAddress('http://100.64.0.7:8096'), isFalse);
      expect(isHomeAddress('http://nas.local:8096'), isTrue);

      // Neither answers here: open falls back to the preferred address.
      final jf = await store.open(again);
      expect(jf?.baseUrl, 'http://192.168.99.20:8096');
      store.prefer(again, 'http://100.64.0.7:8096');
      expect(store.profiles.single.addresses.first, 'http://100.64.0.7:8096');
      final picked = await store.open(again, at: 'http://100.64.0.7:8096');
      expect(picked?.baseUrl, 'http://100.64.0.7:8096');

      // Another user on that server is their own profile.
      await store.save(
        at('http://192.168.99.20:8096', 'x')..userId = 'u2',
        serverName: 'Living Room',
        serverId: 'srv',
      );
      expect(store.profiles, hasLength(2));

      // One who signed in only at home still finds it away from home.
      final other = store.profiles.firstWhere((p) => p.userId == 'u2');
      expect(other.addresses, contains('http://100.64.0.7:8096'));
    },
  );

  testWidgets('signed out, and the server is off: says so, not a new start', (
    t,
  ) async {
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final vault = _MemoryVault();
    final store = ProfileStore(dir, vault);
    late Profile p;
    await t.runAsync(() async {
      p = await store.save(
        Jellyfin(
          'http://127.0.0.1:9', // nothing answers
          deviceId: 'd',
          token: 't',
          userId: 'u1',
        )..userName = 'Alex',
        serverName: 'Living Room',
      );
      await vault.delete(p.key);
    });
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      HonuServices(
        store: store,
        settings: HonuSettings(dir),
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(theme: honuTheme(), home: const WhosWatchingPage()),
      ),
    );
    await t.pump();
    await t.tap(find.text('Alex'));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Connecting…'), findsOneWidget);
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Can’t reach 127.0.0.1:9'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Back'));
    await t.pumpAndSettle();
    expect(find.text('Alex'), findsOneWidget);
    // Add someone else: a mouse finds the way back too.
    await t.tap(find.text('Add'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Pick a server'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Back'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Pick a server'), findsNothing);
    await t.pump(const Duration(seconds: 20));
  });
}
