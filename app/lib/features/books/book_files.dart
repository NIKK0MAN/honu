// Book files on this device: the reader's copy (kept in Honu's cache, so a
// book opens instantly the second time) and copies you download to keep
// (in ~/Books).
import 'dart:io';

import '../../core/downloads.dart';
import '../../core/files.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/home_dir.dart';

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

/// Saves a copy to keep in ~/Books, named after the book.
Future<File> saveBookCopy(Jellyfin jf, MediaItem book) {
  final name = book.name.replaceAll(RegExp(r'[/\\:*?"<>|]'), '').trim();
  return jf.downloadTo(
    book.id,
    File(
      '$_home/Books/${name.isEmpty ? fileName(book.id) : name}.${_ext(book)}',
    ),
  );
}
