// The reader: the book downloads and opens as two pages side by side; a
// long paragraph carries on across pages; Right turns the page, the bumpers
// go chapter to chapter, and the place is remembered.
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/layout_mode.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/playback/keep_awake.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/core/session/settings.dart';
import 'package:honu/features/books/book_files.dart';
import 'package:honu/features/books/reader_page.dart';
import 'package:honu/features/onboarding/services.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

class _NoVault implements TokenVault {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String token) async {}
  @override
  Future<void> delete(String key) async {}
}

/// [long]: a chapter more, of this many paragraphs.
List<int> _epub([int long = 0]) {
  final a = Archive();
  void add(String name, String body) =>
      a.add(ArchiveFile.bytes(name, utf8.encode(body)));
  add('mimetype', 'application/epub+zip');
  add(
    'META-INF/container.xml',
    '<container><rootfiles><rootfile full-path="OEBPS/content.opf"/>'
        '</rootfiles></container>',
  );
  add('OEBPS/content.opf', '''
<package><manifest>
  <item id="cover" href="cover.xhtml" media-type="application/xhtml+xml"/>
  <item id="c1" href="text/one.xhtml" media-type="application/xhtml+xml"/>
  <item id="c2" href="text/two.xhtml" media-type="application/xhtml+xml"/>
  <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
</manifest><spine><itemref idref="cover"/><itemref idref="c1"/>
<itemref idref="c2"/></spine></package>''');
  add('OEBPS/toc.ncx', '''
<ncx><navMap>
  <navPoint><navLabel><text>The Low Bridge</text></navLabel>
    <content src="text/one.xhtml#start"/></navPoint>
</navMap></ncx>''');
  add('OEBPS/cover.xhtml', '<html><body><img src="c.jpg"/></body></html>');
  add(
    'OEBPS/text/one.xhtml',
    '<html><body><h2>Chapter 3</h2><p>The river was <i>lower</i>.</p>'
        '<div><span>Seven</span> <span>arches.</span></div>'
        '<p>${List.filled(400, 'June counted the arches again.').join(' ')}</p>'
        '</body></html>',
  );
  add(
    'OEBPS/text/two.xhtml',
    '<html><body><h1>Salt</h1><p>Second.</p>'
        '${'<p>${'The tide went out over the flats. ' * 12}</p>' * long}'
        '</body></html>',
  );
  return ZipEncoder().encode(a);
}

