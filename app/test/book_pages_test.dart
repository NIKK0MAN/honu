// A book's length: the estimate from its words, printed pages when the EPUB
// lists them, and the pod's text, found from parts of the server's file
// (never its pictures) and kept for next time.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/books/book_files.dart';
import 'package:honu/features/books/book_pages.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

Map<String, String> _files(String body, {String extra = ''}) => {
  'META-INF/container.xml':
      '<container><rootfiles><rootfile full-path="b.opf"/></rootfiles>'
      '</container>',
  'b.opf':
      '<package><manifest><item id="c" href="c.xhtml" '
      'media-type="application/xhtml+xml"/></manifest>'
      '<spine><itemref idref="c"/></spine></package>',
  'c.xhtml': '<html><body><p>$body</p></body></html>',
  'toc.ncx': '<ncx>$extra</ncx>',
};

String _words(int n) => List.filled(n, 'river').join(' ');

MediaItem _book(String file) => MediaItem({
  'Id': file.replaceAll('.', ''),
  'Type': 'Book',
  'Name': 'Paper Rivers',
  'Path': '/books/$file',
});

void main() {
  setUpAll(() => HttpOverrides.global = null);

  test('the estimate is rounded, and never none', () {
    expect(aboutPages(88000), 'About 320 pages');
    expect(aboutPages(89000), 'About 320 pages');
    expect(aboutPages(1100), 'About 4 pages');
    expect(aboutPages(20), 'About 1 page');
  });

  test('EPUB: printed pages if listed and likely, else the estimate', () {
    String list(int last) =>
        '<pageList><pageTarget><navLabel><text>ii</text></navLabel>'
        '</pageTarget><pageTarget><navLabel><text>$last</text></navLabel>'
        '</pageTarget></pageList>';
    expect(epubPages(_files(_words(27500))), 'About 100 pages');
    expect(epubPages(_files(_words(27500), extra: list(113))), '113 pages');
    expect(epubPages(_files(_words(27500), extra: list(9))), 'About 100 pages');
    expect(epubPages(_files('')), null, reason: 'only pictures');
    expect(epubPages(_files('川' * 5000)), null, reason: 'no spaces to count');
    expect(
      epubPages({
        ..._files(_words(27500)),
        'META-INF/encryption.xml': '<CipherReference URI="c.xhtml"/>',
      }),
      null,
      reason: 'locked',
    );
  });

  testWidgets('pod: the file type at once, then the length', (t) async {
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final home = bookHome;
    bookHome = dir.path;
    addTearDown(() => bookHome = home);
    // A 2 MB picture (random, so it stays 2 MB) before the text.
    final random = Random(1);
    final zip = Archive()
      ..add(
        ArchiveFile.bytes(
          'art.jpg',
          List.generate(2 << 20, (_) => random.nextInt(256)),
        ),
      );
    _files(_words(88000)).forEach(
      (name, text) => zip.add(ArchiveFile.bytes(name, utf8.encode(text))),
    );
    final epub = ZipEncoder().encode(zip);
    var sent = 0, asked = 0, parts = true;
    final server = (await t.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        asked++;
        final range = RegExp(r'bytes=(\d+)-(\d+)')
            .firstMatch(req.headers.value('range') ?? '');
        if (parts && range != null) {
          final from = int.parse(range[1]!);
          final to = min(int.parse(range[2]!) + 1, epub.length);
          sent += to - from;
          req.response
            ..statusCode = 206
            ..headers.set(
              'content-range',
              'bytes $from-${to - 1}/${epub.length}',
            )
            ..add(epub.sublist(from, to));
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
    Future<void> show(MediaItem book) => t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: BookPodText(key: UniqueKey(), jellyfin: jf, book: book),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 80; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await show(_book('one.epub'));
    expect(find.text('EPUB'), findsOneWidget);
    // (A busy computer can take longer than one wait.)
    final counted = find.text('EPUB · ABOUT 320 PAGES');
    for (var i = 0; i < 10 && counted.evaluate().isEmpty; i++) {
      await settle();
    }
    expect(counted, findsOneWidget);
    expect(find.text('EPUB'), findsNothing);
    expect(sent, lessThan(600 * 1024), reason: 'not the picture');

    // Next time it shows at once, without asking.
    final before = asked;
    await show(_book('one.epub'));
    expect(find.text('EPUB · ABOUT 320 PAGES'), findsOneWidget);
    await settle();
    expect(asked, before);

    // A type it can't count isn't asked for.
    await show(_book('two.cbz'));
    await settle();
    expect(find.text('CBZ'), findsOneWidget);
    expect(asked, before);

    // A server that won't send parts, or none at all: just the type.
    parts = false;
    await show(_book('three.epub'));
    await settle();
    expect(find.text('EPUB'), findsOneWidget);
    await t.runAsync(() => server.close(force: true));
    await show(_book('four.epub'));
    await settle();
    expect(find.text('EPUB'), findsOneWidget);
    expect(t.takeException(), isNull);

    await t.pumpWidget(const SizedBox());
    jf.close();
  });
}
