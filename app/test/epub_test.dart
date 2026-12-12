import 'dart:convert';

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

void main() {
  test('EPUB: chapters in order, titles from the contents, plain text', () {
    final chapters = parseEpub(_epub());
    expect(chapters.map((c) => c.title), ['The Low Bridge', 'Salt']);
    expect(chapters.first.blocks, [
      (heading: 2, text: 'Chapter 3'),
      (heading: 0, text: 'The river was lower.'),
      (heading: 0, text: 'Seven arches.'),
    ]);
    expect(chapters.last.blocks.last, (heading: 0, text: 'Second.'));
  });
}
