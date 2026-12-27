// Book files on this device: the reader's copy (kept in Honu's cache, so a
// book opens instantly the second time) and copies you download to keep
// (in ~/Books, or where you say).
import 'dart:io';

import 'package:file_selector/file_selector.dart' show getSaveLocation;

import '../../core/downloads.dart';
import '../../core/files.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/home_dir.dart';
import '../../core/updates.dart' show storeBuild;

/// Where book files go (tests point it at a temporary folder).
String bookHome = homeDir;
String get _home => bookHome;

/// The endings a book may have; another (the server's word) is just "book".
const _endings = {
  ...{'epub', 'pdf', 'mobi', 'azw', 'azw3', 'fb2', 'djvu', 'txt'},
  ...{'cbz', 'cbr', 'cb7', 'cbt'},
};

String _ext(MediaItem book) {
  final ext = (book.bookFormat ?? 'epub').toLowerCase();
  return _endings.contains(ext) ? ext : 'book';
}

File _cached(MediaItem book) =>
    File('$_home/.cache/honu/books/${fileName(book.id)}.${_ext(book)}');

/// The book's file if it's here already: downloaded, or read before.
Future<File?> bookOnDevice(MediaItem book) async {
  if (downloads.fileOf(book.id) case final saved?) return saved;
  final file = _cached(book);
  return await file.exists() ? file : null;
}

/// The book's file for reading: downloaded once, then from the cache.
Future<File> bookFile(Jellyfin jf, MediaItem book) async =>
    await bookOnDevice(book) ?? await jf.downloadTo(book.id, _cached(book));

/// Saves a copy to keep, named after the book: in ~/Books, or on the Mac App
/// Store's Mac where you say (Apple lets it write nowhere else you'd find
/// it); null when you say nowhere.
Future<File?> saveBookCopy(Jellyfin jf, MediaItem book) async {
  final name = book.name.replaceAll(RegExp(r'[/\\:*?"<>|]'), '').trim();
  final stem = name.isEmpty ? fileName(book.id) : name, ext = _ext(book);
  final file = '$stem.$ext';
  if (storeBuild && Platform.isMacOS) {
    final to = await getSaveLocation(suggestedName: file);
    // Fetched first: only the file you named may be written there.
    return to == null ? null : (await bookFile(jf, book)).copy(to.path);
  }
  // Never over a file that's there already.
  var to = File('$_home/Books/$file');
  for (var n = 2; to.existsSync(); n++) {
    to = File('$_home/Books/$stem ($n).$ext');
  }
  return jf.downloadTo(book.id, to);
}
