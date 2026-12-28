import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/social/presence.dart';
import 'package:honu/features/social/social.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/marquee.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('friends can be focused and show their card', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    String? profile;
    final jf = Jellyfin(
      'http://127.0.0.1:1',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    )..userName = 'Claude';
    final key = GlobalKey<PresenceState>();
    final social = Social(jf)
      ..available = true
      ..friends = [
        Friend({'Id': 'a', 'Name': 'Mika', 'Status': 'online'}),
        Friend({'Id': 'b', 'Name': 'Ola', 'Status': 'online'}),
      ];
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: FocusTraversalGroup(
          policy: HonuTraversalPolicy(),
          child: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(
                  child: Presence(
                    key: key,
                    social: social,
                    onSettings: () async {},
                    onOpen: (_) {},
                    onProfile: (id) => profile = id,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    String focused() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<HonuFocusable>()
            ?.semanticLabel
            ?.split(', ')
            .first ??
        'none';
    Future<void> press(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      await t.pump();
    }

    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await t.pump();
    key.currentState!.order.last.requestFocus();
    await t.pump();
    expect(focused(), 'Your status');
    await press(LogicalKeyboardKey.arrowLeft);
    expect(focused(), 'Ola');
    await press(LogicalKeyboardKey.arrowLeft);
    expect(focused(), 'Mika');
    expect(key.currentState!.order.length, 3, reason: 'Mika, Ola, you');

    // Pressing a friend opens their pod (no card before that); focus stays
    // on them; arrows don't leave; Back closes it.
    expect(find.text('Mika'), findsNothing);
    await press(LogicalKeyboardKey.enter);
    await settle();
    expect(find.text('Mika'), findsOneWidget, reason: 'their pod');
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.arrowDown);
    expect(focused(), 'Mika');
    expect(key.currentState!.back(), isTrue);
    await settle();
    expect(find.text('Mika'), findsNothing);
    expect(focused(), 'Mika');

    // Mika goes offline while focused: focus goes to your avatar, and she
    // fades out and leaves the bumpers' stops.
    social.friends = [
      Friend({'Id': 'b', 'Name': 'Ola', 'Status': 'online'}),
    ];
    social.notifyListeners();
    await settle();
    expect(focused(), 'Your status');
    expect(key.currentState!.order.length, 2);

    // Opening and closing hand focus straight over: it never drops out
    // (to the nav bar, where a pill would flash).
    final seen = <String>[];
    void note() => seen.add(focused());
    FocusManager.instance.addListener(note);
    addTearDown(() => FocusManager.instance.removeListener(note));
    // Your status pod: opens on Settings; up, down and past its right end
    // stay inside; left walks to your avatar, where A opens your profile.
    await press(LogicalKeyboardKey.enter);
    await settle();
    expect(focused(), 'Settings');
    for (final k in [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowRight,
    ]) {
      await press(k);
      expect(focused(), 'Settings', reason: '$k');
    }
    for (var i = 0; i < 6 && focused() != 'Online'; i++) {
      await press(LogicalKeyboardKey.arrowLeft);
    }
    expect(focused(), 'Online');
    // Picking a status keeps the pod open (only Back closes it).
    await press(LogicalKeyboardKey.enter);
    await settle();
    expect(focused(), 'Online');
    expect(key.currentState!.statusOpen, isTrue);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(focused(), 'Your profile');
    await press(LogicalKeyboardKey.enter);
    expect(profile, 'u');
    await press(LogicalKeyboardKey.arrowRight);
    expect(focused(), 'Online');
    expect(key.currentState!.back(), isTrue);
    await settle();
    expect(focused(), 'Your status');
    expect(seen, isNot(contains('none')), reason: 'focus never dropped');
  });

  testWidgets('more than five friends: a +N bead shows the next ones', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final jf = Jellyfin(
      'http://127.0.0.1:1',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    )..userName = 'Claude';
    final key = GlobalKey<PresenceState>();
    final social = Social(jf)
      ..available = true
      ..friends = [
        for (var i = 0; i < 7; i++)
          Friend({'Id': 'f$i', 'Name': 'F$i', 'Status': 'online'}),
      ];
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: Presence(
                  key: key,
                  social: social,
                  onSettings: () async {},
                  onOpen: (_) {},
                  onProfile: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await t.pump();
    String label(FocusNode n) => n.context!
        .findAncestorWidgetOfExactType<HonuFocusable>()!
        .semanticLabel!
        .split(', ')
        .first;
    List<String> row() => [for (final n in key.currentState!.order) label(n)];
    expect(row(), [
      '2 more friends online',
      'F0',
      'F1',
      'F2',
      'F3',
      'F4',
      'Your status',
    ]);
    expect(find.text('+2'), findsOneWidget);
    await t.tap(find.text('+2'));
    await t.pump();
    expect(row(), ['5 more friends online', 'F5', 'F6', 'Your status']);
    await t.tap(find.text('+5'));
    await t.pump();
    expect(row().sublist(1, 6), ['F0', 'F1', 'F2', 'F3', 'F4']);
    // Six: the last takes the place "+1" would.
    social
      ..friends = social.friends.take(6).toList()
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      ..notifyListeners();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('+'), findsNothing);
    expect(row(), ['F0', 'F1', 'F2', 'F3', 'F4', 'F5', 'Your status']);
  });

  testWidgets('long scrolling text shows inside a column', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 200,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                HonuMarquee(
                  'Kendrick Lamar Live: The Big Steppers Tour',
                  active: true,
                  style: const TextStyle(fontSize: 20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 100));
    final size = t.getSize(find.byType(HonuMarquee));
    expect(size.height, greaterThan(10));
    expect(size.width, 200);
  });
}
