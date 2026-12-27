import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/features/books/epub.dart';

List<int> _epub() {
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
        '<div><span>Seven</span> <span>arches.</span></div></body></html>',
  );
  add(
    'OEBPS/text/two.xhtml',
    // XHTML's self-closed title (it swallowed the chapter once).
    '<html><head><title/></head><body><h1>Salt</h1><p>Second.</p></body></html>',
  );
  return ZipEncoder().encode(a);
}

String _saved(List<int> bytes) {
  final dir = Directory.systemTemp.createTempSync('honu');
  addTearDown(() => dir.deleteSync(recursive: true));
  return (File('${dir.path}/book.epub')..writeAsBytesSync(bytes)).path;
}

void main() {
  test('a small file that unpacks to too much is given up on', () {
    final bomb = (
      name: 'a.html',
      deflated: true,
      bytes: Uint8List.fromList(
        io.ZLibEncoder(raw: true).convert(Uint8List(5000)),
      ),
    );
    expect(unpack([bomb])['a.html'], hasLength(5000));
    expect(() => unpack([bomb], most: 4999), throwsFormatException);
    expect(() => unpack([bomb, bomb], most: 9000), throwsFormatException);
  });

  test('a list naming one piece thousands of times is given up on', () {
    // One 60 MB entry named twice: 120 MB to read, before unpacking any.
    const size = 60 * 1000 * 1000, name = 'a.html';
    final entry = ByteData(46 + name.length)
      ..setUint32(20, size, Endian.little)
      ..setUint16(28, name.length, Endian.little);
    final one = entry.buffer.asUint8List()
      ..setRange(46, 46 + name.length, name.codeUnits);
    final list = [...one, ...one];
    final end = ByteData(22)
      ..setUint32(0, 0x06054b50, Endian.little)
      ..setUint32(12, list.length, Endian.little);
    final zip = Uint8List.fromList([...list, ...end.buffer.asUint8List()]);
    var read = 0;
    expect(
      epubTexts((
        size: zip.length,
        read: (from, to) async {
          read += to - from;
          return to > zip.length ? Uint8List(0) : zip.sublist(from, to);
        },
      )),
      throwsFormatException,
    );
    expect(read, lessThan(size + 1000));
  });

  test(
    'EPUB: chapters in order, titles from the contents, plain text',
    () async {
      final chapters = await readEpub(_saved(_epub()));
      expect(chapters.map((c) => c.title), ['The Low Bridge', 'Salt']);
      expect(chapters.first.blocks, [
        (heading: 2, text: 'Chapter 3'),
        (heading: 0, text: 'The river was lower.'),
        (heading: 0, text: 'Seven arches.'),
      ]);
      expect(chapters.last.blocks.last, (heading: 0, text: 'Second.'));
    },
  );

  test('line breaks part words; nested paragraphs stay apart', () {
    final files = {
      'META-INF/container.xml':
          '<container><rootfile full-path="c.opf"/></container>',
      'c.opf':
          '<package><manifest><item id="a" href="a"/></manifest>'
          '<spine><itemref idref="a"/></spine></package>',
      'a':
          '<p>all readers<br/>who dream<BR>on</p>'
          '<blockquote><p>One.</p><p>Two.</p></blockquote>'
          '<ol><li><a>Part <i>1</i></a>, bridges<!-- no --><ol>'
          '<li>Arch</li><li>Span</li></ol></li></ol>',
    };
    expect(
      epubChapters((name) => files[name]).single.blocks.map((b) => b.text),
      [
        'all readers who dream on',
        'One.',
        'Two.',
        'Part 1, bridges',
        'Arch',
        'Span',
      ],
    );
  });

  test('a book made to stall Honu', () async {
    // Reading that never ends is stopped.
    await expectLater(
      readWithin(() {
        while (true) {}
      }, most: const Duration(milliseconds: 300)),
      throwsA(isA<TimeoutException>()),
    );
    await expectLater(
      readWithin<int>(() => throw const FormatException('odd')),
      throwsFormatException,
    );
    expect(await readWithin(() async => 7), 7);

    List<Chapter> chapters(String body, {int times = 1, String file = 'a'}) {
      final files = {
        'META-INF/container.xml':
            '<container><rootfile full-path="c.opf"/></container>',
        'c.opf':
            '<package><manifest><item id="a" href="$file"/></manifest>'
            '<spine>${'<itemref idref="a"/>' * times}</spine></package>',
        file: body,
      };
      return epubChapters((name) => files[name]);
    }

    // One chapter listed thousands of times; a % that is no escape.
    expect(chapters('<p>x</p>', times: 50000), hasLength(1));
    expect(chapters('<p>x</p>', file: '100%.html'), hasLength(1));
    final t = Stopwatch()..start();
    // Left open, each is copied into every paragraph after: 63 KB took 3.5 GB.
    for (final tag in const ['<b a="#">', '<b a="<#">', '<<b >b a="#">']) {
      final open = [for (var i = 0; i < 3000; i++) tag.replaceFirst('#', '$i')]
          .join();
      expect(
        chapters('$open${'<p>x' * 3000}').single.blocks,
        hasLength(greaterThanOrEqualTo(3000)),
      );
    }
    // A tag that never closes took minutes.
    chapters('<p>x</p><a${' ' * 60000}<p>y</p>');
    expect(t.elapsed, lessThan(const Duration(seconds: 3)));
  });
}
