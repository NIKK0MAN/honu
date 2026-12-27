// Reading an EPUB for the skim reader: the chapters in reading
// order, each as headings and paragraphs of plain text, with titles from
// the book's table of contents. Not a full e-reader: pictures, tables and
// styling are left out.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

import '../../core/jellyfin/jellyfin_client.dart' show withoutStyling;

/// A heading (level 1–6) or a paragraph.
typedef Block = ({int heading, String text});

typedef Chapter = ({String title, List<Block> blocks});

/// The chapters of the EPUB at [path] (done off the main thread: big books
/// take a moment). Throws for a file that isn't an EPUB.
Future<List<Chapter>> readEpub(String path) => readWithin(() async {
  final file = await File(path).open();
  try {
    final files = unpack(await epubTexts(await partsOf(file)));
    return epubChapters((name) => files[name]);
  } finally {
    await file.close();
  }
});

/// [work] off the main thread, stopped after [most]: a book can be made so
/// that reading it never ends.
Future<T> readWithin<T>(
  FutureOr<T> Function() work, {
  Duration most = const Duration(minutes: 1),
}) async {
  final answer = ReceivePort();
  final isolate = await Isolate.spawn(
    _work<T>,
    (work, answer.sendPort),
    onError: answer.sendPort,
    onExit: answer.sendPort,
  );
  try {
    final got = await answer.first.timeout(most);
    if (got case (final T done,)) return done;
    throw FormatException('the book: ${got is List ? got.first : 'nothing'}');
  } finally {
    answer.close();
    isolate.kill(priority: Isolate.immediate);
  }
}

Future<void> _work<T>((FutureOr<T> Function(), SendPort) job) async =>
    Isolate.exit(job.$2, (await job.$1(),));

/// A file read in parts: its size, and the bytes from one place to another.
typedef FileParts = ({int size, Future<Uint8List> Function(int, int) read});

Future<FileParts> partsOf(RandomAccessFile file) async {
  final size = await file.length();
  return (
    size: size,
    read: (int from, int to) async {
      await file.setPosition(from);
      return file.read(math.min(to, size) - from);
    },
  );
}

/// The files in an EPUB that hold text (some have no ending).
final _text = RegExp(
  r'\.(x?html?|xml|opf|ncx)$|(^|/)[^./]+$',
  caseSensitive: false,
);

typedef Zipped = ({String name, bool deflated, Uint8List bytes});

/// An EPUB's text files. It's a zip: the list at its end says where each
/// file sits, so the pictures and fonts are never read.
Future<List<Zipped>> epubTexts(FileParts from) async {
  // The list's own place is in the last 22 bytes, or before a comment.
  final tail = ByteData.sublistView(
    await from.read(math.max(0, from.size - 22 - 0xffff), from.size),
  );
  var end = tail.lengthInBytes - 22;
  while (tail.getUint32(end, Endian.little) != 0x06054b50) {
    end--; // past the start: a RangeError, not a zip
  }
  final start = tail.getUint32(end + 16, Endian.little);
  final list = await from.read(
    start,
    start + tail.getUint32(end + 12, Endian.little),
  );
  final entries = ByteData.sublistView(list);
  final out = <Zipped>[];
  var packed = 0;
  for (var at = 0; at + 46 <= list.length;) {
    final nameEnd = at + 46 + entries.getUint16(at + 28, Endian.little);
    final name = utf8.decode(
      list.sublist(at + 46, nameEnd),
      allowMalformed: true,
    );
    if (_text.hasMatch(name)) {
      // The list can name one piece thousands of times.
      packed += entries.getUint32(at + 20, Endian.little);
      if (packed > mostBookText) throw const FormatException('too much text');
      final header = entries.getUint32(at + 42, Endian.little);
      final local = ByteData.sublistView(await from.read(header, header + 30));
      final data =
          header +
          30 +
          local.getUint16(26, Endian.little) +
          local.getUint16(28, Endian.little);
      out.add((
        name: name,
        deflated: entries.getUint16(at + 10, Endian.little) == 8,
        bytes: await from.read(
          data,
          data + entries.getUint32(at + 20, Endian.little),
        ),
      ));
    }
    at =
        nameEnd +
        entries.getUint16(at + 30, Endian.little) +
        entries.getUint16(at + 32, Endian.little);
  }
  return out;
}

/// The most text a book may hold, unpacked. The longest novels are about
/// 10 MB; a small file can be made to unpack to gigabytes, which would
/// crash Honu.
const mostBookText = 100 * 1000 * 1000;

/// The text of [zipped] files by name. Throws past [most] bytes.
Map<String, String> unpack(List<Zipped> zipped, {int most = mostBookText}) {
  final out = _Bounded(most);
  return {
    for (final f in zipped)
      f.name: utf8.decode(out.unpack(f), allowMalformed: true),
  };
}

class _Bounded implements Sink<List<int>> {
  _Bounded(this._left);
  int _left;
  final _bytes = BytesBuilder();

  Uint8List unpack(Zipped f) {
    if (f.deflated) {
      ZLibDecoder(raw: true).startChunkedConversion(this)
        ..add(f.bytes)
        ..close();
    } else {
      add(f.bytes);
    }
    return _bytes.takeBytes();
  }

  @override
  void add(List<int> data) {
    _left -= data.length;
    if (_left < 0) throw const FormatException('too much text');
    _bytes.add(data);
  }

  @override
  void close() {}
}

