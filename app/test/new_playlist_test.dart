// Creating a playlist and setting its cover, against a fake Jellyfin.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/music/new_playlist.dart';
import 'package:honu/features/social/social.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets(
    'desktop: name, chosen friends, create',
    (t) => _sheetFlow(t, phone: false),
  );
  testWidgets(
    'phone: name, chosen friends, create',
    (t) => _sheetFlow(t, phone: true),
  );

  test('creates a playlist with its privacy, then sets its cover', () async {
    final asked = <(String, String, String?, String)>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((req) async {
      asked.add((
        req.method,
        req.uri.path,
        req.headers.contentType?.mimeType,
        await utf8.decodeStream(req),
      ));
      if (req.uri.path == '/Playlists') req.response.write('{"Id":"p1"}');
      await req.response.close();
    });
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'me',
    );

    final id = await jf.createPlaylist(
      'Late night drives',
      public: false,
      shared: {'maya': true, 'jonah': false},
    );
    await jf.setPlaylistCover(id, [1, 2, 3], png: true);

    expect(id, 'p1');
    expect(asked[0].$1, 'POST');
    expect(asked[0].$2, '/Playlists');
    expect(jsonDecode(asked[0].$4), {
      'Name': 'Late night drives',
      'UserId': 'me',
      'MediaType': 'Audio',
      'IsPublic': false,
      'Users': [
        {'UserId': 'maya', 'CanEdit': true},
        {'UserId': 'jonah', 'CanEdit': false},
      ],
    });
    expect(asked[1].$2, '/HonuSocial/Playlist/p1/Image');
    expect(asked[1].$3, 'image/png');
    expect(base64Decode(asked[1].$4), [1, 2, 3]);
  });
}

/// A fake Jellyfin that answers New playlist's create call.
Future<(HttpServer, List<Object?>)> _server() async {
  final bodies = <Object?>[];
  final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  s.listen((req) async {
    final text = await utf8.decodeStream(req);
    if (req.uri.path == '/Playlists') {
      bodies.add(jsonDecode(text));
      req.response.write('{"Id":"p1"}');
    }
    await req.response.close();
  });
  return (s, bodies);
}

Future<void> _sheetFlow(WidgetTester t, {required bool phone}) async {
  if (phone) {
    phoneLayout = true;
    t.view.physicalSize = const Size(390, 844);
  } else {
    desktopLayout = true;
    t.view.physicalSize = const Size(1920, 1080);
  }
  t.view.devicePixelRatio = 1;
  addTearDown(() {
    phoneLayout = desktopLayout = false;
    t.view.reset();
  });
  final (server, bodies) = (await t.runAsync(_server))!;
  final jf = Jellyfin(
    'http://127.0.0.1:${server.port}',
    deviceId: 'd',
    token: 't',
    userId: 'me',
  );
  Social.current = Social(jf)
    ..available = true
    ..friends = [
      Friend({'Id': 'maya', 'Name': 'Maya'}),
      Friend({'Id': 'jonah', 'Name': 'Jonah'}),
    ];
  addTearDown(() => Social.current = null);
  String? made;
  await t.pumpWidget(
    MaterialApp(
      theme: honuTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => made = await showNewPlaylist(context, jf),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  await t.tap(find.text('open'));
  await settle();
  expect(find.text('Cover picture'), findsOneWidget);
  await t.enterText(find.byType(EditableText), 'Late night drives');
  await t.tap(find.text('Chosen friends'));
  await settle();
  await t.tap(find.text('Maya'));
  await t.pump();
  await t.tap(find.text('Maya'));
  await t.pump();
  await t.tap(find.text('Jonah'));
  await t.pump();
  expect(
    find.textContaining(RegExp('can edit', caseSensitive: false)),
    findsOneWidget,
  );
  await t.tap(find.text('Done'));
  await settle();
  expect(
    find.textContaining(RegExp('2 friends', caseSensitive: false)),
    findsOneWidget,
  );
  await t.tap(find.text('Create playlist'));
  await settle();
  expect(bodies.single, containsPair('IsPublic', false));
  expect((bodies.single! as Map)['Users'], [
    {'UserId': 'maya', 'CanEdit': true},
    {'UserId': 'jonah', 'CanEdit': false},
  ]);
  expect(made, 'p1');
  jf.close();
  await t.runAsync(server.close);
}
