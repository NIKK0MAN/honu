import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/features/library/edit_item.dart';
import 'package:honu/features/music/cover_crop.dart';
import 'package:honu/features/social/edit_profile.dart';
import 'package:honu/phone/phone_details.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('a picture is a PNG by its signature, not its name', () {
    expect(isPng([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]), isTrue);
    expect(isPng([0xFF, 0xD8, 0xFF, 0xE0]), isFalse, reason: 'a JPEG');
    expect(isPng([0x89]), isFalse);
  });

  testWidgets('sliding along the tabs chooses where the finger lifts', (
    t,
  ) async {
    final chosen = <String>[];
    var selected = 'Primary';
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) => PhoneTabsPill(
                fill: true,
                margin: 0,
                tabs: const [
                  ('Primary', 'Poster'),
                  ('Backdrop', 'Backdrop'),
                  ('Logo', 'Logo'),
                ],
                chosen: selected,
                onChoose: (v) => setState(() {
                  chosen.add(v);
                  selected = v;
                }),
              ),
            ),
          ),
        ),
      ),
    );
    expect(t.getSize(find.byType(PhoneTabsPill)).width, 800);
    final gaps = [
      for (final (a, b) in [('Poster', 'Backdrop'), ('Backdrop', 'Logo')])
        t.getCenter(find.text(b)).dx - t.getCenter(find.text(a)).dx,
    ];
    expect(gaps.first, closeTo(gaps.last, 0.01), reason: 'equal shares');

    final drag = await t.startGesture(t.getCenter(find.text('Poster')));
    await drag.moveBy(const Offset(20, 0));
    await drag.moveTo(t.getCenter(find.text('Backdrop')));
    await t.pump();
    await drag.moveTo(t.getCenter(find.text('Logo')));
    await t.pump();
    expect(chosen, isEmpty, reason: 'nothing changes while sliding');
    await drag.up();
    await t.pumpAndSettle();
    expect(chosen, ['Logo']);

    await t.tap(find.text('Backdrop'));
    await t.pumpAndSettle();
    expect(chosen, ['Logo', 'Backdrop'], reason: 'a tap still chooses');
  });

  test('a profile picture is the square you chose, 640 across', () async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
      const Rect.fromLTWH(0, 0, 2000, 1500),
      Paint()..color = const Color(0xFF336699),
    );
    final photo = await recorder.endRecording().toImage(2000, 1500);
    final crop = centreSquare(const Size(2000, 1500));
    expect(crop, const Rect.fromLTWH(250, 0, 1500, 1500));

    final png = await profilePicture(photo, crop);
    expect(isPng(png), isTrue);
    final saved = await decodeUpright(png);
    expect((saved.width, saved.height), (640, 640));
  });
}
