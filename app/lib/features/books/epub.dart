// Reading an EPUB for the skim reader (PRD BK-4): the chapters in reading
// order, each as headings and paragraphs of plain text, with titles from
// the book's table of contents. Not a full e-reader: pictures, tables and
// styling are left out.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

/// A heading (level 1–6) or a paragraph.
typedef Block = ({int heading, String text});

typedef Chapter = ({String title, List<Block> blocks});

/// The chapters of the EPUB at [path] (done off the main thread: big books
/// take a moment). Throws [FormatException] for a file that isn't an EPUB.
Future<List<Chapter>> readEpub(String path) =>
    Isolate.run(() => parseEpub(File(path).readAsBytesSync()));

List<Chapter> parseEpub(List<int> bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  String? text(String name) {
    final f = zip.findFile(name);
    return f == null ? null : utf8.decode(f.content, allowMalformed: true);
  }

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
        href: base + Uri.decodeFull(item.getAttribute('href')!),
        type: item.getAttribute('media-type') ?? '',
        props: item.getAttribute('properties') ?? '',
      ),
  };
  final spine = [
    for (final ref in opf.findAllElements('itemref'))
      ?manifest[ref.getAttribute('idref')]?.href,
  ];

  // Chapter titles from the table of contents (EPUB 2 NCX or EPUB 3 nav).
  final titles = <String, String>{};
  void addTitle(String dir, String href, String label) {
    final file = _resolve(dir, Uri.decodeFull(href.split('#').first));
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
      for (final a in html.parse(body).querySelectorAll('nav a')) {
        final href = a.attributes['href'];
        if (href != null) addTitle(dir, href, a.text);
      }
    }
  }

  final chapters = <Chapter>[];
  for (final href in spine) {
    final body = text(href);
    if (body == null) continue;
    final blocks = _blocks(html.parse(_openSelfClosed(body)).body);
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
  RegExp(r'<([a-zA-Z][\w:-]*)(\s[^<>]*?)?\s*/>'),
  (m) => _empty.contains(m[1]!.toLowerCase())
      ? m[0]!
      : '<${m[1]}${m[2] ?? ''}></${m[1]}>',
);

const _empty = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', //
  'meta', 'source', 'track', 'wbr',
};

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

const _blockTags = {'p', 'li', 'blockquote', 'pre', 'dt', 'dd', 'figcaption'};
const _anyBlock =
    'p,h1,h2,h3,h4,h5,h6,li,blockquote,pre,div,section,article,dt,dd,'
    'figcaption,table,ul,ol';

/// Headings and paragraphs, in order. Text directly in a container (a div
/// with no paragraphs) is a paragraph too.
List<Block> _blocks(dom.Element? root) {
  final out = <Block>[];
  void add(int heading, String raw) {
    final t = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isNotEmpty) out.add((heading: heading, text: t));
  }

  void walk(dom.Node node) {
    if (node is dom.Text) {
      add(0, node.text);
      return;
    }
    if (node is! dom.Element) return;
    final tag = node.localName ?? '';
    if (tag == 'script' || tag == 'style') return;
    final level = RegExp(r'^h([1-6])$').firstMatch(tag)?.group(1);
    if (level != null) {
      add(int.parse(level), node.text);
    } else if (_blockTags.contains(tag) ||
        // A container with only inline content (spans, links) is one
        // paragraph, not a paragraph per span.
        (tag != 'body' && node.querySelector(_anyBlock) == null)) {
      add(0, node.text);
    } else {
      node.nodes.forEach(walk);
    }
  }

  if (root != null) walk(root);
  return out;
}
