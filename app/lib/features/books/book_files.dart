// Book files on this device: the reader's copy (kept in Honu's cache, so a
// book opens instantly the second time) and copies you download to keep
// (in ~/Books).
import 'dart:io';

import '../../core/downloads.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/home_dir.dart';

/// Where book files go (tests point it at a temporary folder).
String bookHome = homeDir;
String get _home => bookHome;

String _ext(MediaItem book) => (book.bookFormat ?? 'epub').toLowerCase();

/// The book's file for reading: downloaded once, then from the cache.
Future<File> bookFile(Jellyfin jf, MediaItem book) async {
  if (downloads.fileOf(book.id) case final saved?) return saved;
  final file = File('$_home/.cache/honu/books/${book.id}.${_ext(book)}');
  if (await file.exists()) return file;
  return jf.downloadTo(book.id, file);
}

/// Saves a copy to keep in ~/Books (PRD BK-3), named after the book.
Future<File> saveBookCopy(Jellyfin jf, MediaItem book) {
  final name = book.name.replaceAll(RegExp(r'[/\\:*?"<>|]'), '').trim();
  return jf.downloadTo(
    book.id,
    File('$_home/Books/${name.isEmpty ? book.id : name}.${_ext(book)}'),
  );
}
