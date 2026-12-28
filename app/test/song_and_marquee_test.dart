// An iPhone song closed before it opened, and text that scrolls a few times.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/playback/native_song.dart';
import 'package:honu/ui/marquee.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('iPhone: a song closed as it opens stops waiting', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('honu/song'), (c) async {
          // As AppDelegate.swift answers an open that is closed first.
          if (c.method == 'open') throw PlatformException(code: 'closed');
          return null;
        });
    final song = NativeSongController(Uri.parse('http://127.0.0.1/a'));
    await expectLater(song.initialize(), throwsA(isA<PlatformException>()));
    await song.dispose();
  });

  testWidgets('scrolling text rests after its turns; new text goes again', (
    t,
  ) async {
    Future<void> show(String text) => t.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 60,
            child: HonuMarquee(
              text,
              style: const TextStyle(fontSize: 10),
              active: true,
              times: 2,
            ),
          ),
        ),
      ),
    );
    // Whether it moves in any of the next 10 seconds.
    Future<bool> moves() async {
      final seen = <double>{};
      for (var i = 0; i < 100; i++) {
        await t.pump(const Duration(milliseconds: 100));
        seen.add(t.getTopLeft(find.byType(Row)).dx);
      }
      return seen.length > 1;
    }

    await show('Watch party · 12 people');
    expect(await moves(), isTrue);
    for (var i = 0; i < 3; i++) {
      await moves();
    }
    expect(await moves(), isFalse);
    await show('Watch party · 12 people and more');
    expect(await moves(), isTrue);
    await t.pumpWidget(const SizedBox());
  });
}
