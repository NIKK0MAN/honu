// Downloads to this device (Figma M14): films, episodes, songs and
// books saved as their original files, so they play or open offline. The
// list lives in a small JSON file beside them; the item's own record is kept
// so the Downloads page and the players need no server.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:material_ui/material_ui.dart';

import 'files.dart';
import 'home_dir.dart';
import 'image_store.dart';
import 'jellyfin/jellyfin_client.dart';
import 'layout_mode.dart' show isPhone;
import 'log.dart';

class Download {
  Download(this.item, {this.bytes = 0, this.done = false});
  final MediaItem item;
  int bytes; // the file's size (while downloading: so far)
  int? total; // while downloading, if the server says
  bool done;

  /// The last try stopped (the disk is full, the server said no…); it's
  /// tried again by [Downloads.resume].
  bool failed = false;

  double? get progress =>
      done ? 1 : (total == null || total == 0 ? null : bytes / total!);
}

class Downloads extends ChangeNotifier {
  Downloads([this._folder, MethodChannel? ios])
    : _iosChannel =
          ios ?? (Platform.isIOS ? const MethodChannel('honu/download') : null);
  final String? _folder; // tests: a temporary folder

  /// A phone's app has a home of its own. A computer's is the person's:
  /// their Downloads folder isn't for these.
  Directory get dir => Directory(
    _folder ??
        (isPhone
            ? '$homeDir/Downloads'
            : '$homeDir/.local/share/honu/downloads'),
  );
  File get _index => File('${dir.path}/downloads.json');
  File fileFor(String id) => File('${dir.path}/${fileName(id)}');

  final _all = <String, Download>{};
  bool _loaded = false;

  /// May use cellular data (Settings); off, downloads wait for Wi-Fi.
  /// iPhones only for now: elsewhere they go over whatever's there.
  bool cellular = true;

  /// iPhones hand downloads to iOS (ios/Runner/AppDelegate.swift), so they
  /// carry on locked or in the background; these are on their way there.
  final MethodChannel? _iosChannel; // tests: a pretend one
  final _sent = <String>{};
  final _tooMuch = <String>{}; // without end: not started again by itself
  final _queue = <(Jellyfin, String)>[];
  String? _running;
  HttpClient? _http;

  void _load() {
    if (_loaded) return;
    _loaded = true;
    try {
      for (final e
          in (jsonDecode(_index.readAsStringSync()) as List).cast<Map>()) {
        final d = Download(
          MediaItem((e['item'] as Map).cast<String, dynamic>()),
          bytes: e['bytes'] as int? ?? 0,
          done: e['done'] == true,
        );
        if (isFileName(d.item.id)) _all[d.item.id] = d;
      }
    } on Object {
      // None yet, or unreadable: start empty.
    }
    // Ones that arrived while Honu wasn't running (iOS finished them).
    for (final d in _all.values.where((d) => !d.done)) {
      final f = fileFor(d.item.id);
      if (f.existsSync()) {
        d
          ..done = true
          ..bytes = f.lengthSync();
      }
    }
    _iosChannel?.setMethodCallHandler(_fromIos);
    // One cut off when the app closed starts again from the beginning.
    for (final d in _all.values.where((d) => !d.done)) {
      d.bytes = 0;
    }
  }

  void _save() {
    try {
      writeWhole(
        _index,
        jsonEncode([
          for (final d in _all.values)
            {'item': d.item.raw, 'bytes': d.bytes, 'done': d.done},
        ]),
      );
    } on FileSystemException catch (e) {
      log('[downloads] could not save the list: ${e.message}');
    }
  }

  /// Everything saved or on its way, newest first.
  List<Download> get all {
    _load();
    return _all.values.toList().reversed.toList();
  }

  Download? of(String id) {
    _load();
    return _all[id];
  }

  /// Whether [item] is on this device: itself, or (an album, series,
  /// season or artist) any of its songs or episodes.
  bool has(MediaItem item) {
    final id = item.id;
    return all.any(
      (d) =>
          d.done &&
          (d.item.id == id ||
              d.item.albumId == id ||
              d.item.seriesId == id ||
              d.item.raw['SeasonId'] == id ||
              [
                for (final key in ['AlbumArtists', 'ArtistItems'])
                  for (final a in (d.item.raw[key] as List? ?? const []))
                    (a as Map)['Id'],
              ].contains(id) ||
              playlistsOf(d.item).any((p) => p['Id'] == id)),
    );
  }

