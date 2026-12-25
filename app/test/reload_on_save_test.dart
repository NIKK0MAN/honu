import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/playback/music.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/core/session/settings.dart';
import 'package:honu/features/library/edit_item.dart';
import 'package:honu/features/onboarding/services.dart';
import 'package:honu/phone/phone_artist.dart';
import 'package:honu/ui/controls.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

class _NoVault implements TokenVault {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String token) async {}
  @override
  Future<void> delete(String key) async {}
}

/// An artist with one song; a save renames the song for every later ask.
Future<HttpServer> _fakeServer() async {
  var name = 'Low Tide';
  Map<String, Object?> song() => {
    'Id': 's1',
    'Type': 'Audio',
    'Name': name,
    'Album': 'Shore',
    'RunTimeTicks': 1800000000,
  };
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final types = req.uri.queryParameters['includeItemTypes'];
    Object? reply = <String, Object?>{};
    if (req.method == 'POST' && req.uri.path == '/Items/s1') {
      final body = jsonDecode(await utf8.decodeStream(req)) as Map;
      name = body['Name'] as String;
    } else if (req.uri.path == '/Items/s1') {
      reply = song();
    } else if (req.uri.path == '/Items/ar1') {
      reply = {'Id': 'ar1', 'Type': 'MusicArtist', 'Name': 'Harbour'};
    } else if (req.uri.path == '/Items') {
      reply = {
        'Items': [if (types == 'Audio') song()],
      };
    }
    req.response.write(jsonEncode(reply));
    await req.response.close();
  });
  return server;
}

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('a song edited from the artist page reads right going back', (
    t,
  ) async {
    phoneLayout = desktopLayout = true;
    addTearDown(() => phoneLayout = desktopLayout = false);
    t.view.physicalSize = const Size(402, 874);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = (await t.runAsync(_fakeServer))!;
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
          home: PhoneArtist(
            jellyfin: jf,
            artist: MediaItem({
              'Id': 'ar1',
              'Type': 'MusicArtist',
              'Name': 'Harbour',
            }),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await settle();
    expect(find.text('Low Tide'), findsOneWidget, reason: 'its top song');

    // Edit the song over the artist page (as its menu does), and save.
    final page = t.element(find.byType(PhoneArtist));
    bool? saved;
    showEditSong(
      page,
      jf,
      MediaItem({'Id': 's1', 'Type': 'Audio', 'Name': 'Low Tide'}),
    ).then((v) => saved = v);
    await settle();
    await t.enterText(
      find.byWidgetPredicate(
        (w) => w is EditableText && w.controller.text == 'Low Tide',
      ),
      'High Tide',
    );
    // (Pressed as a remote's OK would: the phone's keyboard bar is over it.)
    t.widget<HonuButton>(find.widgetWithText(HonuButton, 'Save')).onPressed!();
    await settle();
    expect(saved, isTrue, reason: 'the sheet closed, saved');

    // Back on the artist page: the new title, without leaving and coming
    // back.
    expect(find.text('High Tide'), findsOneWidget);
    expect(find.text('Low Tide'), findsNothing);

    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.runAsync(server.close);
  });
}
