// Details against a fake Jellyfin server on localhost.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/details/details_page.dart';
import 'package:honu/features/details/person_page.dart';
import 'package:honu/features/playback/play.dart';
import 'package:honu/ui/controls.dart';
import 'package:honu/ui/pod.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/icons.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/pod_menu.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

final _requests = <String>[];

Future<HttpServer> _fakeServer() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    _requests.add('${req.method} ${req.uri.path}');
    final p = req.uri.path;
    final season = req.uri.queryParameters['seasonId'];
    final Object? reply = switch (p) {
      '/Items/m1' => {
        'Id': 'm1',
        'Type': 'Movie',
        'Name': 'Red Horizon',
        'ProductionYear': 1977,
        'OfficialRating': 'PG',
        'RunTimeTicks': 72600000000,
        'People': [
          {'Id': 'p1', 'Name': 'Ada Lane', 'Role': 'Surveyor', 'Type': 'Actor'},
          {'Id': 'p2', 'Name': 'Director X', 'Type': 'Director'},
        ],
        'MediaSources': [
          {
            'Size': 58000000000,
            'MediaStreams': [
              {
                'Type': 'Video',
                'Width': 3840,
                'VideoRange': 'HDR',
                'DisplayTitle': '4K HEVC HDR10',
              },
              {
                'Type': 'Audio',
                'IsDefault': true,
                'DisplayTitle': 'English 5.1 Atmos',
              },
              {'Type': 'Subtitle'},
              {'Type': 'Subtitle'},
            ],
          },
        ],
      },
      '/Items/m9' => {
        'Id': 'm9',
        'Type': 'Movie',
        'Name': 'Long Tale',
        'Overview': List.filled(
          80,
          'A keeper hears a knock at night.',
        ).join(' '),
      },
      '/Items/v1' => {
        'Id': 'v1',
        'Type': 'Movie',
        'Name': 'Two Cuts',
        'RunTimeTicks': 72600000000,
        'MediaSources': [
          {
            'Id': 'v1',
            'Name': 'Two Cuts',
            'Size': 58000000000,
            'MediaStreams': [
              {'Type': 'Video', 'Width': 3840, 'VideoRange': 'HDR'},
            ],
          },
          {
            'Id': 'v1b',
            'Name': "Two Cuts - Director's cut",
            'Size': 14000000000,
            'MediaStreams': [
              {'Type': 'Video', 'Width': 1920},
            ],
          },
        ],
      },
      '/Items/c1' => {
        'Id': 'c1',
        'Type': 'BoxSet',
        'Name': 'Tide Collection',
        'ChildCount': 3,
      },
      '/Items' when req.uri.queryParameters['parentId'] == 'c1' => {
        'Items': [
          {
            'Id': 'f1',
            'Type': 'Movie',
            'Name': 'First Tide',
            'ProductionYear': 2001,
            'UserData': {'Played': true},
          },
          {
            'Id': 'f2',
            'Type': 'Movie',
            'Name': 'Second Tide',
            'ProductionYear': 2003,
          },
          {
            'Id': 'f3',
            'Type': 'Movie',
            'Name': 'Third Tide',
            'ProductionYear': 2005,
          },
        ],
      },
      '/Items/s1' => {
        'Id': 's1',
        'Type': 'Series',
        'Name': 'Low Tide',
        'ProductionYear': 2022,
        'Status': 'Continuing',
        'ChildCount': 2,
        'People': [
          {'Id': 'p9', 'Name': 'Wren Hale', 'Role': 'Keeper', 'Type': 'Actor'},
          {'Id': 'p8', 'Name': 'Ola Finch', 'Role': 'Pilot', 'Type': 'Actor'},
        ],
      },
      '/Items/e24' => {
        'Id': 'e24',
        'Type': 'Episode',
        'Name': 'The Lighthouse',
        'SeriesName': 'Low Tide',
        'SeriesId': 's1',
        'ParentIndexNumber': 2,
        'IndexNumber': 4,
        'ProductionYear': 2023,
        'Overview': 'The keeper hears a knock.',
        'RunTimeTicks': 28800000000,
      },
      '/Shows/NextUp' => {
        'Items': [
          {
            'Id': 'e24',
            'Type': 'Episode',
            'Name': 'The Lighthouse',
            'SeriesName': 'Low Tide',
            'ParentIndexNumber': 2,
            'IndexNumber': 4,
          },
        ],
      },
      '/Shows/s1/Seasons' => {
        'Items': [
          {
            'Id': 'sea1',
            'Type': 'Season',
            'Name': 'Season 1',
            'IndexNumber': 1,
          },
          {
            'Id': 'sea2',
            'Type': 'Season',
            'Name': 'Season 2',
            'IndexNumber': 2,
          },
        ],
      },
      '/Shows/s1/Episodes' => {
        'Items': [
          if (season == 'sea1')
            {
              'Id': 'e11',
              'Type': 'Episode',
              'Name': 'The Keeper',
              'IndexNumber': 1,
              'RunTimeTicks': 28800000000,
              'UserData': {'Played': true},
            }
          else
            for (var i = 1; i <= (_seriesReviews ? 18 : 20); i++)
              {
                'Id': 'e2$i',
                'Type': 'Episode',
                'Name': i == 4 ? 'The Lighthouse' : 'Tide $i',
                'IndexNumber': i,
                'RunTimeTicks': 28800000000,
              },
        ],
      },
      '/Items/m1/PlaybackInfo' => {
        'PlaySessionId': 'ps',
        'MediaSources': [
          {
            'Id': 'm1',
            'SupportsDirectPlay': true,
            'DefaultAudioStreamIndex': 1,
            'MediaStreams': [
              {'Type': 'Audio', 'Index': 1, 'DisplayTitle': 'English'},
              {'Type': 'Audio', 'Index': 2, 'DisplayTitle': 'French'},
              {
                'Type': 'Subtitle',
                'Index': 3,
                'DisplayTitle': 'English',
                'Codec': 'srt',
              },
            ],
          },
        ],
      },
      '/HonuSocial/Reviews/m1' => {
        'Average': 4.0,
        'Count': 1,
        'Reviews': [
          {
            'UserId': 'mk',
            'Name': 'Mika',
            'Stars': 4.0,
            'Text': 'Quiet and strange.',
            'Mine': false,
          },
        ],
      },
      '/HonuSocial/Reviews/s1' when _seriesReviews => {
        'Average': 8.0,
        'Count': 1,
        'Reviews': [
          {
            'UserId': 'mk',
            'Name': 'Mika',
            'Stars': 8,
            'Text': 'Calm and odd.',
            'Mine': false,
          },
        ],
      },
      _ when p.endsWith('/Similar') => {'Items': []},
      _ when p.startsWith('/UserFavoriteItems/') => {},
      _ => null,
    };
    if (reply == null) req.response.statusCode = 404;
    req.response.write(jsonEncode(reply ?? {}));
    await req.response.close();
  });
  return server;
}

