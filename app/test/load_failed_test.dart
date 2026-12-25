// A page whose things didn't load says so and offers to try again: it never
// says there are none.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/books/books_view.dart';
import 'package:honu/features/library/library_view.dart';
import 'package:honu/features/music/music_view.dart';
import 'package:honu/features/search/search_view.dart';
import 'package:honu/phone/phone_library.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/media.dart';
import 'package:honu/ui/placeholders.dart';
import 'package:honu/ui/plastic.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

Library _library(String type) =>
    (id: 'lib', name: 'Things', collectionType: type);

void main() {
  setUpAll(() => HttpOverrides.global = null);

  late HttpServer server;
  late Jellyfin jf;
  var broken = true;

  // Two films, albums or books, whatever is asked; or no good answer.
  Future<void> start(WidgetTester t) => t.runAsync(() async {
    broken = true;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) {
      r.response.persistentConnection = false;
      final type = r.uri.queryParameters['includeItemTypes'] ?? 'Movie';
      if (broken) r.response.statusCode = 500;
      r.response
        ..write(
          jsonEncode({
            'Items': [
              for (final n in ['One', 'Two'])
                {'Id': n, 'Name': 'Tide $n', 'Type': type.split(',').first},
            ],
            'TotalRecordCount': 2,
          }),
        )
        ..close();
    });
    jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> show(WidgetTester t, Size size, Widget page) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(body: page),
      ),
    );
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.runAsync(() => server.close(force: true));
    await t.pump(const Duration(seconds: 16)); // kept connections
  }

  // The page while its server fails, then after Try again. Where the first
  // grey shape stood on its floor, the first thing ([tile]) comes to stand.
  void page(
    String name,
    Widget Function(ScrollController) build, {
    required Finder tile,
  }) => testWidgets('$name: no answer, then Try again', (t) async {
    await start(t);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await show(t, const Size(1920, 1080), build(scroll));
    final shape = find.byWidgetPredicate(
      (w) => w is Ghost && w.size.height > 20,
    );
    final stood = t.getRect(shape.first).bottomLeft;
    await settle(t);
    expect(find.text('Couldn’t load this'), findsOneWidget);
    expect(find.byType(Ghost), findsNothing);
    expect(find.textContaining('yet'), findsNothing);
    broken = false;
    await t.tap(find.text('Try again'));
    await settle(t);
    expect(find.text('Couldn’t load this'), findsNothing);
    expect(find.byType(Ghost), findsNothing);
    expect(t.getRect(tile.first).bottomLeft, stood);
    await done(t);
  });

  page(
    'a library',
    (scroll) => LibraryView(
      jellyfin: jf,
      library: _library('movies'),
      onOpen: (_) {},
      onHome: () {},
      serverName: 'home',
      entry: FocusNode(),
      scroll: scroll,
    ),
    tile: find.descendant(
      of: find.byType(HonuPoster),
      matching: find.byType(ClipRect),
    ),
  );
  page(
    'music',
    (scroll) => MusicView(
      jellyfin: jf,
      library: _library('music'),
      entry: FocusNode(),
      scroll: scroll,
    ),
    tile: find.byType(PlasticCover),
  );
  page(
    'books',
    (scroll) => BooksView(
      jellyfin: jf,
      library: _library('books'),
      entry: FocusNode(),
      scroll: scroll,
    ),
    tile: find.byType(PlasticCover),
  );

  testWidgets('a search with no answer isn’t "nothing found"', (t) async {
    await start(t);
    await show(
      t,
      const Size(1920, 1080),
      SearchView(jellyfin: jf, onOpen: (_) {}, query: ''),
    );
    await show(
      t,
      const Size(1920, 1080),
      SearchView(jellyfin: jf, onOpen: (_) {}, query: 'tide'),
    );
    await settle(t);
    expect(find.text('Couldn’t search'), findsOneWidget);
    expect(find.textContaining('Nothing for'), findsNothing);
    await done(t);
  });

  testWidgets('a phone library, the same', (t) async {
    phoneLayout = true;
    addTearDown(() => phoneLayout = false);
    await start(t);
    await show(
      t,
      const Size(390, 844),
      PhoneLibraryPage(
        jellyfin: jf,
        library: _library('movies'),
        title: 'Movies',
      ),
    );
    await settle(t);
    expect(find.text('Couldn’t load this'), findsOneWidget);
    expect(find.textContaining('Nothing in'), findsNothing);
    broken = false;
    await t.tap(find.text('Try again'));
    await settle(t);
    expect(find.text('Tide One'), findsOneWidget);
    await done(t);
  });
}
