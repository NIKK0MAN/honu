// Home against a fake Jellyfin server on localhost.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/ui/media.dart';
import 'package:honu/ui/nav.dart';
import 'package:honu/ui/controls.dart';
import 'package:honu/core/desktop_bridge.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/home/home_page.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/theme.dart';
import 'package:honu/ui/tokens.dart';
import 'package:material_ui/material_ui.dart';

final _queries = <String>[];

/// While set, Recently added waits for it (a slow server).
Completer<void>? _holdLatest;

// Long enough to fill the hero's four lines and more.
final _overview = List.filled(
  12,
  'A reef keeper finds a lost current.',
).join(' ');

Future<HttpServer> _fakeServer() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final q = req.uri.queryParameters;
    if (req.uri.path == '/Items/Latest') await _holdLatest?.future;
    if (q['parentId'] != null) _queries.add(req.uri.query);
    // Like Jellyfin: a malformed number is a 400 (this once hid every film).
    if (q['imageTypeLimit'] case final n? when int.tryParse(n) == null) {
      req.response.statusCode = 400;
      await req.response.close();
      return;
    }
    final reply = switch (req.uri.path) {
      '/Items' when q['searchTerm'] != null => {
        'Items': [
          if (q['searchTerm'] == 'low') ...[
            {'Id': 'sx', 'Type': 'Series', 'Name': 'Lowlands', 'ChildCount': 1},
            {
              'Id': 'fx',
              'Type': 'Movie',
              'Name': 'Low Sun',
              'ProductionYear': 2015,
            },
            {'Id': 'ax', 'Type': 'MusicAlbum', 'Name': 'Lowland Choir'},
            {'Id': 'rx', 'Type': 'MusicArtist', 'Name': 'Lowell'},
            {'Id': 'tx', 'Type': 'Audio', 'Name': 'Low Water'},
            {'Id': 'bx', 'Type': 'Book', 'Name': 'Low Tide Tales'},
          ],
        ],
      },
      '/Items' when q['parentId'] == 'lib-m' => {
        'TotalRecordCount': 412,
        'Items': [
          if (q['startIndex'] == '0')
            for (var i = 0; i < 3; i++)
              {
                'Id': 'f$i',
                'Type': 'Movie',
                'Name': 'Film $i',
                'ProductionYear': 1990 + i,
              },
        ],
      },
      '/UserViews' => {
        'Items': [
          {'Id': 'lib-m', 'Name': 'Movies', 'CollectionType': 'movies'},
          {'Id': 'lib-tv', 'Name': 'Shows', 'CollectionType': 'tvshows'},
          {'Id': 'lib-mu', 'Name': 'Music', 'CollectionType': 'music'},
          {'Id': 'lib-b', 'Name': 'Books', 'CollectionType': 'books'},
        ],
      },
      '/Items' => {
        'Items': [
          {
            'Id': 'm1',
            'Type': 'Movie',
            'Name': 'Reef',
            'ProductionYear': 2024,
            'RunTimeTicks': 64800000000,
            'Overview': _overview,
          },
          {'Id': 'm4', 'Type': 'Series', 'Name': 'Low Tide'},
        ],
      },
      '/UserItems/Resume' => {
        'Items': [
          for (final n in ['Red Horizon', 'Pine Hollow', 'Slow Burn'])
            {'Id': n, 'Type': 'Movie', 'Name': n},
        ],
      },
      // Jellyfin lists a started episode in Next up too.
      '/Shows/NextUp' => {
        'Items': [
          {'Id': 'Slow Burn', 'Type': 'Movie', 'Name': 'Slow Burn'},
        ],
      },
      '/Items/Latest' when q['parentId'] == 'lib-b' => [
        {
          'Id': 'b1',
          'Type': 'Book',
          'Name': 'Tide Pools',
          'ProductionYear': 1998,
          // As Jellyfin: only when asked for.
          if (q['fields']!.contains('People'))
            'People': [
              {'Type': 'Author', 'Name': 'Wren Hale'},
            ],
        },
      ],
      '/Items/Latest' => [
        {'Id': 'm3', 'Type': 'Movie', 'Name': 'Night Shift'},
      ],
      _ => null,
    };
    if (reply == null) req.response.statusCode = 404;
    req.response.write(jsonEncode(reply ?? {}));
    await req.response.close();
  });
  return server;
}

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('the first rows show and take focus before Recently added', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    _holdLatest = Completer();
    addTearDown(() => _holdLatest = null);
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
        home: FocusTraversalGroup(
          policy: HonuTraversalPolicy(),
          child: HomePage(jellyfin: jf),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pump();
      }
    }

    await settle();
    expect(find.text('Reef'), findsOneWidget, reason: 'the hero');
    expect(settingsMenu, isNotNull, reason: "the Mac's Settings… menu");
    expect(find.text('CONTINUE WATCHING'), findsOneWidget);
    expect(find.text('RECENTLY ADDED · MOVIES'), findsNothing);
    expect(find.text('Nothing to watch yet'), findsNothing);
    final node = Focus.of(t.element(find.text('Red Horizon')))..requestFocus();
    await t.pump();
    expect(node.hasFocus, isTrue, reason: 'focusable as soon as it shows');
    await t.runAsync(() async => _holdLatest!.complete());
    await settle();
    expect(find.text('RECENTLY ADDED · MOVIES'), findsOneWidget);
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16)); // the held asks' time-outs
  });

  testWidgets('home shows a suggestion and only rows that have items', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    )..userName = 'Mika';
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Shortcuts(
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.pageDown): TabIntent(1),
            // The left bumper.
            SingleActivator(LogicalKeyboardKey.bracketLeft): TabIntent(-1),
            SingleActivator(LogicalKeyboardKey.slash): SearchIntent(),
          },
          child: FocusTraversalGroup(
            policy: HonuTraversalPolicy(),
            child: HomePage(jellyfin: jf),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump();
    }
    expect(find.text('Reef'), findsOneWidget);
    expect(find.text('2024 · 1H 48M'), findsOneWidget);
    expect(find.text('CONTINUE WATCHING'), findsOneWidget);
    expect(
      t
          .getTopLeft(
            find
                .ancestor(
                  of: find.text('Red Horizon'),
                  matching: find.byType(HonuWideTile),
                )
                .first,
          )
          .dy,
      closeTo(951, 2),
      reason: "first row's pictures start at the mini player's middle",
    );
    expect(
      find.text('NEXT UP'),
      findsNothing,
      reason: 'only what Continue watching has: left out, so the row is empty',
    );
    for (final library in ['MOVIES', 'SHOWS', 'MUSIC', 'BOOKS']) {
      expect(
        find.text('RECENTLY ADDED · $library', skipOffstage: false),
        findsOneWidget,
      );
    }
    expect(find.text('Tide Pools', skipOffstage: false), findsOneWidget);
    // Under a book: its author, not its year.
    expect(find.text('WREN HALE', skipOffstage: false), findsOneWidget);
    expect(find.text('Movies'), findsOneWidget, reason: 'tab from library');
    expect(find.text('TV'), findsOneWidget);

    // Down from the hero's text reaches the dots; right shows the next suggestion.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(find.text('Low Tide'), findsOneWidget);

    // Down into the rows puts that row just under the nav bar.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('CONTINUE WATCHING')).dy, closeTo(180, 1));

    // A row starts at its first item, then remembers where you were.
    String focused() => FocusManager.instance.primaryFocus!.context!
        .findAncestorWidgetOfExactType<HonuFocusable>()!
        .semanticLabel!;
    expect(focused(), 'Red Horizon');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(focused(), 'Pine Hollow');
    // Up from the first row goes back to the hero's text, at the top.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pumpAndSettle();
    expect(focused(), endsWith(', details'));

    // Up into the nav bar lands on Home; left goes round to your avatar
    // (Settings, without Honu Social), right comes back, and so do the
    // bumpers.
    String tab() =>
        (FocusManager.instance.primaryFocus!.context!.widget is Focus
            ? find
                  .descendant(
                    of: find.byWidget(
                      FocusManager.instance.primaryFocus!.context!.widget,
                    ),
                    matching: find.byType(Text),
                  )
                  .evaluate()
                  .map((e) => (e.widget as Text).data)
                  .firstOrNull
            : null) ??
        'none';
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pumpAndSettle();
    expect(tab(), 'Home');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pumpAndSettle();
    expect(focused(), 'Settings');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(tab(), 'Home');
    await t.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
    await t.pumpAndSettle();
    expect(focused(), 'Settings');
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await t.pumpAndSettle();
    expect(tab(), 'Home');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(focused(), endsWith(', details'));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // the dots
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(focused(), 'Pine Hollow');

    // Bumpers (Page Down) switch to the Movies tab: title, count, grid.
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump();
    }
    expect(find.text('412 MOVIES'), findsOneWidget);
    expect(find.text('Film 0'), findsOneWidget);
    expect(find.text('CONTINUE WATCHING'), findsNothing);
    Future<void> wait() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pump();
      }
    }

    // Only Sort and Explore on the page; filters live in the Sort sheet.
    expect(find.text('Unwatched'), findsNothing);
    await t.tap(find.text('Sort · Date added'));
    await wait();
    expect(find.text('Sort and filter'), findsOneWidget);
    // Unwatched filters the grid on the server.
    await t.tap(find.text('Unwatched'));
    await wait();
    expect(_queries.last, contains('filters=IsUnplayed'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await wait();
    expect(find.text('Sort · Date added · 1 filter'), findsOneWidget);

    // Down from the nav bar lands on Sort, even from a tab above Explore...
    Finder nav(String tab) =>
        find.descendant(of: find.byType(HonuNavBar), matching: find.text(tab));
    BuildContext now() => FocusManager.instance.primaryFocus!.context!;
    // Up from the page into the nav bar lands on this page's tab, even
    // when another tab's pill is the one above.
    Focus.of(t.element(find.text('Sort · Date added · 1 filter')))
        .requestFocus();
    await t.pump();
    Focus.of(t.element(nav('TV'))).requestFocus();
    await t.pump();
    await t.pump();
    expect(
      FocusManager.instance.primaryFocus,
      Focus.of(t.element(nav('Movies'))),
    );
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(
      now().findAncestorWidgetOfExactType<HonuChip>()?.label,
      startsWith('Sort'),
    );
    // ...and once the library is gone, Down still leaves the nav bar.
    await t.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await wait();
    Focus.of(t.element(nav('Home'))).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(now().mounted, isTrue, reason: 'focus on something on screen');
    expect(now().findAncestorWidgetOfExactType<HonuNavBar>(), isNull);
    // Music (no Sort chip yet): Down goes into its rows.
    for (var i = 0; i < 4; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await wait();
    }
    Focus.of(t.element(nav('Music'))).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(now().mounted, isTrue, reason: 'focus on something on screen');
    expect(now().findAncestorWidgetOfExactType<HonuNavBar>(), isNull);
    // Back from a library tab's own page goes up to the main nav bar on
    // that tab, not Home.
    await t.binding.handlePopRoute();
    await wait();
    expect(now().findAncestorWidgetOfExactType<HonuNavBar>(), isNotNull);
    expect(find.text('CONTINUE WATCHING'), findsNothing, reason: 'still Music');
    await t.sendKeyEvent(LogicalKeyboardKey.pageUp); // unbound: stays
    await wait();

    // Search is the tab after TV: type on the keyboard, see results.
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await t.pump(const Duration(milliseconds: 40));
      }
    }

    // Already on Search here (Page Up above isn't bound, so the bumpers
    // went Movies → TV → Music → Books → Search); one more would go on to the
    // avatars with Home behind them.
    await t.pumpAndSettle();
    for (final k in ['l', 'o', 'w']) {
      await t.tap(find.text(k));
    }
    await settle();
    expect(find.text('TV SHOWS'), findsOneWidget);
    expect(find.text('Lowlands'), findsOneWidget);
    // Music and books too, each in its own row.
    for (final row in ['ALBUMS', 'ARTISTS', 'SONGS', 'BOOKS']) {
      expect(find.text(row), findsOneWidget, reason: row);
    }
    expect(find.text('Low Tide Tales'), findsOneWidget);
    expect(find.text('Low Sun'), findsOneWidget);
    await t.tap(find.text('q'));
    await settle();
    expect(find.text('Nothing for “lowq”'), findsOneWidget);
    // On from Search to your avatar: Home shows behind it.
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await t.pumpAndSettle();
    expect(focused(), 'Settings');
    expect(find.text('Nothing for “lowq”'), findsNothing);
    expect(find.text('CONTINUE WATCHING'), findsOneWidget);
    // "/" goes to Search from anywhere on Home.
    await t.sendKeyEvent(LogicalKeyboardKey.slash);
    await t.pumpAndSettle();
    expect(find.text('CONTINUE WATCHING'), findsNothing);
    expect(find.text('SEARCH'), findsOneWidget, reason: "the keyboard's key");
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    // Image requests (profile pictures) leave a kept-alive connection whose
    // idle timer runs in the test clock.
    await t.pump(const Duration(seconds: 16));
  });

  testWidgets('an unreachable server shows the offline screen and retries', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // A port nothing listens on.
    final port = (await t.runAsync(() async {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final p = s.port;
      await s.close();
      return p;
    }))!;
    final jf = Jellyfin(
      'http://127.0.0.1:$port',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: HomePage(jellyfin: jf),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump();
    }
    expect(find.text('Can’t reach 127.0.0.1'), findsOneWidget);
    expect(find.text('TRYING AGAIN IN 10'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('TRYING AGAIN IN 9'), findsOneWidget);
    jf.close();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('desktop: typing in the nav field shows results under it', (
    t,
  ) async {
    desktopLayout = true;
    addTearDown(() => desktopLayout = false);
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = (await t.runAsync(_fakeServer))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    )..userName = 'Mika';
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: FocusTraversalGroup(
          policy: HonuTraversalPolicy(),
          child: HomePage(jellyfin: jf),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pump(const Duration(milliseconds: 25));
      }
    }

    await settle();
    expect(find.byType(HonuSearchField), findsOneWidget);
    await t.tap(find.text('Movies'));
    await settle();
    await t.tap(find.byType(HonuSearchField));
    await settle();
    final field = t.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasFocus, isTrue, reason: 'a click focuses it');
    await t.enterText(find.byType(EditableText), 'low');
    await settle();
    expect(find.text('TV SHOWS'), findsOneWidget);
    expect(find.text('Lowlands'), findsOneWidget);
    expect(find.text('q'), findsNothing, reason: 'no on-screen keyboard');
    await t.tap(find.text('Home'));
    await settle();
    expect(field.controller.text, isEmpty, reason: 'leaving clears it');
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16));
  });

  testWidgets('the hero description is never cut mid-line at a larger text '
      'size', (t) async {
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
        // Windows' "Text size" at 125%.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.25)),
          child: child!,
        ),
        home: HomePage(jellyfin: jf),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump();
    }
    // Four whole lines of 26 px text (1.45 line height), scaled.
    expect(
      t.getSize(find.text(_overview)).height,
      closeTo(26 * 1.25 * 1.45 * 4, 1),
    );
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16));
  });

  testWidgets('hero shade: text reads over a white picture, the art above and '
      'beside it stays clear', (t) async {
    const w = 1920, h = 1080;
    final c = honuTheme().extension<HonuColors>()!;
    final px = (await t.runAsync(() async {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec)
        ..drawColor(const Color(0xFFFFFFFF), BlendMode.src);
      paintHeroShade(canvas, const Size(1920, 1080), c.ground);
      final img = await rec.endRecording().toImage(w, h);
      return (await img.toByteData())!;
    }))!;
    Color at(int x, int y) {
      final i = (y * w + x) * 4;
      return Color.fromARGB(
        255,
        px.getUint8(i),
        px.getUint8(i + 1),
        px.getUint8(i + 2),
      );
    }

    // The label's and description's corners (they end 320 above the foot).
    for (final (x, y) in [(96, 565), (856, 565), (96, 760), (856, 760)]) {
      final under = at(x, y);
      final text = Color.alphaBlend(c.textOnPlastic, under);
      final ratio =
          (text.computeLuminance() + .05) / (under.computeLuminance() + .05);
      expect(ratio, greaterThanOrEqualTo(4.5), reason: 'text at $x, $y');
    }
    for (final (x, y) in [(200, 60), (1400, 500)]) {
      expect(at(x, y).computeLuminance(), greaterThan(.9), reason: '$x, $y');
    }
  });

  testWidgets('nav bar: its tabs read over a white picture', (t) async {
    final key = GlobalKey();
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: const Color(0xFFFFFFFF),
            child: Center(
              child: HonuNavBar(
                tabs: const ['Home', 'Movies', 'TV'],
                selected: 0,
                onSelect: (_) {},
                onSearch: () {},
              ),
            ),
          ),
        ),
      ),
    );
    final box = t.getRect(find.text('Movies'));
    final px = (await t.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return (await (await b.toImage()).toByteData())!;
    }))!;
    final c = honuTheme().extension<HonuColors>()!;
    // Just left of the word, down the height of its letters. Pure white is the
    // worst case (3.8:1 at the plastic's lit top); real art passes 4.5:1.
    for (final f in [.25, .5, .75]) {
      final y = box.top + box.height * f;
      final i = (y.round() * 800 + box.left.round() - 6) * 4;
      final under = Color.fromARGB(
        255,
        px.getUint8(i),
        px.getUint8(i + 1),
        px.getUint8(i + 2),
      );
      final text = Color.alphaBlend(c.textOnPlastic, under);
      expect(
        (text.computeLuminance() + .05) / (under.computeLuminance() + .05),
        greaterThan(3.7),
        reason: 'at $y: $under',
      );
    }
  });
}
