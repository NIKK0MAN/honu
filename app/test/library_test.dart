// Library tools (Figma D12–D15): admins only, desktop only; Edit details
// sends the whole record back with your changes.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/library/edit_item.dart';
import 'package:honu/ui/controls.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/pod_menu.dart';
import 'package:honu/ui/sheet.dart';
import 'package:honu/ui/sheet_input.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

Future<(HttpServer, List<Map>)> _server({required bool admin}) async {
  final saved = <Map>[];
  final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  s.listen((req) async {
    final body = await utf8.decoder.bind(req).join();
    if (req.method == 'POST' && req.uri.path == '/Items/m1') {
      saved.add(jsonDecode(body) as Map);
    }
    if (req.uri.path.endsWith('/Refresh')) {
      saved.add({'replace': req.uri.queryParameters['replaceAllMetadata']});
    }
    if (req.method == 'DELETE') saved.add({'deleted': req.uri.path});
    if (req.uri.path == '/Items/m1/Images') {
      req.response.write(
        jsonEncode([
          {
            'ImageType': 'Primary',
            'ImageIndex': 0,
            'ImageTag': 'p',
            'Width': 1000,
            'Height': 1500,
          },
          {
            'ImageType': 'Backdrop',
            'ImageIndex': 0,
            'ImageTag': 'b0',
            'Width': 3840,
            'Height': 2160,
          },
          {
            'ImageType': 'Backdrop',
            'ImageIndex': 1,
            'ImageTag': 'b1',
            'Width': 1920,
            'Height': 1080,
          },
        ]),
      );
      await req.response.close();
      return;
    }
    if (req.method == 'POST' && req.uri.path == '/Items/s1') {
      saved.add(jsonDecode(body) as Map);
    }
    if (req.method == 'POST' && req.uri.path == '/Items/a1') {
      saved.add(jsonDecode(body) as Map);
    }
    if (req.method == 'POST' && req.uri.path == '/Items/a1/Images/Primary') {
      saved.add({
        'type': '${req.headers.contentType}',
        'bytes': base64Decode(body),
      });
    }
    req.response.write(
      jsonEncode(switch (req.uri.path) {
        '/Users/Me' => {
          'Policy': {'IsAdministrator': admin},
        },
        '/Items/m1' => {
          'Id': 'm1',
          'Type': 'Movie',
          'Name': 'Red Horizn',
          'ProductionYear': 1977,
          'OfficialRating': 'PG',
          'Genres': ['Sci-fi'],
          'Overview': 'A surveyor.',
          // Fields the sheet doesn't show must come back as they were.
          'Path': '/films/red-horizon.mkv',
          'ProviderIds': {'Tmdb': '42'},
        },
        '/Items/s1' => {
          'Id': 's1',
          'Type': 'Audio',
          'Name': 'Morning Fg',
          'IndexNumber': 1,
          'ParentIndexNumber': 1,
          'Album': 'Still Water',
          'ArtistItems': [
            {'Name': 'Lowland Choir', 'Id': 'ar1'},
          ],
          'AlbumArtists': [
            {'Name': 'Lowland Choir', 'Id': 'ar1'},
          ],
          'Genres': ['Folk'],
        },
        '/Items/a1' => {
          'Id': 'a1',
          'Type': 'MusicAlbum',
          'Name': 'Endless',
          'Overview': 'Kept as it was.',
          'CommunityRating': 7.5,
        },
        '/Items/m1/MetadataEditor' => {
          'ParentalRatingOptions': [
            {'Name': 'PG'},
            {'Name': 'R'},
          ],
        },
        _ => {},
      }),
    );
    await req.response.close();
  });
  return (s, saved);
}

Jellyfin _jf(HttpServer s) => Jellyfin(
  'http://127.0.0.1:${s.port}',
  deviceId: 'd',
  token: 't',
  userId: 'u',
);

