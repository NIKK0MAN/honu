import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/features/downloads/download_parts.dart';
import 'package:flutter/rendering.dart';
import 'package:honu/core/input/gamepad_navigator.dart';
import 'package:honu/ui/controls.dart';
import 'package:honu/ui/nav.dart';
import 'package:honu/ui/pod.dart';
import 'package:honu/ui/sheet.dart';
import 'package:honu/ui/theme.dart';
import 'package:honu/ui/tokens.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child) => MaterialApp(
  theme: honuTheme(),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('the saved mark\'s arrow reads on a light row and a dark page', (
    t,
  ) async {
    Future<double> arrow(Color mark) async {
      final key = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          theme: honuTheme(),
          home: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox.square(
                dimension: 100,
                child: DownloadMark(progress: 1, color: mark),
              ),
            ),
          ),
        ),
      );
      final px = (await t.runAsync(() async {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        return (await (await box.toImage()).toByteData())!;
      }))!;
      final i = (50 * 100 + 50) * 4;
      return Color.fromARGB(
        255,
        px.getUint8(i),
        px.getUint8(i + 1),
        px.getUint8(i + 2),
      ).computeLuminance();
    }

    final c = honuTheme().extension<HonuColors>()!;
    expect(await arrow(c.focusOn), greaterThan(0.8));
    expect(await arrow(c.accentSage), lessThan(0.05));
  });

  test('pod time format', () {
    expect(formatTime(const Duration(minutes: 21, seconds: 12)), '21:12');
    expect(
      formatTime(const Duration(hours: 2, minutes: 5, seconds: 9)),
      '2:05:09',
    );
  });

  testWidgets('video pod is 660×150 and its controls have spoken names', (
    t,
  ) async {
    var toggled = 0;
    await t.pumpWidget(
      _app(
        HonuVideoPod(
          playing: true,
          position: Duration.zero,
          duration: const Duration(minutes: 1),
          onPlayPause: () => toggled++,
          onRewind: () {},
          onForward: () {},
          onSettings: () {},
        ),
      ),
    );
    expect(t.getSize(find.byType(HonuPod)), const Size(660, 150));
    for (final name in [
      'Pause',
      'Rewind 10 seconds',
      'Forward 10 seconds',
      'Settings',
    ]) {
      expect(find.bySemanticsLabel(name), findsOneWidget, reason: name);
    }
    await t.sendKeyEvent(LogicalKeyboardKey.enter); // play/pause has focus
    expect(toggled, 1);
  });

  testWidgets('keyboard types, deletes and clears', (t) async {
    var text = '';
    await t.pumpWidget(
      _app(
        HonuKeyboard(
          symbols: true,
          onKey: (k) => text += k,
          onDelete: () => text = text.substring(0, text.length - 1),
          onClear: () => text = '',
        ),
      ),
    );
    await t.tap(find.text('h'));
    await t.tap(find.text('i'));
    await t.tap(find.text('@'));
    expect(text, 'hi@');
    await t.tap(find.bySemanticsLabel('Delete'));
    expect(text, 'hi');
    await t.tap(find.text('CLEAR'));
    expect(text, '');
  });

  testWidgets('sheet opens, Esc closes it, focus returns to the opener', (
    t,
  ) async {
    await t.pumpWidget(
      _app(
        Builder(
          builder: (context) => HonuButton(
            label: 'Sort',
            autofocus: true,
            onPressed: () => showHonuSheet<void>(
              context,
              HonuSheetRow(label: 'Title', autofocus: true, onSelect: () {}),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.text('Title'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Title'), findsNothing);
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(focused.findAncestorWidgetOfExactType<HonuButton>(), isNotNull);
  });

  testWidgets('the status badge is the plastic it sits on: no picture or '
      'ring under it; and stays small on a big picture', (t) async {
    const ground = Color(0xFF204060);
    final key = GlobalKey();
    Future<List<int>> beside(bool onPlastic) async {
      await t.pumpWidget(
        _app(
          Center(
            child: RepaintBoundary(
              key: key,
              child: ColoredBox(
                color: ground,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: HonuAvatar(
                    name: 'Mika',
                    status: HonuStatus.away,
                    diameter: 112,
                    focused: true,
                    onPlastic: onPlastic,
                    image: const ColoredBox(color: Color(0xFFFF0000)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final badge = t.widget<Positioned>(
        find
            .descendant(
              of: find.byType(HonuAvatar),
              matching: find.byType(Positioned),
            )
            .last,
      );
      expect(badge.width, inInclusiveRange(21, 32));
      // Inside the badge, left of its moon: on the picture otherwise.
      final x = (132 - badge.right! - badge.width! + 3).round();
      final y = (132 - badge.bottom! - badge.height! / 2).round();
      return (await t.runAsync(() async {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await box.toImage();
        final data = (await image.toByteData())!;
        final at = (y * image.width + x) * 4;
        return [for (var i = 0; i < 3; i++) data.getUint8(at + i)];
      }))!;
    }

    expect(await beside(true), [0x20, 0x40, 0x60]);
    final own = await beside(false);
    expect(own[0], lessThan(own[2]), reason: 'no red picture through it');
    expect(own, isNot([0x20, 0x40, 0x60]), reason: 'plastic of its own');
  });

  testWidgets('avatar announces name and status', (t) async {
    await t.pumpWidget(
      _app(
        const HonuAvatar(
          name: 'Mika',
          status: HonuStatus.away,
          image: ColoredBox(color: Color(0xFF887766)),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Mika, away'), findsOneWidget);
  });

  test(
    'held stick is reported until it returns to centre (hold-to-repeat)',
    () {
      final n = GamepadNavigator();
      n.handle(pad: 'js0', key: '0', value: 30000, analog: true);
      expect(n.isHeld('js0', '0'), isTrue);
      n.handle(pad: 'js0', key: '0', value: 100, analog: true);
      expect(n.isHeld('js0', '0'), isFalse);
    },
  );

  testWidgets('avatar stack puts the first avatar on top', (t) async {
    HonuAvatar a(String n) => HonuAvatar(
      name: n,
      status: HonuStatus.away,
      image: const ColoredBox(color: Color(0xFF887766)),
    );
    await t.pumpWidget(_app(HonuAvatarStack(avatars: [a('Mika'), a('Jo')])));
    final order = t
        .widgetList<HonuAvatar>(find.byType(HonuAvatar))
        .map((w) => w.name)
        .toList();
    // Stack children paint in order: the last painted (Mika) is on top.
    expect(order, ['Jo', 'Mika']);
    expect(t.getSize(find.byType(HonuAvatarStack)).width, 52 + 38);
  });

  testWidgets('sheet text has the theme\'s colour and no underline', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: HonuButton(
              label: 'Open',
              onPressed: () => showHonuSheet<void>(
                context,
                const HonuSheetHeader(title: 'Sort and filter'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    final text = t.widget<Text>(find.text('Sort and filter'));
    final style = DefaultTextStyle.of(t.element(find.text('Sort and filter')))
        .style
        .merge(text.style);
    expect(style.decoration, isNot(TextDecoration.underline));
    expect(style.color, HonuColors.dark.textPrimary);
  });

  testWidgets('an off toggle stays visible inside a focused settings row', (
    t,
  ) async {
    await t.pumpWidget(
      _app(
        SizedBox(
          width: 1000,
          child: HonuSettingsRow(
            label: 'Hardware decoding',
            autofocus: true,
            onSelect: () {},
            trailing: HonuToggle(
              value: false,
              semanticLabel: 'x',
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final track = t.widget<PlasticSwitch>(find.byType(PlasticSwitch)).track;
    // The row is filled with focusFill; the track must not be (near) the same.
    expect(track, isNot(HonuColors.dark.focusFill));
    expect(track, isNot(HonuColors.dark.surfaceGlassStrong));
  });

  testWidgets('keyboard: Shift, &123 and #+= reach every character', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var text = '';
    var searched = false;
    await t.pumpWidget(
      _app(
        HonuKeyboard(
          onKey: (k) => text += k,
          onDelete: () {},
          onClear: () {},
          action: 'Search',
          onAction: () => searched = true,
        ),
      ),
    );
    expect(HonuKeyboard.numbers, hasLength(28), reason: 'a full 7×4 grid');
    expect(HonuKeyboard.more, hasLength(28));
    // Every printable ASCII character is somewhere.
    final all = {
      ...'abcdefghijklmnopqrstuvwxyz'.split(''),
      ...HonuKeyboard.numbers,
      ...HonuKeyboard.more,
      '-',
      ' ',
    };
    for (var ch = 33; ch < 127; ch++) {
      final c = String.fromCharCode(ch).toLowerCase();
      expect(all, contains(c), reason: String.fromCharCode(ch));
    }
    await t.tap(find.text('⇧'));
    await t.pump();
    await t.tap(find.text('P'));
    await t.tap(find.text('⇧'));
    await t.pump();
    await t.tap(find.text('w'));
    await t.tap(find.text('&123'));
    await t.pump();
    await t.tap(find.text('!'));
    await t.tap(find.text('#+='));
    await t.pump();
    await t.tap(find.text('~'));
    await t.tap(find.text('123'));
    await t.pump();
    await t.tap(find.text('ABC'));
    await t.pump();
    await t.tap(find.text('SEARCH'));
    expect(text, 'Pw!~');
    expect(searched, isTrue);
  });
}