void main() {
  setUpAll(() => HttpOverrides.global = null);
  tearDown(() => phoneLayout = phoneWindow = false);

  testWidgets('reader: opens, turns into the next chapter, remembers', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    bookHome = dir.path;
    final server = (await t.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        if (req.uri.path == '/Items/b1/Download') {
          req.response.add(_epub());
        } else {
          req.response.write('{}');
        }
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
    final settings = HonuSettings(dir);
    await t.pumpWidget(
      HonuServices(
        store: ProfileStore(dir, _NoVault()),
        settings: settings,
        homeBuilder: (_) => const SizedBox(),
        // As in the app: settings changes rebuild everything below.
        child: ListenableBuilder(
          listenable: settings,
          builder: (_, _) => MaterialApp(
            theme: honuTheme(),
            home: ReaderPage(
              jellyfin: jf,
              book: MediaItem({
                'Id': 'b1',
                'Type': 'Book',
                'Name': 'Paper Rivers',
                'Path': '/b/paper.epub',
              }),
            ),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 40; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    // Slower to open on a busy computer.
    for (var i = 0; i < 10 && find.text('1').evaluate().isEmpty; i++) {
      await settle();
    }
    // Two pages: the chapter opens on the left, the long paragraph carries
    // on over the right (and beyond).
    expect(find.text('The Low Bridge'), findsOneWidget);
    expect(find.text('The river was lower.'), findsOneWidget);
    final long = find.textContaining('June counted');
    expect(long, findsNWidgets(2), reason: 'split across both pages');
    expect(find.text('1'), findsOneWidget, reason: 'page numbers');
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsNothing);
    expect(find.textContaining('%'), findsOneWidget, reason: 'pod: just %');

    // Right turns the page: the next spread fades in, in place.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('3'), findsOneWidget);
    expect(find.text('1'), findsOneWidget, reason: 'old spread fading out');
    await settle();
    expect(find.text('3'), findsOneWidget);
    expect(find.text('1'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await settle();
    expect(find.text('1'), findsOneWidget);

    // Resizing over and over doesn't creep back through the chapter.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle();
    expect(find.text('3'), findsOneWidget);
    for (final width in [420.0, 1920.0, 500.0, 1920.0]) {
      phoneLayout = phoneWindow = width < 1000;
      t.view.physicalSize = Size(width, width < 1000 ? 700 + width / 10 : 1080);
      t.binding.reassembleApplication();
      await settle();
    }
    expect(find.text('3'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await settle();

    // The bumpers go to the next chapter's first page, and back.
    Actions.invoke(
      FocusManager.instance.primaryFocus!.context!,
      const TabIntent(1),
    );
    await settle();
    expect(find.text('Salt'), findsWidgets);
    expect(find.text('Second.'), findsOneWidget);
    Actions.invoke(
      FocusManager.instance.primaryFocus!.context!,
      const TabIntent(-1),
    );
    await settle();
    expect(find.text('The Low Bridge'), findsOneWidget);
    Actions.invoke(
      FocusManager.instance.primaryFocus!.context!,
      const TabIntent(1),
    );
    await settle();
    expect(find.text('Second.'), findsOneWidget);

    // The window going phone-sized and back keeps your place.
    for (final narrow in [true, false]) {
      phoneLayout = phoneWindow = narrow;
      t.view.physicalSize = narrow
          ? const Size(420, 860)
          : const Size(1920, 1080);
      t.binding.reassembleApplication();
      await settle();
      expect(find.text('Second.'), findsOneWidget);
    }

    // Triangle (P) goes into the pod; along it to Aa; the text settings
    // are a short list, each opening its own choices.
    Actions.invoke(
      FocusManager.instance.primaryFocus!.context!,
      const PodIntent(),
    );
    await t.pump();
    for (var i = 0; i < 3; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
    }
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle();
    expect(find.text('Text size'), findsOneWidget);
    expect(find.text('Line spacing'), findsOneWidget);
    expect(find.text('Page'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.enter); // into Text size
    await settle();
    expect(find.text('160%'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // 100% → 120%
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle();
    expect(settings.readerScale, closeTo(1.2, 0.001));
    expect(
      find.text('Line spacing'),
      findsOneWidget,
      reason: 'back to the list',
    );
    await t.binding.handlePopRoute(); // B closes it
    await settle();
    expect(find.text('Line spacing'), findsNothing);

    // Leaving the reader while the app lives on (saving the place must not
    // rebuild the app mid-teardown).
    t
        .state<NavigatorState>(find.byType(Navigator))
        .pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const SizedBox()),
        );
    await settle();
    expect(t.takeException(), isNull);
    expect(settings.bookPlace('b1')?.chapter, 1, reason: 'place remembered');
    jf.close();
    await t.runAsync(server.close);
  });

  testWidgets('a long book: laid out between frames, your place kept, the '
      'screen on for ten minutes', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    bookHome = dir.path;
    final server = (await t.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        if (req.uri.path == '/Items/b1/Download') {
          req.response.add(_epub(1500));
        } else {
          req.response.write('{}');
        }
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
    final settings = HonuSettings(dir)..setBookPlace('b1', 1, 0.5, 0.5);
    await t.pumpWidget(
      HonuServices(
        store: ProfileStore(dir, _NoVault()),
        settings: settings,
        homeBuilder: (_) => const SizedBox(),
        child: ListenableBuilder(
          listenable: settings,
          builder: (_, _) => MaterialApp(
            theme: honuTheme(),
            home: ReaderPage(
              jellyfin: jf,
              book: MediaItem({
                'Id': 'b1',
                'Type': 'Book',
                'Name': 'Paper Rivers',
                'Path': '/b/paper.epub',
              }),
            ),
          ),
        ),
      ),
    );
    // The left page's number.
    final pages = find.textContaining(RegExp(r'^\d+$'));
    for (var i = 0; i < 100 && pages.evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(pages, findsWidgets);
    expect(awake, isTrue);
    double at() => settings.bookPlace('b1')!.at;
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(const Duration(seconds: 1));
    final before = at();
    expect(before, closeTo(0.5, 0.05));

    // Bigger text: the old pages show until the new ones are ready.
    final was = (t.widget(pages.first) as Text).data;
    settings.readerScale = 1.4;
    await t.pump();
    expect((t.widget(pages.first) as Text).data, was);
    for (var i = 0; i < 200; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    expect((t.widget(pages.first) as Text).data, isNot(was));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(const Duration(seconds: 1));
    expect(at(), closeTo(before, 0.05));

    await t.pump(const Duration(minutes: 11));
    expect(awake, isFalse, reason: 'fallen asleep');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(awake, isTrue);
    await t.pumpWidget(const SizedBox());
    await t.pump();
    expect(awake, isFalse);
    jf.close();
    await t.runAsync(server.close);
  });
}