  /// The playlists [song] was downloaded from (their page or menu).
  static List<Map> playlistsOf(MediaItem song) =>
      (song.raw['HonuPlaylists'] as List? ?? const []).cast<Map>();

  /// [album]'s (or playlist's) songs saved here or on their way, in its
  /// order (a playlist's: as they came).
  List<Download> songsOf(MediaItem album) {
    if (album.isPlaylist) {
      return [
        for (final d in all.reversed)
          if (playlistsOf(d.item).any((p) => p['Id'] == album.id)) d,
      ];
    }
    int place(Download d) =>
        (d.item.parentIndexNumber ?? 0) * 1000 + (d.item.indexNumber ?? 0);
    return all.where((d) => d.item.albumId == album.id).toList()
      ..sort((a, b) => place(a).compareTo(place(b)));
  }

  /// A song's album, from the song's own record (no server needed).
  static MediaItem albumOf(MediaItem song) => MediaItem({
    'Id': song.albumId ?? song.id,
    'Type': 'MusicAlbum',
    'Name': song.album ?? song.name,
    'AlbumId': song.albumId,
    'AlbumPrimaryImageTag': song.raw['AlbumPrimaryImageTag'],
    'ImageTags': {'Primary': ?song.raw['AlbumPrimaryImageTag']},
    'ImageBlurHashes': song.raw['ImageBlurHashes'],
    'AlbumArtist': song.raw['AlbumArtist'],
    'ProductionYear': song.raw['ProductionYear'],
  });

  /// What's saved here, as a library page of [type] lists it (Figma M25):
  /// films and books as they are, a series for its saved episodes, an
  /// album for its saved songs and a playlist downloaded from its page;
  /// newest first, each with its downloads.
  List<({MediaItem item, List<Download> saved})> shelf(String? type) {
    final out = <String, ({MediaItem item, List<Download> saved})>{};
    void put(MediaItem i, Download d) =>
        (out[i.id] ??= (item: i, saved: <Download>[])).saved.add(d);
    for (final d in all.where((d) => d.done)) {
      final i = d.item;
      switch (type) {
        case 'books':
          if (i.isBook) put(i, d);
        case 'tvshows':
          if (i.seriesId != null) {
            put(
              MediaItem({
                'Id': i.seriesId,
                'Type': 'Series',
                'Name': i.title,
                'ImageTags': {'Primary': ?i.raw['SeriesPrimaryImageTag']},
              }),
              d,
            );
          }
        case 'music':
          if (i.isTrack) {
            put(albumOf(i), d);
            for (final p in playlistsOf(i)) {
              put(MediaItem(p.cast<String, dynamic>()), d);
            }
          }
        default:
          if (!i.isBook && !i.isTrack && i.seriesId == null) put(i, d);
      }
    }
    return out.values.toList();
  }

  /// The saved episodes among [items], in the order they're watched.
  static List<MediaItem> inOrder(Iterable<Download> items) =>
      [
        for (final d in items)
          if (d.done && d.item.isEpisode) d.item,
      ]..sort((a, b) {
        final season = (a.parentIndexNumber ?? 0) - (b.parentIndexNumber ?? 0);
        return season != 0
            ? season
            : (a.indexNumber ?? 0) - (b.indexNumber ?? 0);
      });

  /// The very next episode after [e], if it's saved (its number is one up,
  /// so none is skipped).
  /// shortcut: not across seasons (a season's length isn't kept), when
  /// someone misses it.
  MediaItem? episodeAfter(MediaItem e) => inOrder(all)
      .where(
        (n) =>
            e.indexNumber != null &&
            n.seriesId == e.seriesId &&
            n.parentIndexNumber == e.parentIndexNumber &&
            n.indexNumber == e.indexNumber! + 1,
      )
      .firstOrNull;

  /// The saved file for [id], once it has fully arrived.
  File? fileOf(String id) => of(id)?.done == true ? fileFor(id) : null;

  int get usedBytes => all.fold(0, (sum, d) => sum + d.bytes);

