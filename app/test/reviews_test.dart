// Reviews against a fake Honu Social on localhost.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/social/reviews.dart';
import 'package:honu/ui/nav.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/pod.dart';
import 'package:honu/ui/stars.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

Future<(HttpServer, Jellyfin, List<Map>)> _serve(WidgetTester t) async {
  final posted = <Map>[];
  final server = (await t.runAsync(() async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    s.listen((req) async {
      if (req.method == 'POST') {
        posted.add(jsonDecode(await utf8.decoder.bind(req).join()) as Map);
      }
      req.response.statusCode = 204;
      await req.response.close();
    });
    return s;
  }))!;
  final jf = Jellyfin(
    'http://127.0.0.1:${server.port}',
    deviceId: 'd',
    token: 't',
    userId: 'u',
  );
  return (server, jf, posted);
}

Future<void> _wait(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 20 && !done(); i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _close(WidgetTester t, HttpServer server, Jellyfin jf) async {
  jf.close();
  await t.runAsync(server.close);
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 16));
}

Widget _app(Widget child) => MaterialApp(
  theme: honuTheme(),
  home: Scaffold(
    body: FocusTraversalGroup(policy: HonuTraversalPolicy(), child: child),
  ),
);

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('TV: the keyboard grows out of your card; stars, type, Post', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (server, jf, posted) = await _serve(t);
    var changed = 0;
    final Reviews reviews = (
      average: 3.8,
      reviews: [
        (
          userId: 'u',
          name: 'Me',
          stars: 4.0,
          text: 'Quietly devastating.',
          mine: true,
        ),
        (userId: 'm', name: 'Mika', stars: 3.5, text: null, mine: false),
        (userId: 's', name: 'Sam', stars: 6, text: 'Lovely.', mine: false),
      ],
    );
    expect(reviewsTitle(reviews), 'Friends · ★ 1.9', reason: 'out of five');
    await t.pumpWidget(
      _app(
        ReviewCards(
          jellyfin: jf,
          item: MediaItem({'Id': 'm1', 'Type': 'Movie', 'Name': 'Red Horizon'}),
          reviews: reviews,
          onChanged: () => changed++,
        ),
      ),
    );
    // Closed: pills, no words.
    expect(find.text('Quietly devastating.'), findsNothing);
    expect(find.text('Lovely.'), findsNothing);
    // A friend's with words opens to read them; back closes it.
    await t.tap(find.text('Sam'));
    await t.pumpAndSettle();
    expect(find.text('Lovely.'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Lovely.'), findsNothing);
    expect(
      t.getTopLeft(find.text('You')).dx,
      lessThan(t.getTopLeft(find.text('Mika')).dx),
      reason: 'yours first',
    );
    // Selecting your card: the keyboard, Post on it.
    await t.tap(find.text('You'));
    await t.pumpAndSettle();
    expect(find.text('POST'), findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<HonuFocusable>()
          ?.semanticLabel,
      'a',
      reason: 'the keys take focus as they grow',
    );
    // Back puts it away and keeps what you had.
    await t.tap(find.text('d'));
    await t.pump();
    expect(
      find.textContaining('devastating.d', findRichText: true),
      findsOneWidget,
    );
    // The controller's Back (B / Circle) closes it too, focus on your pill.
    Actions.invoke(
      FocusManager.instance.primaryFocus!.context!,
      const LeavePodIntent(),
    );
    await t.pumpAndSettle();
    expect(find.text('POST'), findsNothing);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<HonuFocusable>()
          ?.semanticLabel,
      startsWith('Your review'),
    );
    // Again: what you had, without the d. Type, up to the stars, right is
    // half a star more, Post.
    await t.tap(find.text('You'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('devastating.d', findRichText: true),
      findsNothing,
    );
    await t.tap(find.text('d'));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<HonuFocusable>()
          ?.semanticLabel,
      startsWith('Your rating'),
    );
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    await t.tap(find.text('POST'));
    await _wait(t, () => changed > 0);
    expect(posted.last, {'Stars': 5.0, 'Text': 'Quietly devastating.d'});
    expect(changed, 1, reason: 'the cards reload');
    await t.pumpAndSettle();
    expect(find.text('POST'), findsNothing, reason: 'the keyboard went');
    await _close(t, server, jf);
  });

  testWidgets('desktop: stars on your pill save; open it to write', (t) async {
    desktopLayout = true;
    addTearDown(() => desktopLayout = false);
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (server, jf, posted) = await _serve(t);
    var changed = 0;
    await t.pumpWidget(
      _app(
        ReviewCards(
          jellyfin: jf,
          item: MediaItem({'Id': 'm1', 'Type': 'Movie', 'Name': 'Reef'}),
          // No review yet: your pill, closed.
          reviews: (average: null, reviews: const []),
          onChanged: () => changed++,
        ),
      ),
    );
    expect(find.text('What did you think?'), findsNothing);
    // The pencil opens it. No stars: Post sends nothing (they flash).
    await t.tap(find.byType(PodButton));
    await t.pumpAndSettle();
    expect(find.text('What did you think?'), findsOneWidget);
    await t.tap(find.text('Post'));
    await t.pump(const Duration(seconds: 1));
    expect(posted, isEmpty);
    await t.tap(find.byType(PodButton));
    await t.pumpAndSettle();
    expect(find.text('What did you think?'), findsNothing);
    // On the pill, the second star's right half: two stars (4 of 10),
    // saved at once.
    final stars = t.getTopLeft(find.byType(HonuStars));
    await t.tapAt(stars + const Offset(26 * 1.2 + 20, 12));
    await _wait(t, () => changed > 0);
    expect(posted.last, {'Stars': 4, 'Text': null});
    // Open, write; past 280 characters it's cut at the limit.
    await t.tap(find.byType(PodButton));
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText), 'word ' * 80);
    await t.pump();
    expect(
      t.widget<EditableText>(find.byType(EditableText)).controller.text.length,
      280,
    );
    await t.enterText(find.byType(EditableText), 'Gentle and strange.');
    await t.pump();
    await t.tap(find.text('Post'));
    await _wait(t, () => changed > 1);
    expect(posted.last, {'Stars': 4, 'Text': 'Gentle and strange.'});
    await t.pumpAndSettle();
    expect(find.text('What did you think?'), findsNothing, reason: 'closed');
    await _close(t, server, jf);
  });

  testWidgets('the pencil sits in the middle of the pill\'s end', (t) async {
    final (server, jf, _) = await _serve(t);
    addTearDown(() => phoneLayout = desktopLayout = false);
    for (final phone in [true, false]) {
      phoneLayout = phone;
      desktopLayout = true;
      await t.pumpWidget(
        _app(
          Align(
            alignment: Alignment.topLeft,
            child: ReviewCards(
              key: ValueKey(phone),
              jellyfin: jf,
              item: MediaItem({'Id': 'm1', 'Type': 'Movie'}),
              reviews: (average: null, reviews: []),
              onChanged: () {},
            ),
          ),
        ),
      );
      await t.pump();
      final pencil = t.getCenter(find.byType(PodButton).first);
      final you = t.getCenter(find.byType(HonuAvatar).first);
      // As far from its end as the avatar from the other.
      expect(pencil - you, const Offset(348 - 92, 0));
    }
    await _close(t, server, jf);
  });
}
