import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/phone/phone_downloads.dart';
import 'package:honu/phone/phone_shell.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('offline, what is not downloaded is dimmed and says why', (
    t,
  ) async {
    final jf = Jellyfin('http://127.0.0.1:1', deviceId: 'd', token: 't');
    var opened = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: OfflineDim(
            jellyfin: jf,
            item: MediaItem({'Id': 'nope', 'Name': 'Kiln'}),
            child: GestureDetector(
              onTap: () => opened++,
              child: const Text('Kiln'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Kiln'));
    expect(opened, 1); // online: opens

    jf.reachable.value = false;
    await t.pump();
    await t.tap(find.text('Kiln'));
    await t.pump();
    expect(opened, 1);
    expect(find.text('Not downloaded. Connect to open it.'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(find.text('Not downloaded. Connect to open it.'), findsNothing);
  });

  testWidgets('offline, the Offline pill takes the buttons\' place', (t) async {
    final jf = Jellyfin('http://127.0.0.1:1', deviceId: 'd', token: 't');
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: PhoneSectionTop(
            jellyfin: jf,
            title: const Text('Movies'),
            child: const Text('Search bar'),
          ),
        ),
      ),
    );
    expect(find.text('Search bar'), findsOneWidget);
    expect(find.text('Offline'), findsNothing);

    jf.reachable.value = false;
    await t.pump();
    expect(find.text('Search bar'), findsNothing);
    expect(find.text('Movies'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
  });
}