  /// Saves [items] (films, episodes, songs or books) to this device, one at
  /// a time in the order given. An album or a season: pass its tracks or
  /// episodes. From a playlist ([from]): its songs remember it, so it
  /// shows offline as saved.
  void add(Jellyfin jf, List<MediaItem> items, {MediaItem? from}) {
    _load();
    for (final item in items) {
      if (from != null && from.isPlaylist) {
        final song = _all[item.id]?.item ?? item;
        final kept = playlistsOf(song);
        if (!kept.any((p) => p['Id'] == from.id)) {
          song.raw['HonuPlaylists'] = [
            ...kept,
            {
              'Id': from.id,
              'Type': 'Playlist',
              'Name': from.name,
              'ImageTags': from.raw['ImageTags'],
              'ImageBlurHashes': from.raw['ImageBlurHashes'],
            },
          ];
          if (ImageStore.used && from.cover != null) {
            unawaited(imageStore.keep(_artUrl(jf, from.cover!), jf.headers));
          }
        }
      }
      if (_all.containsKey(item.id) || !isFileName(item.id)) continue;
      _all[item.id] = Download(item);
      if (_iosChannel != null) {
        _toIos(jf, _all[item.id]!);
      } else {
        _queue.add((jf, item.id));
      }
      // A song's lyrics too, so they show offline.
      if (item.isTrack) unawaited(lyrics(jf, item.id).catchError((_) => _none));
      // Its pictures too, so it shows offline.
      if (ImageStore.used) {
        for (final a in _art(item)) {
          unawaited(imageStore.keep(_artUrl(jf, a), jf.headers));
        }
      }
    }
    _save();
    notifyListeners();
    _next();
  }

  static const _none = <({Duration? at, String text})>[];

  File _lyricsFile(String id) =>
      File('${dir.path}/${fileName(id)}.lyrics.json');

  /// A song's lyrics: the ones saved with its download (offline too), or
  /// the server's, saved then if the song is downloaded.
  Future<List<({Duration? at, String text})>> lyrics(
    Jellyfin jf,
    String id,
  ) async {
    final f = _lyricsFile(id);
    try {
      return [
        for (final l
            in (jsonDecode(await f.readAsString()) as List).cast<Map>())
          (
            at: l['at'] == null ? null : Duration(milliseconds: l['at'] as int),
            text: l['text'] as String,
          ),
      ];
    } on Object {
      // None saved: ask the server.
    }
    final lines = await jf.lyrics(id);
    if (of(id) != null && lines.isNotEmpty) {
      try {
        await f.parent.create(recursive: true);
        await f.writeAsString(
          jsonEncode([
            for (final l in lines) {'at': l.at?.inMilliseconds, 'text': l.text},
          ]),
        );
      } on FileSystemException catch (e) {
        log('[downloads] could not save lyrics: ${e.message}');
      }
    }
    return lines;
  }

  static List<(String, String, String)> _art(MediaItem i) => {
    ?i.poster,
    ?i.cover,
    ?i.backdrop,
    ?i.wideImage,
    for (final p in playlistsOf(i)) ?MediaItem(p.cast<String, dynamic>()).cover,
  }.toList();

  /// Kept art is saved this wide: sharp anywhere on a phone, or across a
  /// computer's window.
  static String _artUrl(Jellyfin jf, (String, String, String) a) =>
      jf.imageUrl(a, maxWidth: isPhone ? 1200 : 2560);

  /// Starts again what didn't finish: cut off when the app closed, or by
  /// the network going (called when the server answers again).
  void resume(Jellyfin jf) {
    _load();
    for (final d in _all.values) {
      final id = d.item.id;
      if (_tooMuch.contains(id)) continue;
      if (d.done || id == _running || _queue.any((q) => q.$2 == id)) continue;
      if (_iosChannel != null) {
        // iOS keeps the ones it has (and their progress) and starts the rest.
        if (!_sent.contains(id)) _toIos(jf, d);
        continue;
      }
      d
        ..bytes = 0
        ..failed = false;
      _queue.add((jf, id));
    }
    _next();
  }

  void _toIos(Jellyfin jf, Download d) {
    _sent.add(d.item.id);
    _iosChannel!
        .invokeMethod<void>('start', {
          'id': d.item.id,
          'name': d.item.title,
          'url': '${jf.baseUrl}/Items/${d.item.id}/Download',
          'headers': jf.headers,
          'to': fileFor(d.item.id).path,
          'cellular': cellular,
        })
        .catchError((Object e) {
          _sent.remove(d.item.id);
          log('[downloads] could not start ${d.item.name}: $e');
        });
  }

  Future<void> _fromIos(MethodCall call) async {
    final args = (call.arguments as Map).cast<String, Object?>();
    final d = _all[args['id']];
    if (d == null) return; // deleted meanwhile
    switch (call.method) {
      case 'progress':
        d.bytes = args['bytes'] as int? ?? d.bytes;
        final total = args['total'] as int? ?? -1;
        d.total = total > 0 ? total : null;
      case 'done':
        _sent.remove(d.item.id);
        final f = fileFor(d.item.id);
        d
          ..done = true
          ..total = null
          ..bytes = f.existsSync() ? f.lengthSync() : d.bytes;
        log('[downloads] saved ${d.item.name} (${d.bytes} bytes)');
        _save();
      case 'failed':
        _sent.remove(d.item.id);
        log('[downloads] ${d.item.name} failed: ${args['error']}');
        if (args['tooMuch'] == true) _tooMuch.add(d.item.id);
        // Waiting again: it starts over when the server answers.
        d
          ..bytes = 0
          ..total = null;
        _save();
    }
    notifyListeners();
  }

