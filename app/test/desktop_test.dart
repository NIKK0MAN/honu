// The desktop layout's own pieces: the layout choice, the compact
// right-click menu, the Volume menu and the nav's typed search field.
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/playback/volume.dart';
import 'package:honu/features/playback/item_menu.dart';
import 'package:honu/ui/icons.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/nav.dart';
import 'package:honu/ui/pod_menu.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child) => MaterialApp(
  theme: honuTheme(),
  home: Scaffold(body: child),
);

void main() {
  testWidgets(
    'split-page art is as tall as the window, or leaves the pod its room',
    (t) async {
      desktopLayout = true;
      addTearDown(() => desktopLayout = false);
      for (final (height, want) in [
        (980.0, 980.0),
        (1200.0, 1200.0),
        (1400.0, 1200.0),
      ]) {
        late double got;
        await t.pumpWidget(
          MediaQuery(
            data: MediaQueryData(size: Size(1920, height)),
            child: Builder(
              builder: (context) {
                got = artSide(context);
                return const SizedBox();
              },
            ),
          ),
        );
        expect(got, want, reason: 'window $height tall');
      }
    },
  );

  test('the layout setting overrides auto', () {
    expect(decideLayout(LayoutChoice.tv), isFalse);
    expect(decideLayout(LayoutChoice.desktop), isTrue);
  });

  testWidgets('right-click opens the menu at the pointer, without header', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final jf = Jellyfin('http://127.0.0.1:1', deviceId: 'd', token: 't');
    final film = MediaItem({'Id': 'f1', 'Type': 'Movie', 'Name': 'Reef'});
    await t.pumpWidget(
      _app(
        Center(
          child: ItemMenu(
            jellyfin: jf,
            item: film,
            child: HonuFocusable(
              onSelect: () {},
              builder: (_, _) => const Text('tile'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('tile'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('Mark as watched'), findsOneWidget);
    expect(find.text('Reef'), findsNothing, reason: 'no header when compact');
    // Next to the pointer, not the side sheet's full height.
    final menu = t.getRect(find.text('Play'));
    final tile = t.getCenter(find.text('tile'));
    expect((menu.left - tile.dx).abs(), lessThan(100));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Play'), findsNothing);
  });

  testWidgets('Volume: left and right step by 5, down leaves', (t) async {
    appVolume.value = 0.5;
    var left = 0;
    await t.pumpWidget(
      _app(SizedBox(width: 600, child: PodVolumePanel(onDown: () => left++))),
    );
    await t.pump();
    expect(find.text('50'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    expect(appVolume.value, 0.55);
    expect(find.text('55'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    expect(appVolume.value, 0.45);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(left, 1);
    appVolume.value = 1;
  });

  testWidgets("app shortcut keys type in the search field, not act", (t) async {
    final text = TextEditingController();
    final node = FocusNode();
    addTearDown(text.dispose);
    addTearDown(node.dispose);
    var menus = 0;
    await t.pumpWidget(
      _app(
        Shortcuts(
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.keyM): MenuIntent(),
          },
          child: Actions(
            actions: {
              MenuIntent: CallbackAction<MenuIntent>(onInvoke: (_) => menus++),
            },
            child: Center(
              child: HonuSearchField(controller: text, focusNode: node),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Search'), findsOneWidget);
    // At rest, as much room after the word as before the icon.
    final bar = t.getRect(find.byType(HonuSearchField));
    expect(
      bar.right - t.getRect(find.text('Search')).right,
      moreOrLessEquals(
        t.getRect(find.byType(HonuIcon)).left - bar.left,
        epsilon: 1,
      ),
    );
    await t.tap(find.byType(HonuSearchField));
    await t.pumpAndSettle();
    expect(node.hasFocus, isTrue);
    expect(t.getSize(find.byType(HonuSearchField)).width, 236);
    await t.sendKeyEvent(LogicalKeyboardKey.keyM);
    expect(menus, 0);
    await t.enterText(find.byType(EditableText), 'low');
    await t.pump();
    expect(text.text, 'low');
    expect(find.text('Search'), findsNothing, reason: 'the hint goes');
  });

  testWidgets('the on-screen keyboard also takes real key presses', (t) async {
    var typed = '';
    var actions = 0;
    await t.pumpWidget(
      _app(
        HonuKeyboard(
          autofocus: true,
          onKey: (k) => typed += k,
          onDelete: () => typed = typed.substring(0, typed.length - 1),
          onClear: () => typed = '',
          action: 'Search',
          onAction: () => actions++,
        ),
      ),
    );
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.keyL, character: 'l');
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.keyO, character: 'o');
    await t.sendKeyEvent(LogicalKeyboardKey.space, character: ' ');
    await t.sendKeyEvent(LogicalKeyboardKey.keyW, character: 'w');
    expect(typed, 'lo w', reason: 'Space types, not presses the key');
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(typed, 'lo ');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(actions, 1);
  });
}