/// The fake series has friends' reviews (Friends between Episodes and Cast).
var _seriesReviews = false;

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 20; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await t.pump();
  }
}

Future<(HttpServer, Jellyfin)> _open(
  WidgetTester t,
  MediaItem item, {
  Size size = const Size(1920, 1080),
}) async {
  t.view.physicalSize = size;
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
      home: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.pageUp): TabIntent(-1),
          SingleActivator(LogicalKeyboardKey.pageDown): TabIntent(1),
        },
        child: FocusTraversalGroup(
          policy: HonuTraversalPolicy(),
          child: DetailsPage(jellyfin: jf, item: item),
        ),
      ),
    ),
  );
  await _settle(t);
  return (server, jf);
}

Future<void> _close(WidgetTester t, HttpServer server, Jellyfin jf) async {
  jf.close();
  await t.runAsync(server.close);
  await t.pumpWidget(const SizedBox());
  // Profile pictures leave a kept-alive connection; its idle timer runs in
  // the test clock.
  await t.pump(const Duration(seconds: 16));
}

void main() {
  setUpAll(() => HttpOverrides.global = null);

  test('collection Play: resume, else first unwatched, else first', () {
    MediaItem film(String id, {bool played = false, double? pct}) => MediaItem({
      'Id': id,
      'Type': 'Movie',
      'UserData': {'Played': played, 'PlayedPercentage': ?pct},
    });
    expect(
      nextInCollection([
        film('a', played: true),
        film('b'),
        film('c', pct: 40),
      ])!.id,
      'c',
    );
    expect(
      nextInCollection([film('a', played: true), film('b'), film('c')])!.id,
      'b',
    );
    expect(
      nextInCollection([film('a', played: true), film('b', played: true)])!.id,
      'a',
    );
    expect(nextInCollection([]), isNull);
  });

  testWidgets('collection: its films below, next one named', (t) async {
    final (server, jf) = await _open(
      t,
      MediaItem({'Id': 'c1', 'Type': 'BoxSet', 'Name': 'Tide Collection'}),
    );
    expect(find.text('COLLECTION · 3 MOVIES'), findsOneWidget);
    // The text column faded in once everything it shows had loaded.
    expect(
      t
          .widget<AnimatedOpacity>(
            find.ancestor(
              of: find.text('COLLECTION · 3 MOVIES'),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity,
      1,
    );
    expect(
      find.text('Second Tide · 2003'),
      findsOneWidget,
      reason: 'next film',
    );
    expect(find.text('Play · Second Tide'), findsOneWidget, reason: 'pod line');
    expect(find.text('2001 · WATCHED'), findsOneWidget);
    expect(find.text('Third Tide'), findsOneWidget);
    expect(find.text('MORE LIKE THIS'), findsNothing);
    // Down from the pod: Films sits at the top, the pod's screen gone,
    // even with nothing after it.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await _settle(t);
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(t.getTopLeft(find.text('MOVIES')).dy, closeTo(180, 2));
    await _close(t, server, jf);
  });
  setUp(_requests.clear);

  testWidgets('a long description ends in … and scrolls when focused', (
    t,
  ) async {
    final (server, jf) = await _open(
      t,
      MediaItem({'Id': 'm9', 'Type': 'Movie', 'Name': 'Long Tale'}),
    );
    Text overview() =>
        t.widget<Text>(find.textContaining('A keeper hears a knock').first);
    expect(overview().overflow, TextOverflow.ellipsis);
    Focus.of(t.element(find.textContaining('A keeper hears a knock').first))
        .requestFocus();
    await t.pump();
    expect(
      overview().maxLines,
      isNull,
      reason: 'focused: the whole text, to scroll',
    );
    await _close(t, server, jf);
  });

  testWidgets('desktop: a scroll glides between the two screens', (t) async {
    desktopLayout = true;
    addTearDown(() => desktopLayout = false);
    final (server, jf) = await _open(
      t,
      MediaItem({'Id': 'm1', 'Type': 'Movie', 'Name': 'Red Horizon'}),
    );
    await _settle(t);
    // The page's own scroll (the longest one).
    final page = t
        .widgetList<SingleChildScrollView>(find.byType(SingleChildScrollView))
        .map((w) => w.controller)
        .whereType<ScrollController>()
        .where((c) => c.hasClients && c.position.axis == Axis.vertical)
        .reduce(
          (a, b) =>
              a.position.maxScrollExtent >= b.position.maxScrollExtent ? a : b,
        );
    // Wheel events carry their time: a pause between them is a new scroll.
    var clock = const Duration(seconds: 1);
    Future<void> notch(double dy, {Duration gap = const Duration(seconds: 1)}) {
      clock += gap;
      return t.sendEventToBinding(
        PointerScrollEvent(
          timeStamp: clock,
          position: const Offset(400, 500),
          scrollDelta: Offset(0, dy),
        ),
      );
    }

    Future<void> wheel(double dy) async {
      await notch(dy);
      await t.pumpAndSettle();
    }

    await wheel(60);
    expect(
      page.offset,
      greaterThan(900),
      reason: 'one notch down: on to the second screen',
    );
    final second = page.offset;
    // The same scroll still going (no pause) stops at the second's top.
    await notch(-60, gap: const Duration(milliseconds: 50));
    await t.pumpAndSettle();
    expect(page.offset, second, reason: 'no pause: stays on the second');
    await wheel(-60);
    expect(page.offset, 0, reason: 'a new notch up: back to the first');
    // Notches during a glide don't restart it: it arrives at once.
    for (var i = 0; i < 5; i++) {
      await notch(60, gap: const Duration(milliseconds: 60));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.pump(const Duration(milliseconds: 100));
    expect(page.offset, second);
    // Coming up from further down stops at the second's top first.
    if (page.position.maxScrollExtent > second + 200) {
      await wheel(150);
      expect(page.offset, greaterThan(second + 100));
      await notch(-200, gap: const Duration(milliseconds: 50));
      await t.pumpAndSettle();
      expect(page.offset, second, reason: 'stops at the second screen');
    }
    await _close(t, server, jf);
  });

  for (final back in ['its button', 'Escape']) {
    testWidgets('desktop: back from a cast member by $back keeps your place', (
      t,
    ) async {
      desktopLayout = true;
      addTearDown(() => desktopLayout = false);
      final (server, jf) = await _open(
        t,
        MediaItem({'Id': 'm1', 'Type': 'Movie', 'Name': 'Red Horizon'}),
      );
      await _settle(t);
      final face = find.text('Ada Lane');
      await t.ensureVisible(face);
      await t.pumpAndSettle();
      final place = t.getTopLeft(face);
      await t.tap(face);
      await _settle(t);
      expect(find.byType(PersonPage), findsOneWidget);
      if (back == 'Escape') {
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        if (find.byType(PersonPage).evaluate().isNotEmpty) {
          t.state<NavigatorState>(find.byType(Navigator).first).maybePop();
        }
      } else {
        await t.tap(
          find
              .descendant(
                of: find.byType(PersonPage),
                matching: find.byType(HonuIconButton),
              )
              .first,
        );
      }
      await _settle(t);
      await t.pumpAndSettle();
      expect(find.byType(PersonPage), findsNothing);
      expect(t.getTopLeft(face), place);
      await _close(t, server, jf);
    });
  }

  testWidgets('desktop: on a short laptop window the pod stays in view', (
    t,
  ) async {
    desktopLayout = true;
    addTearDown(() => desktopLayout = false);
    // 1920×1080 screen less the title bar and taskbar.
    final (server, jf) = await _open(
      t,
      MediaItem({'Id': 'm1', 'Type': 'Movie', 'Name': 'Red Horizon'}),
      size: const Size(1920, 980),
    );
    await _settle(t);
    final pod = find.byType(PodCircleButton);
    final start = t.getRect(pod);
    expect(start.bottom, lessThan(980), reason: 'not cut off at the bottom');
    var clock = const Duration(seconds: 1);
    Future<void> wheel(double dy) async {
      clock += const Duration(seconds: 1);
      await t.sendEventToBinding(
        PointerScrollEvent(
          timeStamp: clock,
          position: const Offset(400, 500),
          scrollDelta: Offset(0, dy),
        ),
      );
      await t.pumpAndSettle();
    }

    await wheel(60);
    expect(t.getRect(pod).bottom, lessThan(0), reason: 'scrolled away');
    await wheel(-60);
    expect(t.getRect(pod), start, reason: 'back where it started');
    await _close(t, server, jf);
  });

  testWidgets('movie: facts, the file, cast and favourite', (t) async {
    // The item a library grid would hold (its menu reads this one).
    final film = MediaItem({
      'Id': 'm1',
      'Type': 'Movie',
      'Name': 'Red Horizon',
    });
    final (server, jf) = await _open(t, film);
    expect(find.text('Red Horizon'), findsOneWidget);
    expect(find.text('1977 · PG'), findsOneWidget); // the length is in the pod
    expect(find.text('THIS FILE'), findsNothing);
    expect(find.text('2h 1m · 4K HDR'), findsOneWidget, reason: 'pod line');
    expect(find.text('Ada Lane'), findsOneWidget);
    expect(find.text('Director X'), findsNothing, reason: 'actors only');
    expect(find.text('DIRECTED BY'), findsOneWidget, reason: 'crew');
    await t.tap(find.text('DIRECTOR X'));
    await _settle(t);
    expect(
      find.descendant(
        of: find.byType(PersonPage),
        matching: find.text('DIRECTOR'),
      ),
      findsOneWidget,
      reason: "the director's page, not an actor's",
    );
    t.state<NavigatorState>(find.byType(Navigator).first).pop();
    await _settle(t);
    // Friends: the section of cards, out of five.
    expect(find.text('FRIENDS · ★ 2.0'), findsOneWidget);
    expect(
      find.text('Quiet and strange.'),
      findsNothing,
      reason: 'pills, closed',
    );
    // Down from Play reaches Friends (your pill first),
    // not Cast below the pod.
    String? label() => FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<HonuFocusable>()
        ?.semanticLabel;
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await _settle(t);
    expect(label(), startsWith('Your review'));
    // Held down (a repeat): it stops at Friends, as the desktop wheel does.
    await t.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
    await _settle(t);
    expect(label(), startsWith('Your review'), reason: 'a held Down stops');
    // Down moves on from it (it used to hold focus).
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await _settle(t);
    expect(label(), startsWith('Ada Lane'), reason: 'on to Cast');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await _settle(t);
    expect(label(), startsWith('Your review'), reason: 'and back');
    // Opened with the controller: the first key has focus, and up and
    // down stay on the keyboard (and your stars) until Back.
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500)); // it grows open
    await t.pump();
    await t.pump();
    expect(label(), 'a', reason: 'the keys take focus');
    for (var i = 0; i < 8; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await _settle(t);
    }
    expect(find.text('POST'), findsOneWidget);
    expect(label(), 'SPACE', reason: 'down stops at the bottom row');
    for (var i = 0; i < 8; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await _settle(t);
    }
    expect(
      label(),
      startsWith('Your rating'),
      reason: 'up stops at your stars',
    );
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500)); // and closes
    expect(find.text('POST'), findsNothing);
    expect(label(), startsWith('Your review'), reason: 'back on your pill');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await _settle(t);

    // Right from Play is the favourite button.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(t);
    expect(_requests, contains('POST /UserFavoriteItems/m1'));
    // Down from the back button lands on Play (not the nearest card).
    Focus.of(
      t.element(
        find.descendant(
          of: find.byType(HonuIconButton).first,
          matching: find.byType(HonuIcon),
        ),
      ),
    ).requestFocus();
    await t.pump();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<HonuFocusable>()
          ?.semanticLabel,
      'Back',
    );
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await _settle(t);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<HonuFocusable>()
          ?.semanticLabel,
      anyOf('Play', 'Resume'),
    );
    expect(film.isFavorite, isTrue, reason: 'the library menu says so too');
    await _close(t, server, jf);
  });

  testWidgets('movie: the pod settings keep focus in the menu', (t) async {
    final (server, jf) = await _open(
      t,
      MediaItem({'Id': 'm1', 'Type': 'Movie', 'Name': 'Red Horizon'}),
    );
    String focused() {
      final c = FocusManager.instance.primaryFocus?.context;
      if (c == null) return 'none';
      String? label;
      c.visitAncestorElements((e) {
        final w = e.widget;
        if (w is Semantics && w.properties.label != null) {
          label = w.properties.label;
          return false;
        }
        return true;
      });
      final row = c.findAncestorWidgetOfExactType<PodMenuRow>();
      return row?.label ?? label ?? '${c.widget}';
    }

    // Play → favourite → settings.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(focused(), 'Options');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(t);
    expect(focused(), 'Subtitles');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(t);
    expect(focused(), 'Off', reason: 'the current choice, in the new level');
    await t.binding.handlePopRoute();
    await _settle(t);
    expect(focused(), 'Subtitles', reason: 'Back: up a level');
    await t.binding.handlePopRoute();
    await _settle(t);
    expect(focused(), 'Options', reason: 'Back: menu closed');
    expect(find.text('Red Horizon'), findsOneWidget, reason: 'still here');
    await _close(t, server, jf);
  });

  testWidgets('versions: the pod line opens them (Figma 07d)', (t) async {
    final (server, jf) = await _open(
      t,
      MediaItem({'Id': 'v1', 'Type': 'Movie', 'Name': 'Two Cuts'}),
    );
    String? label() => FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<HonuFocusable>()
        ?.semanticLabel;
    // Play → favourite → the version line.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _settle(t);
    expect(label(), 'Version, 2h 1m · 4K HDR');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(t);
    expect(find.text('Version'), findsOneWidget);
    expect(find.text("Director's cut"), findsOneWidget);
    expect(find.text('14 GB'), findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<PodMenuRow>()
          ?.label,
      '4K HDR',
      reason: 'opens on the one chosen',
    );
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(t);
    expect(find.text('Version'), findsNothing, reason: 'closed');
    expect(label(), "Version, 2h 1m · Director's cut", reason: 'back on it');
    await _close(t, server, jf);
  });

  testWidgets('series: next episode and episodes by season', (t) async {
    final (server, jf) = await _open(
      t,
      MediaItem({'Id': 's1', 'Type': 'Series', 'Name': 'Low Tide'}),
    );
    expect(find.text('TV SHOW · 2 SEASONS'), findsOneWidget);
    expect(find.text('S2 · E4  The Lighthouse'), findsOneWidget);
    expect(find.text('E1 · Tide 1'), findsOneWidget, reason: 'season 2');

    String focused() => FocusManager.instance.primaryFocus!.context!
        .findAncestorWidgetOfExactType<HonuFocusable>()!
        .semanticLabel!;
    Future<void> press(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      await t.pumpAndSettle();
    }

    // Down from Play lands on the next episode, not the season tabs.
    await press(LogicalKeyboardKey.arrowDown);
    expect(focused(), startsWith('E4 · The Lighthouse'));
    // Through the grid (5 per row, 4 rows) and on to Cast...
    for (var i = 0; i < 3; i++) {
      await press(LogicalKeyboardKey.arrowDown);
    }
    expect(focused(), startsWith('E19'));
    // The page followed it down: the tile is fully on screen.
    final tile = t.getRect(find.text('E19 · Tide 19'));
    expect(tile.bottom, lessThanOrEqualTo(1080));
    expect(tile.top, greaterThan(180));
    await press(LogicalKeyboardKey.arrowDown);
    expect(focused(), startsWith('Wren Hale'));
    // ...and back up returns to the last episode, then down to Cast again.
    await press(LogicalKeyboardKey.arrowUp);
    expect(focused(), startsWith('E19'));
    // ...and it's on screen, not hidden below while the page shows the tabs.
    final back = t.getRect(find.text('E19 · Tide 19'));
    expect(back.bottom, lessThanOrEqualTo(1080));
    expect(back.top, greaterThan(180));
    await press(LogicalKeyboardKey.arrowDown);
    expect(focused(), startsWith('Wren Hale'));

    // Bumpers (Page Up here) switch seasons only while in Episodes.
    await press(LogicalKeyboardKey.pageUp);
    expect(find.text('E1 · Tide 1'), findsOneWidget, reason: 'not in Episodes');
    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.pageUp);
    await _settle(t);
    expect(find.text('E1 · The Keeper'), findsOneWidget);
    expect(focused(), startsWith('E1 · The Keeper'), reason: 'focus kept');
    // ...and the season tabs are back in view above the episodes.
    final tabs = t.getRect(find.text('Season 1'));
    expect(tabs.top, greaterThan(180));
    expect(tabs.bottom, lessThan(1080));
    // Mid-screen, clear of the header band.
    await Scrollable.ensureVisible(
      t.element(find.text('Season 1')),
      alignment: 0.5,
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Season 1'));
    await _settle(t);
    expect(find.text('E1 · The Keeper'), findsOneWidget);
    expect(find.text('48 MIN · WATCHED'), findsOneWidget);
    await _close(t, server, jf);
  });

  testWidgets(
    'series: Friends first, then down from a short last row to Cast',
    (t) async {
      // 18 episodes: rows of 5, then 3; E14 has nothing right under it.
      _seriesReviews = true;
      addTearDown(() => _seriesReviews = false);
      final (server, jf) = await _open(
        t,
        MediaItem({'Id': 's1', 'Type': 'Series', 'Name': 'Low Tide'}),
      );
      String focused() =>
          FocusManager.instance.primaryFocus!.context!
              .findAncestorWidgetOfExactType<HonuFocusable>()!
              .semanticLabel ??
          'unnamed';
      Future<void> press(LogicalKeyboardKey k) async {
        await t.sendKeyEvent(k);
        await t.pumpAndSettle();
      }

      // Friends holds the top of the second screen, as on a film.
      await press(LogicalKeyboardKey.arrowDown);
      expect(focused(), isNot(startsWith('E')), reason: 'Friends first');
      await press(LogicalKeyboardKey.arrowDown);
      expect(focused(), startsWith('E4 · The Lighthouse'));
      for (var i = 0; i < 2; i++) {
        await press(LogicalKeyboardKey.arrowDown);
      }
      expect(focused(), startsWith('E14'));
      await press(LogicalKeyboardKey.arrowDown);
      expect(focused(), startsWith('E18'), reason: 'the short last row');
      await press(LogicalKeyboardKey.arrowDown);
      expect(focused(), startsWith('Wren Hale'), reason: 'on to Cast');
      await _close(t, server, jf);
    },
  );

  testWidgets('episode: its own page, no reviews', (t) async {
    final (server, jf) = await _open(
      t,
      MediaItem({'Id': 'e24', 'Type': 'Episode', 'Name': 'The Lighthouse'}),
    );
    expect(find.text('EPISODE · S2 · E4'), findsOneWidget);
    expect(find.text('Low Tide'), findsOneWidget, reason: 'the show');
    expect(find.text('The Lighthouse'), findsOneWidget, reason: 'the episode');
    expect(find.text('The keeper hears a knock.'), findsOneWidget);
    expect(_requests.where((r) => r.contains('Reviews')), isEmpty);
    await _close(t, server, jf);
  });
}
