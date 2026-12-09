// The Books tab: a shelf of spines, the focused book opening out with its
// author and series, shelves per author, and the book's page.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/books/books_view.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

Map<String, Object?> _book(int i, String author, [String? series]) => {
  'Id': 'b$i',
  'Type': 'Book',
  'Name': 'Book $i',
  'Path': '/books/b$i.epub',
  'ProductionYear': 2010 + i,
  'Overview': 'About book $i.',
  'People': [
    {'Name': author, 'Type': 'Author'},
  ],
  if (i < 3) 'ImageTags': {'Primary': 'c$i'},
  'SeriesName': ?series,
  if (series != null) 'IndexNumber': i,
};

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('books: shelf, focused book, by author, details', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = (await t.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final reply = req.uri.path == '/Items'
            ? {
                'TotalRecordCount': 3,
                'Items': [
                  _book(1, 'Ines Okoro', 'Riverlands'),
                  _book(2, 'Ines Okoro', 'Riverlands'),
                  _book(3, 'Sam Vale'),
                ],
              }
            // The book in full, as the page reloads it.
            : req.uri.path == '/Items/b3'
            ? _book(3, 'Sam Vale')
            : <String, Object?>{};
        req.response.write(jsonEncode(reply));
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
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Scaffold(
          body: BooksView(
            jellyfin: jf,
            library: (id: 'bk', name: 'Books', collectionType: 'books'),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    await settle();
    expect(find.text('3 BOOKS'), findsOneWidget);
    expect(find.text('Book 1'), findsOneWidget, reason: 'on its spine');

    // Focused, a book opens out; its author and series show below.
    Focus.of(t.element(find.text('Book 1'))).requestFocus();
    await settle();
    expect(find.text('INES OKORO · RIVERLANDS #1'), findsOneWidget);

    // The view pill acts like a nav bar: Up from a book lands on the chosen
    // view (All); Down goes back to the book you were on.
    Focus.of(t.element(find.text('Book 2'))).requestFocus();
    await settle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await settle();
    expect(
      FocusManager.instance.primaryFocus,
      Focus.of(t.element(find.text('All'))),
    );
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<HonuFocusable>()
          ?.semanticLabel,
      'Book 2',
    );

    // With the mouse, sweeping back and forth across the books faster
    // than a cover fades never breaks the shelf.
    pointerInUse.value = true;
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(5, 5));
    for (var round = 0; round < 4; round++) {
      for (final name in ['Book 1', 'Book 2', 'Book 1', 'Book 3']) {
        await mouse.moveTo(t.getCenter(find.text(name).first));
        await t.pump(const Duration(milliseconds: 40));
      }
    }
    expect(t.takeException(), isNull);
    await mouse.moveTo(const Offset(5, 5));
    await settle();
    await mouse.removePointer();
    pointerInUse.value = false;

    // A shelf per author.
    Focus.of(t.element(find.text('By author'))).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle();
    expect(find.text('INES OKORO'), findsOneWidget);
    expect(find.text('SAM VALE'), findsOneWidget);

    // From any book on a shelf, Down and Up move between shelves (even when
    // the next shelf has nothing straight below).
    String? focused() => FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<HonuFocusable>()
        ?.semanticLabel;
    Focus.of(t.element(find.text('Book 1'))).requestFocus();
    await settle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle();
    expect(focused(), 'Book 2');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle();
    expect(focused(), 'Book 3');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await settle();
    expect(focused(), 'Book 2', reason: 'back to the book you were on');

    // A opens the book's page: title, author, series.
    Focus.of(t.element(find.text('Book 3').first)).requestFocus();
    await settle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle();
    expect(find.text('Sam Vale'), findsOneWidget);
    expect(find.text('About book 3.'), findsOneWidget);
    expect(find.text('EPUB  ·  2013'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    // Run past the cover downloads' idle timer.
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await t.pump(const Duration(seconds: 20));
    jf.close();
    await t.runAsync(server.close);
  });
}
