// A tile's menu: watched and favourite flip at once, stay in sync, and
// flip back if the server says no.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/playback/item_menu.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('mark as watched flips in place and syncs', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final asked = <String>[];
    var refuse = false;
    final server = (await t.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        asked.add('${req.method} ${req.uri.path}');
        if (refuse) req.response.statusCode = 500;
        req.response.write('{}');
        await req.response.close();
      });
      return server;
    }))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final film = MediaItem({'Id': 'f1', 'Type': 'Movie', 'Name': 'Reef'});
    var changed = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Shortcuts(
            shortcuts: const {
              SingleActivator(LogicalKeyboardKey.keyM): MenuIntent(),
            },
            child: ItemMenu(
              jellyfin: jf,
              item: film,
              onChanged: () => changed++,
              child: const Focus(autofocus: true, child: Text('tile')),
            ),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.keyM);
    await settle();
    expect(find.textContaining('Download'), findsNothing, reason: 'the TV');
    await t.tap(find.text('Mark as watched'));
    await t.pump();
    expect(find.text('Mark as unwatched'), findsOneWidget, reason: 'at once');
    expect(film.played, isTrue);
    await settle();
    expect(asked, contains('POST /UserPlayedItems/f1'));
    expect(changed, 1, reason: 'the page behind refreshes');

    // The server refuses: it flips back.
    refuse = true;
    await t.tap(find.text('Add to favourites'));
    await t.pump();
    expect(find.text('Remove from favourites'), findsOneWidget);
    await settle();
    expect(find.text('Add to favourites'), findsOneWidget);
    expect(film.isFavorite, isFalse);

    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.runAsync(server.close);
  });
}
