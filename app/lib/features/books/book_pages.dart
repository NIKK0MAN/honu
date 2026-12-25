// How long a book is, for its page's pod: "About 320 pages". One steady
// number, whatever the screen or text size: an EPUB's word count over a
// printed page's worth of words (or its printed pages, when the file lists
// them); a PDF's own pages. Only the parts of the file that say so are read
// (a book's text, not its pictures), and the answer is kept on the device.
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../core/files.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/log.dart';
import '../../ui/marquee.dart';
import '../../ui/pod.dart' show podLabel;
import '../../ui/tokens.dart';
import '../onboarding/services.dart';
import 'book_files.dart';
import 'epub.dart';

/// Words on a printed page: paperbacks run from about 225 to 350.
const _wordsPerPage = 275;

/// "About 320 pages": to the nearest ten, as it's an estimate.
String aboutPages(int words) {
  final n = (words / _wordsPerPage).round();
  return 'About ${_pages(n < 10 ? math.max(1, n) : (n / 10).round() * 10)}';
}

String _pages(int n) => '$n ${n == 1 ? 'page' : 'pages'}';

File _kept(MediaItem book) =>
    File('$bookHome/.cache/honu/books/${fileName(book.id)}.pages');

/// The length found before, on this device.
String? keptPages(MediaItem book) {
  try {
    return _kept(book).readAsStringSync();
  } on FileSystemException {
    return null;
  }
}

/// Finds a book's length and keeps it: from its file if that's here, else
/// from parts of the server's. Null if it can't be told (another file type,
/// no connection, a book that can't be read).
Future<String?> findPages(Jellyfin jf, MediaItem book) async {
  final pdf = book.bookFormat == 'PDF';
  if (!pdf && book.bookFormat != 'EPUB') return null;
  RandomAccessFile? file;
  try {
    file = await (await bookOnDevice(book))?.open();
    final from = file == null
        ? await _onServer(jf, book.id)
        : await partsOf(file);
    final pages = pdf
        ? await _pdfPages(from, book.id)
        : await _epubPages(await epubTexts(from));
    if (pages != null) {
      await _kept(book).create(recursive: true);
      await _kept(book).writeAsString(pages);
    }
    return pages;
  } on Object catch (e) {
    log('[books] no page count for ${book.id}: $e');
    return null;
  } finally {
    await file?.close();
  }
}

/// The server's file, fetched in blocks, each once. A file that needs more
/// than 8 MB of them (a damaged PDF is searched end to end) is given up on.
Future<FileParts> _onServer(Jellyfin jf, String id) async {
  const block = 128 * 1024, most = 64;
  final first = await jf.bookPart(id, 0, block);
  final blocks = {0: first.bytes};
  return (
    size: first.size,
    read: (int from, int to) async {
      final out = BytesBuilder();
      for (var at = from ~/ block * block; at < to; at += block) {
        if (!blocks.containsKey(at) && blocks.length == most) {
          throw const FormatException('too much to fetch');
        }
        final part = blocks[at] ??= (await jf.bookPart(
          id,
          at,
          at + block,
        )).bytes;
        out.add(
          part.sublist(math.max(0, from - at), math.min(part.length, to - at)),
        );
      }
      return out.takeBytes();
    },
  );
}

Future<String?> _pdfPages(FileParts from, String id) async {
  await pdfrxFlutterInitialize();
  final doc = await PdfDocument.openCustom(
    read: (buffer, at, size) async {
      final part = await from.read(at, at + size);
      buffer.setAll(0, part);
      return part.length;
    },
    fileSize: from.size,
    sourceName: 'pages of $id',
    useProgressiveLoading: true, // not every page, only how many
    maxSizeToCacheOnMemory: 0,
  );
  final n = doc.pages.length;
  await doc.dispose();
  return n == 0 ? null : _pages(n);
}

/// Off the main thread, as opening the book is.
Future<String?> _epubPages(List<Zipped> zipped) =>
    Isolate.run(() => epubPages(unpack(zipped)));

/// The length of the EPUB made of these files (name to text).
String? epubPages(Map<String, String> files) {
  // A locked (DRM) book: its text is scrambled.
  if (files['META-INF/encryption.xml']?.contains(
        RegExp(r'URI="[^"]*\.x?html?"', caseSensitive: false),
      ) ??
      false) {
    return null;
  }
  final text = [
    for (final c in epubChapters((name) => files[name]))
      for (final b in c.blocks) b.text,
  ].join(' ');
  final words = text.split(' ').length;
  // Only pictures; or written without spaces (Japanese), so not countable.
  if (text.isEmpty || text.length / words > 12) return null;
  // The printed book's last page number, if the EPUB lists its pages and
  // it's likely (one volume's numbers in a set of several aren't).
  final lists = RegExp(
    r'<pageList.*?</pageList>|<nav[^>]*page-list.*?</nav>',
    dotAll: true,
  );
  final printed = files.values
      .expand(lists.allMatches)
      .expand((list) => RegExp(r'>\s*(\d+)\s*<').allMatches(list[0]!))
      .fold(0, (last, n) => math.max(last, int.parse(n[1]!)));
  final guess = words / _wordsPerPage;
  return printed > guess / 2 && printed < guess * 2
      ? _pages(printed)
      : aboutPages(words);
}

/// The pod's words on a book's page: your place in it (once you've started),
/// its file type, then its length as soon as that's known.
class BookPodText extends StatefulWidget {
  const BookPodText({super.key, required this.jellyfin, required this.book});
  final Jellyfin jellyfin;
  final MediaItem book;

  @override
  State<BookPodText> createState() => _BookPodTextState();
}

class _BookPodTextState extends State<BookPodText> {
  late String? _length = keptPages(widget.book);
  bool _looking = false;

  @override
  void initState() {
    super.initState();
    _find();
  }

  // The page has the full book now, or you're back from reading it.
  @override
  void didUpdateWidget(BookPodText old) {
    super.didUpdateWidget(old);
    _find();
  }

  Future<void> _find() async {
    if (_length != null || _looking) return;
    _looking = true;
    final found = await findPages(widget.jellyfin, widget.book);
    _looking = false;
    if (mounted && found != null) setState(() => _length = found);
  }

  @override
  Widget build(BuildContext context) {
    final place = HonuServices.maybeOf(context)?.settings
        .bookPlace(widget.book.id);
    final text = HonuText.label(
      [
        if (place != null)
          'Chapter ${place.chapter + 1} · ${(place.done * 100).round()}%',
        ?widget.book.bookFormat,
        ?_length,
      ].join(' · '),
    );
    // The pod keeps its size; the longer line fades in over the shorter.
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: HonuMarquee(
        text,
        key: ValueKey(text),
        active: true, // too long beside the buttons: it scrolls through
        align: TextAlign.center,
        style: podLabel(context),
      ),
    );
  }
}
