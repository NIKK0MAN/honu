// The Movies grid scrolls down row by row and stays there.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/library/library_view.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('movies grid: down moves a row and stays', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = (await t.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final start = int.parse(req.uri.queryParameters['startIndex'] ?? '0');
        req.response.write(
          jsonEncode({
            'TotalRecordCount': 120,
            'Items': [
              if (req.uri.path == '/Items' && start < 120)
                for (var i = start; i < start + 60; i++)
                  {'Id': 'f$i', 'Type': 'Movie', 'Name': 'Film $i'},
            ],
          }),
        );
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
    final scroll = ScrollController();
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: LibraryView(
            jellyfin: jf,
            library: (id: 'm', name: 'Movies', collectionType: 'movies'),
            onOpen: (_) {},
            onHome: () {},
            serverName: 'S',
            scroll: scroll,
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    await settle();
    Focus.of(t.element(find.text('Film 0'))).requestFocus();
    await settle();
    expect(scroll.offset, 0, reason: 'first row: the page stays');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle();
    final second = scroll.offset;
    expect(second, greaterThan(100));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle();
    expect(scroll.offset, greaterThan(second + 300), reason: 'third row');
    await settle();
    expect(scroll.offset, greaterThan(second + 300), reason: 'stays');

    await t.pumpWidget(const SizedBox());
    jf.close();
    await t.runAsync(server.close);
  });
}
