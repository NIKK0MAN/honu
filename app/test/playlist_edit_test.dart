// Editing playlists against a fake Jellyfin: who may edit, adding, moving
// and removing songs, saving the Edit playlist sheet.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/music/add_to_playlist.dart';
import 'package:honu/features/music/cover_crop.dart';
import 'package:honu/features/music/new_playlist.dart';
import 'package:honu/phone/phone_ui.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

typedef _Asked = ({String method, String path, String query, String body});

/// A fake Jellyfin: playlist p1 is mine, p2 shared to listen only.
Future<(HttpServer, List<_Asked>)> _server() async {
  final asked = <_Asked>[];
  final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  s.listen((req) async {
    final body = await utf8.decodeStream(req);
    final path = req.uri.path;
    asked.add((
      method: req.method,
      path: path,
      query: req.uri.query,
      body: body,
    ));
    final res = req.response;
    if (path == '/Playlists/p1/Users/me') {
      res.write('{"UserId":"me","CanEdit":true}');
    } else if (path == '/Playlists/p3/Users/me') {
      res.write('{"UserId":"me","CanEdit":true}');
    } else if (path == '/Playlists/p3' && req.method == 'GET') {
      res.write(
        '{"OpenAccess":false,"Shares":[{"UserId":"me","CanEdit":true}],'
        '"ItemIds":[]}',
      );
    } else if (path == '/Playlists/p2/Users/me') {
      res.statusCode = 404;
    } else if (path == '/Items') {
      res.write(
        '{"Items":[{"Id":"p1","Type":"Playlist","Name":"Mine"},'
        '{"Id":"p2","Type":"Playlist","Name":"Theirs"}]}',
      );
    } else if (path == '/Playlists/p1' && req.method == 'GET') {
      res.write(
        '{"OpenAccess":false,"Shares":[{"UserId":"maya","CanEdit":true}],'
        '"ItemIds":[]}',
      );
    }
    await res.close();
  });
  return (s, asked);
}

Jellyfin _jf(HttpServer s) => Jellyfin(
  'http://127.0.0.1:${s.port}',
  deviceId: 'd',
  token: 't',
  userId: 'me',
);

MediaItem _song(String id, String entry) =>
    MediaItem({'Id': id, 'Type': 'Audio', 'Name': id, 'PlaylistItemId': entry});