void main() {
  setUpAll(() => HttpOverrides.global = null);
  tearDown(() => desktopLayout = false);

  test(
    'a new cover replaces the one in the album folder, so a scan keeps it',
    () async {
      Future<(HttpServer, List<String>)> server(
        String imagePath,
        int save,
      ) async {
        final calls = <String>[];
        final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        s.listen((req) async {
          await req.drain<void>();
          final call = '${req.method} ${req.uri.path}';
          calls.add(call);
          if (call == 'POST /Items/a2/RemoteImages/Download') {
            req.response.statusCode = save;
          }
          if (call == 'GET /Items/a2/Images/Primary/0') {
            req.response.add([9, 9]);
          } else {
            req.response.write(
              jsonEncode(switch (call) {
                'GET /Items/a2' => {'Path': '/music/Endless'},
                'GET /Items/a2/Images' => [
                  {'ImageType': 'Primary', 'ImageIndex': 0, 'Path': imagePath},
                ],
                _ => {},
              }),
            );
          }
          await req.response.close();
        });
        return (s, calls);
      }

      Future<void> replace(HttpServer s) => _jf(s).replaceImage(
        'a2',
        'Primary',
        () => _jf(s).useRemoteImage('a2', 'Primary', 'http://art/big.jpg'),
      );

      // cover.jpg next to the songs goes first, then the new one is saved.
      var (s, calls) = await server('/music/Endless/cover.jpg', 200);
      await replace(s);
      expect(calls.where((c) => !c.startsWith('GET')), [
        'DELETE /Items/a2/Images/Primary/0',
        'POST /Items/a2/RemoteImages/Download',
      ]);

      // The new one fails: the old picture goes back.
      (s, calls) = await server('/music/Endless/cover.jpg', 500);
      await expectLater(replace(s), throwsA(isA<JellyfinException>()));
      expect(calls.last, 'POST /Items/a2/Images/Primary');

      // A picture kept in Jellyfin's own folder isn't touched.
      (s, calls) = await server('/config/metadata/library/a2/folder.jpg', 200);
      await replace(s);
      expect(calls, isNot(contains(startsWith('DELETE'))));
    },
  );

  test('only admins get the Library group, on the TV too', () async {
    final (admin, _) = await _server(admin: true);
    final (user, _) = await _server(admin: false);
    desktopLayout = false;
    expect(await canEditLibrary(_jf(admin)), isTrue);
    expect(await canEditLibrary(_jf(user)), isFalse, reason: 'not an admin');
    await admin.close();
    await user.close();
  });

  testWidgets('Edit details saves the whole record with the changes', (
    t,
  ) async {
    desktopLayout = true;
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (server, saved) = (await t.runAsync(() => _server(admin: true)))!;
    final jf = _jf(server);
    final item = MediaItem({'Id': 'm1', 'Type': 'Movie', 'Name': 'Red Horizn'});
    var changed = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: libraryRows(
                context,
                jf,
                item,
                close: () {},
                changed: () => changed++,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(PodMenuRow), findsNWidgets(4));
    expect(
      find.text('Find the right match'),
      findsOneWidget,
      reason: 'films can',
    );
    await t.tap(find.text('Edit details'));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await t.pump(const Duration(milliseconds: 40));
      }
    }

    await settle();
    final title = find.byWidgetPredicate(
      (w) => w is EditableText && w.controller.text == 'Red Horizn',
    );
    expect(title, findsOneWidget);
    await t.enterText(title, 'Red Horizon');
    // Press Save (it sits below the fold of the sheet).
    t.widget<HonuButton>(find.widgetWithText(HonuButton, 'Save')).onPressed!();
    await settle();
    expect(saved.single['Name'], 'Red Horizon');
    expect(saved.single['Path'], '/films/red-horizon.mkv');
    expect(saved.single['ProviderIds'], {'Tmdb': '42'});
    expect(saved.single['Genres'], ['Sci-fi']);
    expect(changed, 1);
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16));
  });

  testWidgets('a song: title, artists, track and disc', (t) async {
    desktopLayout = true;
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (server, saved) = (await t.runAsync(() => _server(admin: true)))!;
    final jf = _jf(server);
    final song = MediaItem({'Id': 's1', 'Type': 'Audio', 'Name': 'Morning Fg'});
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showEditSong(context, jf, song),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await t.pump(const Duration(milliseconds: 40));
      }
    }

    await settle();
    Finder field(String text) => find.byWidgetPredicate(
      (w) => w is EditableText && w.controller.text == text,
    );
    expect(find.text('Sort title'), findsNothing, reason: 'a song has none');
    expect(field('Still Water'), findsOneWidget, reason: 'its album');
    await t.enterText(field('Morning Fg'), 'Morning Fog');
    await t.enterText(field('Lowland Choir').first, 'Lowland Choir, Ada');
    await t.enterText(field('1').first, '4');
    t.widget<HonuButton>(find.widgetWithText(HonuButton, 'Save')).onPressed!();
    await settle();
    final record = saved.single;
    expect(record['Name'], 'Morning Fog');
    expect(record['ArtistItems'], [
      {'Name': 'Lowland Choir'},
      {'Name': 'Ada'},
    ]);
    expect(record['IndexNumber'], 4);
    expect(record['ParentIndexNumber'], 1);
    expect(record['Genres'], ['Folk']);
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16));
  });

  testWidgets('TV: a Library page opens on its first field; its arrow goes '
      'back to the menu', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (server, _) = (await t.runAsync(() => _server(admin: true)))!;
    final jf = _jf(server);
    final item = MediaItem({'Id': 'm1', 'Type': 'Movie', 'Name': 'Red Horizn'});
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: PanelHost(
            covered: true,
            child: Builder(
              builder: (context) => Column(
                children: libraryRows(context, jf, item, changed: () {}),
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    await t.tap(find.text('Edit details'));
    await settle();
    final heading = find.byType(PanelHeading);
    expect(heading, findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<SheetField>()
          ?.label,
      'Title',
      reason: 'the first field is lit, not nothing',
    );
    await t.tap(heading);
    await settle();
    expect(find.byType(PanelHeading), findsNothing);
    expect(find.text('Edit details'), findsOneWidget, reason: 'menu stays');
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16));
  });

  testWidgets('music: no score, overview or identify; saving leaves them', (
    t,
  ) async {
    desktopLayout = true;
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (server, saved) = (await t.runAsync(() => _server(admin: true)))!;
    final jf = _jf(server);
    final item = MediaItem({
      'Id': 'a1',
      'Type': 'MusicAlbum',
      'Name': 'Endless',
    });
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: libraryRows(
                context,
                jf,
                item,
                close: () {},
                changed: () {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Find the right match'), findsNothing);
    await t.tap(find.text('Edit details'));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await t.pump(const Duration(milliseconds: 40));
      }
    }

    await settle();
    expect(find.text('YEAR'), findsOneWidget);
    expect(find.text('SCORE'), findsNothing);
    expect(find.text('OVERVIEW'), findsNothing);
    t.widget<HonuButton>(find.widgetWithText(HonuButton, 'Save')).onPressed!();
    await settle();
    expect(saved.single['Overview'], 'Kept as it was.');
    expect(saved.single['CommunityRating'], 7.5);

    // Refresh asks: keep your edits (fill in only what's missing) or not.
    await t.tap(find.text('Refresh details'));
    await settle();
    await t.tap(find.text('Keep my edits'));
    await t.tap(find.text('Refresh'));
    await settle();
    expect(saved.last, {'replace': 'false'});
    await t.pump(const Duration(seconds: 5));
    await settle();

    // An upload goes up as base64 with the picture's type.
    await t.runAsync(
      () => jf.uploadImage('a1', 'Primary', [1, 2, 3], png: true),
    );
    expect(saved.last, {
      'type': 'image/png',
      'bytes': [1, 2, 3],
    });
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16));
  });

  testWidgets('Images: sizes shown; the trash shows on hover and removes', (
    t,
  ) async {
    desktopLayout = true;
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (server, saved) = (await t.runAsync(() => _server(admin: true)))!;
    final jf = _jf(server);
    final item = MediaItem({
      'Id': 'm1',
      'Type': 'Movie',
      'Name': 'Red Horizon',
    });
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: libraryRows(
                context,
                jf,
                item,
                close: () {},
                changed: () {},
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await t.pump(const Duration(milliseconds: 40));
      }
    }

    await t.tap(find.text('Images'));
    await settle();
    expect(find.text('1000 × 1500'), findsOneWidget, reason: 'the poster');
    await t.tap(find.text('Backdrop'));
    await settle();
    expect(find.text('3840 × 2160'), findsOneWidget);
    expect(find.text('1920 × 1080'), findsOneWidget, reason: 'both backdrops');

    final removes = find.byWidgetPredicate(
      (w) => w is HonuIconButton && w.semanticLabel.startsWith('Remove'),
    );
    double trash(int i) => t
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: removes.at(i),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(trash(1), 0, reason: 'hidden until hovered');
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(
      t.getCenter(find.text('1920 × 1080')) - const Offset(0, 80),
    );
    await t.pump();
    expect(trash(1), 1, reason: 'hovered');
    expect(trash(0), 0);
    t.widget<HonuIconButton>(removes.at(1)).onPressed!();
    await settle();
    expect(saved, isEmpty, reason: 'asks first');
    await t.tap(find.text('Delete it'));
    await settle();
    expect(saved.last, {'deleted': '/Items/m1/Images/Backdrop/1'});
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16));
  });
}
