// Friends' faces under a poster: one opens their profile, several a tray.
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/social/social.dart';
import 'package:honu/phone/phone_friend.dart';
import 'package:honu/phone/phone_sort_sheet.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => phoneLayout = desktopLayout = true);
  tearDown(() => phoneLayout = desktopLayout = false);
  Future<void> pump(WidgetTester t, List<String> ids) async {
    final jf = Jellyfin(
      'http://127.0.0.1:1',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    Social.current = Social(jf)
      ..available = true
      ..friends = [
        Friend({'Id': 'a', 'Name': 'Mika'}),
        Friend({'Id': 'b', 'Name': 'Robin'}),
      ];
    addTearDown(() => Social.current = null);
    addTearDown(jf.close);
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 110,
              height: 44,
              child: PhoneWatchedBy(
                jellyfin: jf,
                item: MediaItem({'Id': 'm', 'Type': 'Movie', 'Name': 'Ran'}),
                ids: ids,
              ),
            ),
          ),
        ),
      ),
    );
  }

  String opened(WidgetTester t) =>
      t.widget<PhoneFriend>(find.byType(PhoneFriend)).friendId;

  testWidgets('one friend: straight to their profile', (t) async {
    await pump(t, ['b']);
    // The bottom corner, away from the small faces, counts too.
    await t.tapAt(
      t.getBottomRight(find.byType(PhoneWatchedBy)) - const Offset(2, 2),
    );
    await t.pumpAndSettle();
    expect(find.byType(PhoneSheet), findsNothing);
    expect(opened(t), 'b');
  });

  testWidgets('several: a tray of them, then the chosen one', (t) async {
    await pump(t, ['a', 'b']);
    expect(
      t.getSemantics(find.bySemanticsLabel('Watched by Mika, Robin')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    await t.tap(find.byType(PhoneWatchedBy));
    await t.pumpAndSettle();
    expect(find.byType(PhoneFriend), findsNothing);
    expect(find.text('Mika'), findsOneWidget);
    await t.tap(find.text('Robin'));
    await t.pumpAndSettle();
    expect(find.byType(PhoneSheet), findsNothing);
    expect(opened(t), 'b');
  });
}
