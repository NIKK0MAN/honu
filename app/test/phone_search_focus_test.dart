import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/phone/phone_search.dart';
import 'package:honu/phone/phone_shell.dart'
    show PhoneExploreButton, PhoneFilterButton;
import 'package:honu/phone/phone_ui.dart' show PhoneSearchBar, phoneControl;
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => phoneLayout = desktopLayout = true);
  tearDown(() => phoneLayout = desktopLayout = false);
  for (final music in [false, true]) {
    testWidgets('search: open and focused at once (music: $music)', (t) async {
      final jf = Jellyfin(
        'http://127.0.0.1:9',
        deviceId: 'd',
        token: 't',
        userId: 'u',
      );
      addTearDown(jf.close);
      await t.pumpWidget(
        MaterialApp(
          theme: honuTheme(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => openPhoneSearch(context, jf, music: music),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      // Open and focused from its first frames.
      await t.pump();
      await t.pump();
      final field = t.widget<TextField>(find.byType(TextField));
      expect(field.focusNode?.hasFocus, isTrue);
      await t.pumpAndSettle();
    });
  }

  testWidgets('a page\'s search button: focused as it grows, then closes', (
    t,
  ) async {
    final text = TextEditingController();
    addTearDown(text.dispose);
    var open = false;
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => PhoneSearchBar(
              controller: text,
              open: open,
              onOpen: () => set(() => open = true),
              onClose: () => set(() => open = false),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(TextField), findsNothing);
    await t.tap(find.bySemanticsLabel('Search'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 16));
    // The keyboard is up before the bar has grown, and stays once it has.
    expect(t.testTextInput.isVisible, isTrue);
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isTrue);
    t.testTextInput.enterText('dune');
    await t.pump();
    expect(text.text, 'dune');
    await t.tap(find.bySemanticsLabel('Close search'));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(t.testTextInput.isVisible, isFalse);
  });

  testWidgets('Sort, Explore and search in one pill: each its own tap, and '
      'only search once it is open', (t) async {
    final text = TextEditingController();
    addTearDown(text.dispose);
    final tapped = <String>[];
    var open = false;
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => PhoneSearchBar(
              controller: text,
              open: open,
              onOpen: () => set(() => open = true),
              onClose: () => set(() => open = false),
              tools: [
                PhoneFilterButton(on: 1, onPressed: () => tapped.add('sort')),
                PhoneExploreButton(onPressed: () => tapped.add('explore')),
              ],
            ),
          ),
        ),
      ),
    );
    await t.tap(find.bySemanticsLabel('Sort and filter, 1 on'));
    await t.tap(find.bySemanticsLabel('Explore'));
    expect(tapped, ['sort', 'explore']);
    expect(open, isFalse);
    expect(
      t.getCenter(find.bySemanticsLabel('Search')).dx -
          t.getCenter(find.bySemanticsLabel('Explore')).dx,
      phoneControl,
    );
    await t.tap(find.bySemanticsLabel('Search'));
    await t.pumpAndSettle();
    expect(find.byType(PhoneExploreButton), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Close search'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Explore'));
    expect(tapped, ['sort', 'explore', 'explore']);
  });
}
