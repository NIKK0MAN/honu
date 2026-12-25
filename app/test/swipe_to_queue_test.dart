// A song swiped right: a plus on its album's colour, then Honu's green and a
// check once far enough to add; let go short of that, nothing is added. And
// the seek ring's finger.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/playback/music.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/core/session/settings.dart';
import 'package:honu/features/onboarding/services.dart';
import 'package:honu/phone/phone_now_playing.dart';
import 'package:honu/phone/phone_song_menu.dart';
import 'package:honu/ui/icons.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

class _Music extends MusicPlayer {
  final added = <String>[];
  @override
  void addToQueue(Jellyfin jf, List<MediaItem> tracks, {MediaItem? from}) =>
      added.addAll([for (final t in tracks) t.name]);
}

class _NoVault implements TokenVault {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String token) async {}
  @override
  Future<void> delete(String key) async {}
}

void main() {
  testWidgets('swiped far enough: a check, and it is queued', (t) async {
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final jf = Jellyfin(
      'http://127.0.0.1:9',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    addTearDown(jf.close);
    final music = _Music();
    await t.pumpWidget(
      HonuServices(
        store: ProfileStore(dir, _NoVault()),
        settings: HonuSettings(dir),
        music: music,
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          theme: honuTheme(),
          home: Align(
            alignment: Alignment.topCenter,
            child: PhoneSwipeToQueue(
              jf: jf,
              track: MediaItem({'Id': 't', 'Type': 'Audio', 'Name': 'Fog'}),
              color: const Color(0xFF884422),
              child: const SizedBox(width: 500, height: 60, child: Text('Fog')),
            ),
          ),
        ),
      ),
    );
    Finder icon(HonuIcons i) =>
        find.byWidgetPredicate((w) => w is HonuIcon && w.icon == i);

    // Short of it: a plus, and nothing added.
    var finger = await t.startGesture(t.getCenter(find.byType(Dismissible)));
    await finger.moveBy(const Offset(30, 0));
    await finger.moveBy(const Offset(60, 0));
    await t.pump();
    expect(icon(HonuIcons.plus), findsOneWidget);
    await finger.up();
    await t.pumpAndSettle();
    expect(music.added, isEmpty);

    // Far enough: the check, before letting go and until the row is back.
    finger = await t.startGesture(t.getCenter(find.byType(Dismissible)));
    await finger.moveBy(const Offset(30, 0));
    await finger.moveBy(const Offset(300, 0));
    await t.pump();
    expect(icon(HonuIcons.check), findsOneWidget);
    expect(music.added, isEmpty);
    await finger.up();
    await t.pump();
    await t.pump(const Duration(milliseconds: 250));
    expect(music.added, ['Fog']);
    expect(icon(HonuIcons.check), findsOneWidget);
    await t.pump(const Duration(milliseconds: 250));
    await t.pump(const Duration(milliseconds: 180)); // nearly back
    expect(icon(HonuIcons.check), findsOneWidget);
    await t.pumpAndSettle();
    expect(icon(HonuIcons.check), findsNothing);
    expect(music.added, ['Fog']);
  });

  test('the seek ring is where the finger is, clockwise from the top', () {
    expect(ringAt(const Offset(1, 0), 0), closeTo(.25, 1e-9));
    expect(ringAt(const Offset(0, 1), 0), closeTo(.5, 1e-9));
    expect(ringAt(const Offset(-1, 0), 0), closeTo(.75, 1e-9));
    // Just across the top from the song: its near end, not the far one.
    expect(ringAt(const Offset(-.1, -1), .02), lessThan(0));
    expect(ringAt(const Offset(.1, -1), .98), greaterThan(1));
  });
}
