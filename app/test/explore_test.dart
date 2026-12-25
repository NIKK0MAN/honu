// Explore against a fake Jellyfin server on localhost.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/input/gamepad_navigator.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/library/explore_page.dart';
import 'package:honu/ui/media.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

Future<HttpServer> _fakeServer() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final start = int.parse(req.uri.queryParameters['startIndex'] ?? '0');
    req.response.write(
      jsonEncode({
        'TotalRecordCount': 20,
        'Items': [
          for (var i = start; i < 20 && i < start + 60; i++)
            {
              'Id': 'f$i',
              'Type': switch (req.uri.queryParameters['includeItemTypes']) {
                'MusicAlbum' => 'MusicAlbum',
                'Book' => 'Book',
                _ => 'Movie',
              },
              'People': [
                {'Name': 'Ines Okoro', 'Type': 'Author'},
              ],
              'Name': 'Film $i',
              'AlbumArtist': 'Lowland Choir',
              'ProductionYear': 2000 + i,
            },
        ],
      }),
    );
    await req.response.close();
  });
  return server;
}

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('D-pad moves cover to cover, A opens the centre one', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    MediaItem? opened;
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: ExplorePage.library(
          jellyfin: jf,
          library: (id: 'lib', name: 'Movies', collectionType: 'movies'),
          query: (
            sort: LibrarySort.title,
            unwatched: false,
            favourites: false,
            genre: null,
            decade: null,
          ),
          onOpen: (i) => opened = i,
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Film 0'), findsOneWidget);
    expect(find.text('2000'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(); // the wall's clock starts
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Film 1'), findsOneWidget);
    // Left of the first cover wraps round to the end of the wall's row.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump(); // the wall's clock starts
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Film 6'), findsOneWidget, reason: '7 covers per row');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(opened?.name, 'Film 6');
    expect(find.textContaining('Film '), findsOneWidget, reason: 'one caption');
    // At rest nothing redraws; the stick sets the wall going again.
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(t.binding.transientCallbackCount, 0);
    leftStick.value = const Offset(1, 0);
    await t.pump();
    expect(t.binding.transientCallbackCount, greaterThan(0));
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    leftStick.value = Offset.zero;
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Film 6'), findsNothing);
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('music: albums wall with the CD and the artist', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: ExplorePage.music(
          jellyfin: jf,
          libraryId: 'mu',
          query: (
            sort: MusicSort.name,
            favourites: false,
            genre: null,
            decade: null,
          ),
          onOpen: (_) {},
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Music · Explore'), findsOneWidget);
    expect(find.text('Film 0'), findsOneWidget);
    expect(find.text('LOWLAND CHOIR · 2000'), findsOneWidget);
    expect(find.byType(HonuDisc), findsWidgets, reason: 'CDs behind covers');
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('books: a wall of book covers with the author', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: ExplorePage.books(
          jellyfin: jf,
          libraryId: 'bk',
          choice: (
            sort: BookSort.title,
            only: const {},
            genre: null,
            decade: null,
          ),
          onOpen: (_) {},
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Books · Explore'), findsOneWidget);
    expect(find.text('Film 0'), findsOneWidget);
    expect(find.text('INES OKORO · 2000'), findsOneWidget);
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
  });
}
