// Works for everyone: what a screen reader says, touch areas, "… More", ⋯
// on song rows, and buttons that can't be pressed yet.
import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/phone/phone_details.dart';
import 'package:honu/phone/phone_ui.dart';
import 'package:honu/ui/controls.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/media.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child) => MaterialApp(
  theme: honuTheme(),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  setUpAll(() async {
    final font = await File('assets/fonts/DMSans-Variable.ttf').readAsBytes();
    await (FontLoader(
      'DM Sans',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });
  tearDown(() => phoneLayout = false);

  test('a tile out loud', () {
    expect(
      spokenTile('Dark', subtitle: 'season 2, episode 7', progress: .5),
      'Dark, season 2, episode 7, half watched',
    );
    expect(spokenTile('Dark', subtitle: '', progress: 1), 'Dark, watched');
  });

  testWidgets('PhoneTap: one button, with hold and swipe in Actions', (
    t,
  ) async {
    final did = <String>[];
    await t.pumpWidget(
      _app(
        PhoneTap(
          label: 'Carefree, playing',
          onTap: () => did.add('tap'),
          onHold: () => did.add('hold'),
          actions: {'Add to queue': () => did.add('queue')},
          child: const Text('Carefree'),
        ),
      ),
    );
    final said = t.getSemantics(find.byType(PhoneTap));
    expect(said.label, 'Carefree, playing');
    expect(said.flagsCollection.isButton, isTrue);
    for (final a in ['More options', 'Add to queue']) {
      t.binding.performSemanticsAction(
        SemanticsActionEvent(
          type: SemanticsAction.customAction,
          viewId: t.view.viewId,
          nodeId: said.id,
          arguments: CustomSemanticsAction.getIdentifier(
            CustomSemanticsAction(label: a),
          ),
        ),
      );
    }
    expect(did, ['hold', 'queue']);
  });

  testWidgets('⋯ opens the menu, the rest of the row plays', (t) async {
    phoneLayout = true;
    final did = <String>[];
    await t.pumpWidget(
      _app(
        PhoneTap(
          label: 'Carefree',
          onTap: () => did.add('play'),
          child: SizedBox(
            width: 300,
            height: 52,
            child: Row(
              children: [
                const Expanded(child: Text('Carefree')),
                PhoneSongEnd(
                  length: const Duration(minutes: 3, seconds: 5),
                  color: const Color(0xFFFFFFFF),
                  onMore: () => did.add('menu'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('3:05'), findsOneWidget);
    final row = t.getRect(find.byType(PhoneTap));
    await t.tapAt(row.centerRight - const Offset(2, 0));
    await t.tapAt(row.topRight + const Offset(-40, 2));
    await t.tapAt(row.centerLeft + const Offset(4, 0));
    expect(did, ['menu', 'menu', 'play']);
  });

  testWidgets('a touch just outside still counts, further out not', (t) async {
    var taps = 0;
    await t.pumpWidget(
      _app(
        SizedBox.square(
          dimension: 60,
          child: Center(
            child: TouchArea(
              reach: const EdgeInsets.all(10),
              child: GestureDetector(
                onTap: () => taps++,
                child: const ColoredBox(
                  color: Color(0xFFFFFFFF),
                  child: SizedBox.square(dimension: 20),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final at = t.getRect(find.byType(TouchArea));
    await t.tapAt(at.center);
    await t.tapAt(at.centerLeft - const Offset(8, 0));
    await t.tapAt(at.centerLeft - const Offset(15, 0));
    expect(taps, 2);
  });

  testWidgets('a long description ends in More at the left, and opens', (
    t,
  ) async {
    final long = List.filled(60, 'word').join(' ');
    await t.pumpWidget(_app(SizedBox(width: 300, child: PhoneLongText(long))));
    final more = find.text('More');
    expect(t.getTopLeft(more).dx, t.getTopLeft(find.byType(PhoneLongText)).dx);
    final folded = t.getSize(find.byType(PhoneLongText)).height;
    expect(find.bySemanticsLabel(long), findsOneWidget);
    await t.tap(find.byType(PhoneLongText));
    await t.pump();
    expect(more, findsNothing);
    expect(
      t.getSize(find.byType(PhoneLongText)).height,
      greaterThan(folded * 2),
    );

    await t.pumpWidget(
      _app(const SizedBox(width: 300, child: PhoneLongText('Short.'))),
    );
    expect(find.text('Short.'), findsOneWidget);
    expect(more, findsNothing);
  });

  // A little too long for the screen, and very.
  for (final words in [110, 260]) {
    testWidgets('opened, $words words scroll to their end, then to Friends', (
      t,
    ) async {
      phoneLayout = true;
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final jf = Jellyfin(
        'http://127.0.0.1:1',
        deviceId: 'd',
        token: 't',
        userId: 'u',
      );
      addTearDown(jf.close);
      await t.pumpWidget(
        MaterialApp(
          theme: honuTheme(),
          home: PhoneDetails(
            jellyfin: jf,
            item: MediaItem({
              'Id': 'm',
              'Type': 'Movie',
              'Name': 'Ran',
              'Overview': List.filled(words, 'word').join(' '),
            }),
          ),
        ),
      );
      await t.pump(const Duration(seconds: 1));
      final list = find.byType(ListView).first;
      double at() => t
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position
          .pixels;
      Future<void> swipe(double dy) async {
        await t.flingFrom(const Offset(200, 300), Offset(0, dy), 1500);
        for (var i = 0; i < 40; i++) {
          await t.pump(const Duration(milliseconds: 50));
        }
      }

      // Folded: one swipe to Friends, one back, as ever.
      await swipe(-150);
      final friends = at();
      expect(friends, greaterThan(700));
      await swipe(150);
      expect(at(), 0);

      // The first screen: everything above Friends.
      Finder first() => find
          .ancestor(
            of: find.byType(PhoneLongText),
            matching: find.byWidgetPredicate(
              (w) => w is ConstrainedBox && w.key is GlobalKey,
            ),
          )
          .first;
      final folded = t.getSize(first()).height;
      await t.tap(find.text('More'));
      await t.pump();
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      // Scrolled by itself: to its end, or its title at the top.
      final shown = at();
      // Friends still starts below the screen, as when folded.
      expect(t.getSize(first()).height - shown, greaterThanOrEqualTo(folded));
      await swipe(300);
      expect(at(), 0);
      await swipe(-150);
      final end = at();
      expect(shown, closeTo(end > 420 ? 420 : end, 1));
      expect(end, inExclusiveRange(20, 700));
      // The last line is clear of the pod.
      expect(
        t.getBottomLeft(find.byType(PhoneLongText)).dy,
        lessThan(t.getTopLeft(find.byType(PhonePod)).dy + 40),
      );
      await swipe(-150);
      expect(at(), greaterThanOrEqualTo(friends));
      await swipe(150);
      expect(at(), closeTo(end, 1));
      await swipe(300);
      await swipe(300);
      expect(at(), 0);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 16));
    });
  }

  testWidgets("a button that can't be pressed says so", (t) async {
    await t.pumpWidget(
      _app(const HonuButton(label: 'Post', onPressed: null, lit: true)),
    );
    final said = t.getSemantics(find.text('Post'));
    expect(said.flagsCollection.isEnabled, Tristate.isFalse);
  });
}
