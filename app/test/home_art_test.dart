// Settings › Appearance › Home artwork switches the phone's Home at once.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/core/session/settings.dart';
import 'package:honu/features/onboarding/services.dart';
import 'package:honu/features/settings/settings_page.dart';
import 'package:honu/features/social/presence.dart';
import 'package:honu/features/social/social.dart';
import 'package:honu/phone/phone_home.dart';
import 'package:honu/phone/phone_ui.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/blurhash.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _NoVault implements TokenVault {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String token) async {}
  @override
  Future<void> delete(String key) async {}
}

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('home artwork: backdrop first, poster when picked', (t) async {
    t.view.physicalSize = t.view.display.size = const Size(390, 844);
    t.view.devicePixelRatio = t.view.display.devicePixelRatio = 1;
    phoneLayout = true;
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() {
      t.view.reset();
      t.view.display.reset();
      phoneLayout = false;
      dir.deleteSync(recursive: true);
    });
    final server = (await t.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    server.listen((req) {
      if (req.uri.path.contains('/Images/')) {
        req.response.add(_pixel);
        req.response.close();
        return;
      }
      if (req.uri.path.endsWith('/Recent')) {
        req.response.write('[]');
        req.response.close();
        return;
      }
      final film = req.uri.queryParameters['imageTypes'] == 'Backdrop';
      req.response.write(
        jsonEncode({
          'Items': [
            for (final id in [if (film) ...'ab'.split('')])
              {
                'Id': id,
                'Type': 'Movie',
                'Name': 'Ran',
                'ImageTags': {'Primary': 'p'},
                'BackdropImageTags': ['b'],
              },
          ],
        }),
      );
      req.response.close();
    });
    final settings = HonuSettings(dir)..activeUser = 'u';
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      HonuServices(
        store: ProfileStore(dir, _NoVault()),
        settings: settings,
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          navigatorKey: nav,
          theme: honuTheme(),
          home: Scaffold(body: PhoneHome(jellyfin: jf)),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 15; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    Iterable<String> art() =>
        t.widgetList<HonuImage>(find.byType(HonuImage)).map((i) => i.url);

    await settle();
    expect(art(), isNotEmpty);
    expect(art(), everyElement(contains('/Images/Backdrop')));

    nav.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => SettingsPage(jellyfin: jf)),
    );
    await settle();
    await t.tap(find.text('Home artwork'));
    await settle();
    await t.tap(find.text('Poster'));
    await settle();
    expect(settings.homeArt, HomeArt.poster);
    nav.currentState!.pop();
    await settle();
    expect(art(), isNotEmpty);
    expect(art(), everyElement(contains('/Images/Primary')));

    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => server.close(force: true));
    jf.close();
    await t.pump(const Duration(seconds: 16));
  });

  testWidgets('Home comes back after the server was gone, whatever was open', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    phoneLayout = true;
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() {
      t.view.reset();
      phoneLayout = false;
      dir.deleteSync(recursive: true);
    });
    final server = (await t.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    server.listen((req) {
      if (req.uri.path.contains('/Images/')) {
        req.response.add(_pixel);
        req.response.close();
        return;
      }
      if (req.uri.path.endsWith('/Recent')) {
        req.response.write('[]');
        req.response.close();
        return;
      }
      final film = req.uri.queryParameters['imageTypes'] == 'Backdrop';
      req.response.write(
        jsonEncode({
          'Items': [
            for (final id in [if (film) ...'ab'.split('')])
              {
                'Id': id,
                'Type': 'Movie',
                'Name': 'Ran',
                'ImageTags': {'Primary': 'p'},
                'BackdropImageTags': ['b'],
              },
          ],
        }),
      );
      req.response.close();
    });
    final settings = HonuSettings(dir)..activeUser = 'u';
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    Social.current = Social(jf)..available = true;
    addTearDown(() => Social.current = null);
    await t.pumpWidget(
      HonuServices(
        store: ProfileStore(dir, _NoVault()),
        settings: settings,
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          theme: honuTheme(),
          home: Scaffold(body: PhoneHome(jellyfin: jf)),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 15; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await settle();
    expect(find.byType(PhoneRefresh), findsOneWidget);

    Future<void> goneAndBack() async {
      jf.reachable.value = false;
      await t.pump();
      expect(find.byType(PhoneRefresh), findsNothing);
      jf.reachable.value = true;
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.byType(PhoneRefresh), findsOneWidget);
    }

    await goneAndBack();
    // The app was left with the status pod open.
    t.widget<Presence>(find.byType(Presence)).onPodChanged!(true);
    await t.pump();
    await goneAndBack();
    // Closed since: the page scrolls again.
    expect(t.widget<ListView>(find.byType(ListView).first).physics, isNull);

    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => server.close(force: true));
    jf.close();
    await t.pump(const Duration(seconds: 16));
  });
}