void main() {
  setUpAll(() => HttpOverrides.global = null);

  test('moveItem drops a dragged row at its new place', () {
    expect(moveItem([0, 1, 2, 3], 0, 2), [1, 2, 0, 3]);
    expect(moveItem([0, 1, 2, 3], 3, 0), [3, 0, 1, 2]);
    expect(moveItem([0, 1, 2, 3], 1, 1), [0, 1, 2, 3]);
  });

  test('only the owner may delete; deleting asks Jellyfin', () async {
    final (s, asked) = await _server();
    addTearDown(s.close);
    final jf = _jf(s);
    expect(await jf.playlistRights('p1'), (edit: true, own: true));
    expect(await jf.playlistRights('p3'), (edit: true, own: false));
    expect(await jf.playlistRights('p2'), (edit: false, own: false));
    await jf.deletePlaylist('p1');
    expect(asked.last.method, 'DELETE');
    expect(asked.last.path, '/Items/p1');
  });

  test('the cover square stays square and inside the photo', () {
    const photo = Size(4000, 3000);
    expect(centreSquare(photo), const Rect.fromLTWH(500, 0, 3000, 3000));
    // Dragged past the edge: pushed back in.
    expect(
      clampCrop(const Rect.fromLTWH(-200, 100, 3000, 3000), photo),
      const Rect.fromLTWH(0, 0, 3000, 3000),
    );
    // Zoomed out too far: the whole short side; in too far: a tenth.
    expect(clampCrop(const Rect.fromLTWH(0, 0, 9000, 9000), photo).width, 3000);
    expect(
      clampCrop(const Rect.fromLTWH(1000, 1000, 10, 10), photo),
      const Rect.fromLTWH(855, 855, 300, 300),
    );
  });

  testWidgets('the chosen square is saved as a square PNG', (tester) async {
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 200, 100),
        ui.Paint()..color = const Color(0xFF336699),
      );
      final photo = await recorder.endRecording().toImage(200, 100);
      final png = await renderCover(photo, centreSquare(const Size(200, 100)));
      final back = await decodeUpright(png);
      expect((back.width, back.height), (100, 100));
      // Big photos come out 1000 across at most.
      expect(
        (await decodeUpright(
          await renderCover(
            photo,
            const Rect.fromLTWH(0, 0, 100, 100),
            size: 40,
          ),
        )).width,
        40,
      );
    });
  });

  testWidgets('a photo stored on its side is sent upright, others untouched', (
    t,
  ) async {
    // 64 x 32: red on the left, blue on the right.
    final plain = base64Decode(
      '/9j/4AAQSkZJRgABAQAASABIAAD/wAARCAAgAEADASIAAhEBAxEB/8QAHwAAAQUBAQ'
      'EBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQR'
      'BRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3OD'
      'k6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZ'
      'mqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8v'
      'P09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgEC'
      'BAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRCh'
      'YkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3'
      'eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0t'
      'PU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9sAQwACAgICAgIDAgIDBQMDAwUGBQUF'
      'BQYIBgYGBgYICggICAgICAoKCgoKCgoKDAwMDAwMDg4ODg4PDw8PDw8PDw8P/9sAQw'
      'ECAgIEBAQHBAQHEAsJCxAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ'
      'EBAQEBAQEBAQEBAQEBAQ/90ABAAE/9oADAMBAAIRAxEAPwD4vooor+Uz/fwKKKKAPk'
      'Oiiiv+qg/5rwooooA//9D4vooor+Uz/fwKKKKAPkOiiiv+qg/5rwooooA//9k=',
    );
    // The same with a phone's note: turn it a quarter to the right.
    Uint8List turned(int way, {bool little = false}) {
      List<int> n(int v, int bytes) {
        final big = [for (var i = bytes - 1; i >= 0; i--) v >> (8 * i) & 255];
        return little ? big.reversed.toList() : big;
      }

      final exif = [
        ...ascii.encode('Exif'), 0, 0, //
        ...ascii.encode(little ? 'II' : 'MM'), ...n(42, 2), ...n(8, 4),
        ...n(1, 2), ...n(0x0112, 2), ...n(3, 2), ...n(1, 4), //
        ...n(way, 2), 0, 0, ...n(0, 4),
      ];
      return Uint8List.fromList([
        ...plain.take(2), 0xFF, 0xE1, 0, exif.length + 2, ...exif, //
        ...plain.skip(2),
      ]);
    }

    await t.runAsync(() async {
      for (final same in [
        plain,
        turned(1),
        Uint8List.fromList([1, 2, 3]),
        Uint8List.sublistView(turned(6), 0, 20),
      ]) {
        expect(identical(await uprightPhoto(same), same), isTrue);
      }
      for (final little in [true, false]) {
        final sent = await uprightPhoto(turned(6, little: little));
        final image = await decodeUpright(sent);
        expect((image.width, image.height), (32, 64));
        final px = (await image.toByteData())!;
        expect(px.getUint8(0), greaterThan(200), reason: 'red on top');
        expect(px.getUint8(px.lengthInBytes - 2), greaterThan(200));
      }
      final small = await uprightPhoto(turned(6), most: 32);
      expect((await decodeUpright(small)).height, 32);
    });
  });

  test('lists only the playlists you may edit', () async {
    final (s, _) = await _server();
    addTearDown(s.close);
    final lists = await _jf(s).editablePlaylists();
    expect([for (final p in lists) p.id], ['p1']);
  });

  test('adds, moves and removes by entry, as Jellyfin wants', () async {
    final (s, asked) = await _server();
    addTearDown(s.close);
    final jf = _jf(s);
    var reloaded = 0;
    final edits = PlaylistEdits(
      jf,
      MediaItem({'Id': 'p1', 'Type': 'Playlist'}),
      reload: () => reloaded++,
    );
    final songs = [_song('a', 'ea'), _song('b', 'eb'), _song('c', 'ec')];

    await jf.addToPlaylist('p1', ['x', 'y']);
    final moved = edits.move(songs, 0, 2);
    final left = edits.remove(moved, 0);
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect([for (final t in moved) t.id], ['b', 'c', 'a']);
    expect([for (final t in left) t.id], ['c', 'a']);
    expect(asked.map((a) => '${a.method} ${a.path}?${a.query}'), [
      'POST /Playlists/p1/Items?ids=x,y&userId=me',
      'POST /Playlists/p1/Items/ea/Move/2?',
      'DELETE /Playlists/p1/Items?entryIds=eb',
    ]);
    expect(reloaded, 0);
  });

  testWidgets('Edit playlist: filled in, Save changes updates it', (t) async {
    desktopLayout = true;
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(() {
      desktopLayout = false;
      t.view.reset();
    });
    final (s, asked) = (await t.runAsync(_server))!;
    final jf = _jf(s);
    String? saved;
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => saved = await showNewPlaylist(
                context,
                jf,
                playlist: MediaItem({
                  'Id': 'p1',
                  'Type': 'Playlist',
                  'Name': 'Late night drives',
                }),
              ),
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
    expect(find.text('Edit playlist'), findsOneWidget);
    expect(find.text('Late night drives'), findsOneWidget);
    await t.enterText(find.byType(EditableText), 'Night drives');
    await t.tap(find.text('Save changes'));
    await settle();

    final update = asked.singleWhere(
      (a) => a.method == 'POST' && a.path == '/Playlists/p1',
    );
    // Shared with Maya before: still shared (Chosen friends was picked).
    expect(jsonDecode(update.body), {
      'Name': 'Night drives',
      'IsPublic': false,
      'Users': [
        {'UserId': 'maya', 'CanEdit': true},
      ],
    });
    expect(saved, 'p1');
    jf.close();
    await t.runAsync(s.close);
  });

  testWidgets('a held row let go in place is a hold; dragged, a move', (
    t,
  ) async {
    final held = <int>[];
    final moves = <(int, int)>[];
    await t.pumpWidget(
      MaterialApp(
        home: HoldOrDrag(
          onHold: held.add,
          builder: (start, end) => ReorderableListView.builder(
            itemCount: 3,
            onReorderStart: start,
            onReorderEnd: end,
            onReorderItem: (a, b) => moves.add((a, b)),
            itemBuilder: (_, i) =>
                SizedBox(key: ValueKey(i), height: 60, child: Text('Song $i')),
          ),
        ),
      ),
    );
    await t.longPress(find.text('Song 1'));
    await t.pumpAndSettle();
    expect(held, [1]);
    expect(moves, isEmpty);

    final g = await t.startGesture(t.getCenter(find.text('Song 0')));
    await t.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(0, 15));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await t.pumpAndSettle();
    expect(held, [1], reason: 'a drag is not a hold');
    expect(moves, isNotEmpty);
  });
}
