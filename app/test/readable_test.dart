// Job 9: long text opens in full, a phone's search field stays put.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/phone/phone_details.dart';
import 'package:honu/phone/phone_home.dart';
import 'package:honu/phone/phone_library.dart';
import 'package:honu/phone/phone_music.dart';
import 'package:honu/phone/phone_ui.dart';
import 'package:honu/ui/long_text.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('a long description opens in full; a short one takes no focus', (
    t,
  ) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    Future<void> show(String text) => t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Column(
            children: [
              SizedBox(
                width: 600,
                child: LongText(text, focusNode: node, lines: 3),
              ),
            ],
          ),
        ),
      ),
    );
    await show('Born in Lisbon. ' * 40);
    ScrollPosition at() =>
        t.state<ScrollableState>(find.byType(Scrollable).first).position;
    node.requestFocus();
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(at().pixels, greaterThan(0));

    await show('Born in Lisbon.');
    await t.pumpAndSettle();
    expect(node.hasFocus, isFalse);
  });

  testWidgets('phone: the search field stays while its results scroll', (
    t,
  ) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = (await t.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    server.listen((req) async {
      req.response.write(
        jsonEncode({
          'Items': [
            for (var i = 0; i < 60; i++)
              {'Id': '$i', 'Name': 'Film $i', 'Type': 'Movie'},
          ],
          'TotalRecordCount': 60,
        }),
      );
      await req.response.close();
    });
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    Future<void> settle() async {
      for (var i = 0; i < 15; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: PhoneLibraryPage(
            jellyfin: jf,
            library: (id: 'l', name: 'Movies', collectionType: 'movies'),
            title: 'Movies',
          ),
        ),
      ),
    );
    await settle();
    await t.tap(find.bySemanticsLabel('Search'));
    await settle();
    expect(t.testTextInput.isVisible, isTrue, reason: 'still typing, pinned');
    final before = t.getTopLeft(find.byType(TextField));
    await t.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await settle();
    expect(t.getTopLeft(find.byType(TextField)), before);
    expect(find.text('Film 0').hitTestable(), findsNothing);
    expect(t.testTextInput.isVisible, isFalse, reason: 'scrolling closes it');

    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });

  testWidgets('phone: a two-line title fits its row', (t) async {
    for (final (family, file) in [
      ('DM Sans', 'DMSans-Variable'),
      ('DM Mono', 'DMMono-Regular'),
    ]) {
      final font = FontLoader(family)
        ..addFont(rootBundle.load('assets/fonts/$file.ttf'));
      await t.runAsync(font.load);
    }
    final jf = Jellyfin(
      'http://127.0.0.1:1',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final item = MediaItem({
      'Id': 'a',
      'Name': 'A very long name that needs two whole lines',
      'Type': 'MusicAlbum',
      'AlbumArtist': 'Somebody',
    });
    Widget tile(double height, Widget child) =>
        SizedBox(height: height + phoneTitleLine, child: child);
    Widget music({required bool round}) => PhoneMusicTile(
      jellyfin: jf,
      item: item,
      width: 110,
      round: round,
      onTap: () {},
    );
    // The heights the pages give them; too little fails as an overflow.
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              tile(110 + 30, music(round: true)),
              tile(110 + 50, music(round: false)),
              tile(222, PhonePoster(jellyfin: jf, item: item, under: '2024')),
            ],
          ),
        ),
      ),
    );
    expect(t.getSize(find.text(item.name).first).height, greaterThan(30));

    // Home's albums name their artist; the cast say who they play.
    const role = 'Somebody with a very long name / Somebody else';
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Builder(
                builder: (context) => SizedBox(
                  height: PhoneHomePoster.albumHeight(context),
                  child: PhoneHomePoster(
                    jellyfin: jf,
                    item: item,
                    square: true,
                  ),
                ),
              ),
              Builder(
                builder: (context) => SizedBox(
                  height: PhoneHomePoster.bookHeight(context),
                  child: PhoneHomePoster(
                    jellyfin: jf,
                    item: MediaItem({
                      'Id': 'b',
                      'Type': 'Book',
                      'Name': 'A book with a title long enough for two lines',
                      'People': [
                        {'Type': 'Author', 'Name': 'Wren Hale'},
                      ],
                    }),
                  ),
                ),
              ),
              Builder(
                builder: (context) => SizedBox(
                  height: PhoneCastTile.height(context),
                  child: PhoneCastTile(
                    jellyfin: jf,
                    person: (
                      id: 'p',
                      name: item.name,
                      role: role,
                      imageTag: null,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Somebody'), findsOneWidget);
    expect(find.text('Wren Hale'), findsOneWidget);
    expect(t.getSize(find.text(role)).height, greaterThan(28));
    jf.close();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