  /// Deletes a download, or stops one on its way.
  void remove(String id) {
    _load();
    final gone = _all.remove(id);
    _tooMuch.remove(id);
    // Its pictures, unless another download shows them (an album's songs).
    if (gone != null && ImageStore.used) {
      final still = {for (final d in _all.values) ..._art(d.item)};
      imageStore.forget([
        for (final a in _art(gone.item))
          if (!still.contains(a)) '/Items/${a.$1}/Images/${a.$2}?tag=${a.$3}',
      ]);
    }
    _queue.removeWhere((q) => q.$2 == id);
    if (_running == id) {
      _http?.close(force: true); // the transfer stops and cleans up
    }
    // (Asked for before Honu last closed counts too.)
    if (_sent.remove(id) || (gone != null && !gone.done)) {
      _iosChannel?.invokeMethod<void>('cancel', {'id': id});
    }
    for (final f in [
      fileFor(id),
      File('${fileFor(id).path}.part'),
      _lyricsFile(id),
      // The second name iPhones play it by (AppDelegate.swift, playable):
      // left there, the song would keep its space.
      if (Platform.isIOS)
        for (final kind in ['flac', 'm4a', 'wav', 'aiff', 'caf', 'aac', 'mp3'])
          File('${Directory.systemTemp.path}/${fileName(id)}.$kind'),
    ]) {
      try {
        if (f.existsSync()) f.deleteSync();
      } on FileSystemException {
        // Already gone.
      }
    }
    _save();
    notifyListeners();
  }

  Future<void> _next() async {
    if (_running != null || _queue.isEmpty) return;
    final (jf, id) = _queue.removeAt(0);
    final d = _all[id];
    if (d == null) return _next();
    _running = id;
    try {
      await _fetch(jf, d);
      if (_all[id] == d) {
        d.done = true;
        d.total = null;
        log('[downloads] saved ${d.item.name} (${d.bytes} bytes)');
      }
    } on Object catch (e) {
      log('[downloads] ${d.item.name} failed: $e');
      // Left in the list, not done: [resume] tries again.
      d.failed = true;
      d.total = null;
      d.bytes = 0;
      if (e is TooMuch) _tooMuch.add(id);
    }
    _running = null;
    _save();
    notifyListeners();
    unawaited(_next());
  }

  Future<void> _fetch(Jellyfin jf, Download d) async {
    final to = fileFor(d.item.id), part = File('${to.path}.part');
    final http = _http = HttpClient();
    try {
      final req = await http.getUrl(
        Uri.parse('${jf.baseUrl}/Items/${d.item.id}/Download'),
      );
      jf.headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode >= 400) {
        throw HttpException('download -> ${res.statusCode}');
      }
      d.total = res.contentLength > 0 ? res.contentLength : null;
      await part.parent.create(recursive: true);
      var shown = DateTime.now();
      // Nothing for 20 s (the network went): it fails, and starts again
      // when the server answers, instead of sitting there. Piped, so a full
      // disk stops it at once.
      await atMost(res.timeout(const Duration(seconds: 20)), mostToSave)
          .map((chunk) {
            d.bytes += chunk.length;
            // A few updates a second: enough for the bar.
            if (DateTime.now().difference(shown).inMilliseconds > 250) {
              shown = DateTime.now();
              notifyListeners();
            }
            return chunk;
          })
          .pipe(part.openWrite());
      if (_all[d.item.id] != d) return; // removed meanwhile
      await part.rename(to.path);
    } finally {
      // Not left on a disk it may have filled.
      if (part.existsSync()) part.deleteSync();
      http.close();
      _http = null;
    }
  }
}

/// This device's downloads. (Tests put one in a temporary folder here.)
Downloads downloads = Downloads();

/// "4.2 GB", "140 MB", "312 KB".
String byteSize(int bytes) => bytes >= 1e9
    ? '${(bytes / 1e9).toStringAsFixed(1)} GB'
    : bytes >= 1e6
    ? '${(bytes / 1e6).round()} MB'
    : '${(bytes / 1e3).round()} KB';
