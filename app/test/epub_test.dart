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
}
