// Music mode: the status pod pushes the search bar and the page down,
// rather than lying over them, and the same motion plays back on close.
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/social/presence.dart';
import 'package:honu/features/social/social.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/phone/phone_music.dart';
import 'package:honu/phone/phone_shell.dart' show PhoneNavButton;
import 'package:honu/phone/phone_ui.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/pod.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => phoneLayout = true);
  tearDown(() => phoneLayout = false);

  testWidgets('the status pod makes room, then gives it back', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final jf = Jellyfin(
      'http://127.0.0.1:1',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    )..userName = 'Claude';
    addTearDown(jf.close);
    final social = Social(jf)..available = true;
    Social.current = social;
    addTearDown(() => Social.current = null);
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: PhoneMusic(
            jellyfin: jf,
            library: (id: 'm', name: 'Music', collectionType: 'music'),
            musicMode: true,
          ),
        ),
      ),
    );
    await t.pump(const Duration(seconds: 1));
    final bar = find.byType(PhoneSearchBar);
    double top() => t.getRect(bar).top;
    final rest = top();
    final me = find.byWidgetPredicate(
      (w) =>
          w is HonuFocusable &&
          (w.semanticLabel?.startsWith('Your status') ?? false),
    );

    // Open: the bar moves down, frame by frame (no jump), to clear the
    // pod as it really lays out.
    await t.tap(me);
    final seen = <double>[rest];
    for (var i = 0; i < 60; i++) {
      await t.pump(const Duration(milliseconds: 16));
      seen.add(top());
    }
    final pod = t.getRect(find.byType(HonuPod));
    expect(top(), greaterThan(pod.bottom), reason: 'nothing under the pod');
    expect(top(), lessThan(pod.bottom + 24), reason: 'only the room needed');
    for (var i = 1; i < seen.length; i++) {
      expect((seen[i] - seen[i - 1]).abs(), lessThan(14), reason: 'frame $i');
    }

    // Closed with a tap below: the pill fades first (the bar stays), then
    // the bar comes back up.
    await t.tapAt(const Offset(195, 700));
    await t.pump(const Duration(milliseconds: 100));
    expect(top(), seen.last);
    await t.pumpAndSettle();
    expect(top(), rest);
    expect(t.binding.transientCallbackCount, 0, reason: 'nothing ticking');

    // Turned round halfway: it eases back from where it was.
    await t.tap(me);
    await t.pump(const Duration(milliseconds: 150));
    await t.pump(const Duration(milliseconds: 16));
    final half = top();
    expect(half, greaterThan(rest));
    expect(half, lessThan(seen.last));
    await t.tapAt(const Offset(195, 700));
    var last = half;
    for (var i = 0; i < 60; i++) {
      await t.pump(const Duration(milliseconds: 16));
      expect((top() - last).abs(), lessThan(14), reason: 'frame $i back');
      last = top();
    }
    await t.pumpAndSettle();
    expect(top(), rest);
    social.dispose();
  });

  testWidgets('☰, Sort and Explore wait for the pod to fully close', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final jf = Jellyfin(
      'http://127.0.0.1:1',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    )..userName = 'Claude';
    addTearDown(jf.close);
    final social = Social(jf)
      ..available = true
      ..friends = [
        Friend({'Id': 'a', 'Name': 'Mika', 'Status': 'online'}),
      ];
    Social.current = social;
    addTearDown(() => Social.current = null);
    Widget music(bool mode) => MaterialApp(
      theme: honuTheme(),
      home: Scaffold(
        body: PhoneMusic(
          jellyfin: jf,
          library: (id: 'm', name: 'Music', collectionType: 'music'),
          musicMode: mode,
        ),
      ),
    );
    await t.pumpWidget(music(true));
    await t.pump(const Duration(seconds: 1));
    final me = find.byWidgetPredicate(
      (w) =>
          w is HonuFocusable &&
          (w.semanticLabel?.startsWith('Your status') ?? false),
    );
    final buttons = find.ancestor(
      of: find.byType(PhoneNavButton),
      matching: find.byType(AnimatedOpacity),
    );
    double shown() => t.widget<AnimatedOpacity>(buttons.first).opacity;
    bool taps() => !t
        .widget<IgnorePointer>(
          find
              .ancestor(of: buttons.first, matching: find.byType(IgnorePointer))
              .first,
        )
        .ignoring;
    PresenceState presence() => t.state(find.byType(Presence));
    expect(shown(), 1);

    // Opening: they go at once.
    await t.tap(me);
    await t.pump();
    expect(shown(), 0);
    expect(taps(), isFalse);
    await t.pumpAndSettle();

    // Closing: hidden while the pill fades and the avatar goes home; back
    // only once the pod has really closed.
    await t.tapAt(const Offset(195, 700));
    var ms = 0;
    while (presence().statusOpen) {
      expect(shown(), 0, reason: '${ms}ms into closing');
      expect(taps(), isFalse);
      await t.pump(const Duration(milliseconds: 16));
      ms += 16;
    }
    expect(ms, greaterThanOrEqualTo(480), reason: 'pill fade + avatar move');
    expect(shown(), 1);
    expect(taps(), isTrue);
    await t.pumpAndSettle();
    expect(t.binding.transientCallbackCount, 0, reason: 'nothing ticking');

    // Another pod opened on the way out (a friend's): they stay hidden
    // throughout.
    await t.tap(me);
    await t.pumpAndSettle();
    await t.tapAt(const Offset(195, 700));
    await t.pump(const Duration(milliseconds: 300));
    expect(shown(), 0);
    await t.tap(
      find.byWidgetPredicate(
        (w) =>
            w is HonuFocusable &&
            (w.semanticLabel?.startsWith('Mika') ?? false),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await t.pump(const Duration(milliseconds: 16));
      expect(shown(), 0, reason: 'frame $i after reopening');
    }

    // Music mode turned off with the pod open, then on again: the page is
    // as it was, buttons back and no room left under a pod that's gone.
    final rest = t.getRect(find.byType(PhoneSearchBar)).top;
    await t.pumpWidget(music(false));
    await t.pumpAndSettle();
    await t.pumpWidget(music(true));
    await t.pumpAndSettle();
    expect(shown(), 1);
    expect(t.getRect(find.byType(PhoneSearchBar)).top, lessThan(rest));
    social.dispose();
  });
}