/// The chapters, from the text of the EPUB's files by name.
List<Chapter> epubChapters(String? Function(String name) text) {
  // container.xml → the package file (OPF) → its manifest and spine.
  final container = text('META-INF/container.xml');
  if (container == null) throw const FormatException('not an EPUB');
  final opfPath = XmlDocument.parse(container)
      .findAllElements('rootfile')
      .first
      .getAttribute('full-path')!;
  final base = opfPath.contains('/')
      ? opfPath.substring(0, opfPath.lastIndexOf('/') + 1)
      : '';
  final opf = XmlDocument.parse(text(opfPath)!);
  final manifest = {
    for (final item in opf.findAllElements('item'))
      item.getAttribute('id')!: (
        href: base + _unescaped(item.getAttribute('href')!),
        type: item.getAttribute('media-type') ?? '',
        props: item.getAttribute('properties') ?? '',
      ),
  };
  // Each once: a small book can list one thousands of times.
  final spine = {
    for (final ref in opf.findAllElements('itemref'))
      ?manifest[ref.getAttribute('idref')]?.href,
  };

  // Chapter titles from the table of contents (EPUB 2 NCX or EPUB 3 nav).
  final titles = <String, String>{};
  void addTitle(String dir, String href, String label) {
    final file = _resolve(dir, _unescaped(href.split('#').first));
    titles.putIfAbsent(file, () => label.trim());
  }

  for (final item in manifest.values) {
    final body = text(item.href);
    if (body == null) continue;
    final dir = item.href.contains('/')
        ? item.href.substring(0, item.href.lastIndexOf('/') + 1)
        : '';
    if (item.type == 'application/x-dtbncx+xml') {
      for (final point in XmlDocument.parse(body).findAllElements('navPoint')) {
        final label = point.findElements('navLabel').firstOrNull?.innerText;
        final src = point
            .findElements('content')
            .firstOrNull
            ?.getAttribute('src');
        if (label != null && src != null) addTitle(dir, src, label);
      }
    } else if (item.props.contains('nav')) {
      for (final a
          in html
              .parse(withoutStyling(body, links: true))
              .querySelectorAll('nav a')) {
        final href = a.attributes['href'];
        if (href != null) addTitle(dir, href, a.text);
      }
    }
  }

  final chapters = <Chapter>[];
  for (final href in spine) {
    final body = text(href);
    if (body == null) continue;
    final blocks = _blocks(
      html
          .parse(
            // A line break parts words; dropped, it runs them together.
            _openSelfClosed(withoutStyling(body)).replaceAll(_break, ' '),
          )
          .body,
    );
    if (blocks.isEmpty) continue; // covers, title pages with only a picture
    final title =
        titles[href] ??
        blocks.where((b) => b.heading > 0).firstOrNull?.text ??
        'Chapter ${chapters.length + 1}';
    chapters.add((title: title, blocks: blocks));
  }
  return chapters;
}

/// XHTML lets any tag close itself (`<title/>`); an HTML parser takes that
/// as an opening tag, and an unclosed title swallows the whole chapter.
/// Writes such tags open and closed, leaving HTML's empty tags (br, img…).
String _openSelfClosed(String xhtml) => xhtml.replaceAllMapped(
  RegExp(r'<([a-zA-Z][\w:-]*)(\s[^<>]*)?/>'),
  (m) => _empty.contains(m[1]!.toLowerCase())
      ? m[0]!
      : '<${m[1]}${m[2] ?? ''}></${m[1]}>',
);

const _empty = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', //
  'meta', 'source', 'track', 'wbr',
};

/// A file's name in the book's lists; some have a % that isn't an escape.
String _unescaped(String href) {
  try {
    return Uri.decodeFull(href);
  } on ArgumentError {
    return href;
  }
}

String _resolve(String dir, String href) {
  final parts = <String>[];
  for (final p in '$dir$href'.split('/')) {
    if (p == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else if (p.isNotEmpty && p != '.') {
      parts.add(p);
    }
  }
  return parts.join('/');
}

final _break = RegExp(r'<br\b[^<>]*>', caseSensitive: false);

const _anyBlock =
    'p,h1,h2,h3,h4,h5,h6,li,blockquote,pre,div,section,article,dt,dd,'
    'figcaption,table,ul,ol';

/// Headings and paragraphs, in order. Text directly in a container (a div
/// with no paragraphs) is a paragraph too.
List<Block> _blocks(dom.Element? root) {
  final out = <Block>[];
  final blocks = {...?root?.querySelectorAll(_anyBlock)};
  final around = <dom.Element>{};
  void add(int heading, String raw) {
    final t = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isNotEmpty) out.add((heading: heading, text: t));
  }

  void walk(dom.Element node) {
    final tag = node.localName ?? '';
    if (tag == 'script' || tag == 'style') return;
    final level = RegExp(r'^h([1-6])$').firstMatch(tag)?.group(1);
    if (level != null) return add(int.parse(level), node.text);
    if (!around.contains(node)) return add(0, node.text);
    // Text, spans and links side by side are one paragraph, up to the next
    // block.
    final run = StringBuffer();
    void flush() {
      add(0, run.toString());
      run.clear();
    }

    for (final child in node.nodes) {
      if (child is dom.Element &&
          (blocks.contains(child) ||
              around.contains(child) ||
              child.localName == 'script' ||
              child.localName == 'style')) {
        flush();
        walk(child);
      } else if (child is dom.Element || child is dom.Text) {
        run.write(child.text);
      }
    }
    flush();
  }

  // What has a paragraph or heading somewhere inside, found once: looking
  // again in each of a page's nested tags took seconds.
  for (final block in blocks) {
    for (var e = block.parent; e != null && around.add(e); e = e.parent) {}
  }
  if (root != null) walk(root);
  return out;
}
