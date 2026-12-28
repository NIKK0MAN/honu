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
  Download(
    this.item, {
    this.bytes = 0,
    this.done = false,
    this.server,
    String? user,
  }) : of = {user ?? '': item};

  /// As the person signed in saved it.
  MediaItem item;

  /// Who saved it (their id), each with the item as it was for them: how far
  /// they'd watched, their playlists. The file is shared. '': saved before
  /// that was kept, so it's everyone's.
  final Map<String, MediaItem> of;
  bool isFor(String? user) =>
      user == null || of.containsKey('') || of.containsKey(user);
  String? server; // whose it is; null: saved before that was kept
  int bytes; // the file's size (while downloading: so far)
  int? total; // while downloading, if the server says
  bool done;

  /// Why the last try stopped, in words; it's tried again by
  /// [Downloads.resume].
  String? problem;

  double? get progress =>
      done ? 1 : (total == null || total == 0 ? null : bytes / total!);
}

/// The disk hasn't the space for a download.
class NoRoom implements Exception {}

/// The server said no: trying again by itself won't help.
class _Refused extends HttpException {
  _Refused(this.status) : super('server said $status');
  final int status;
  String get words => switch (status) {
    401 => 'Sign in again',
    403 => 'Your server doesn’t allow it',
    _ => 'No longer on your server',
  };
  static bool has(int? status) => const {401, 403, 404}.contains(status);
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

  /// Everyone's; [all] and [of] give only what's for [user].
  final _all = <String, Download>{};

  /// Who's signed in. (Null, in tests of one person: everything.)
  String? user;

  /// [id] signed in: they see their own downloads. The [only] profile here
  /// takes over those saved before Honu kept whose they are.
  void signedIn(String? id, {bool only = false}) {
    _load();
    user = id;
    if (only &&
        id != null &&
        _all.values.any((d) => d.of.containsKey('')) &&
        _mine) {
      for (final d in _all.values) {
        if (d.of.remove('') case final i?) d.of.putIfAbsent(id, () => i);
      }
      _save();
    }
    _show();
    notifyListeners();
  }

  /// Each as [user] saved it.
  void _show() {
    for (final d in _all.values) {
      d.item = d.of[user] ?? d.of[''] ?? d.of.values.first;
    }
  }

  /// This profile leaves the device: its downloads go with it.
  void forget() {
    _load();
    removeAll([
      for (final d in _all.values)
        if (d.of.containsKey(user)) d.item.id,
    ]);
  }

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
    if (_index.existsSync()) {
      var damaged = false;
      try {
        for (final e in jsonDecode(_index.readAsStringSync()) as List) {
          try {
            final d = Download(
              MediaItem(((e as Map)['item'] as Map).cast<String, dynamic>()),
              bytes: e['bytes'] as int? ?? 0,
              done: e['done'] == true,
              server: e['server'] as String?,
              user: e['user'] as String?,
            );
            for (final MapEntry(:key, :value)
                in (e['others'] as Map? ?? const {}).entries) {
              d.of['$key'] = MediaItem((value as Map).cast<String, dynamic>());
            }
            if (isFileName(d.item.id)) _all[d.item.id] = d;
          } on Object {
            damaged = true; // this one only: the rest still load
          }
        }
      } on Object {
        damaged = true;
      }
      if (damaged) {
        // The next save writes over it: keep what it said.
        log('[downloads] the list is damaged; kept as downloads.damaged.json');
        try {
          _index.copySync('${dir.path}/downloads.damaged.json');
        } on FileSystemException {
          // Nothing more to do.
        }
      }
    }
    _show();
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

  /// Whether this Honu may change what's here. A second one open at the same
  /// time only reads: each would undo the other's list and files.
  bool get _mine {
    if (alone) return true;
    try {
      dir.createSync(recursive: true);
      final f = File('${dir.path}/lock').openSync(mode: FileMode.write);
      try {
        f.lockSync();
      } on FileSystemException catch (e) {
        // Held by another (macOS 35, Linux 11 or 13, Windows 33). Anything
        // else: a disk without locks, no reason to stop.
        if (const {35, 11, 13, 33}.contains(e.osError?.errorCode)) {
          f.closeSync();
          return false;
        }
      }
      _lock = f;
    } on FileSystemException catch (e) {
      log('[downloads] could not lock: ${e.message}');
    }
    alone = true;
    // The other may have changed the list since this one read it.
    if (_loaded) {
      final asked = _all.values.where((d) => d.problem == _twice).toList();
      _all.clear();
      _loaded = false;
      _load();
      for (final d in asked) {
        _all.putIfAbsent(d.item.id, () => d);
      }
    }
    return true;
  }

  /// No other Honu can have these files open (a phone, or a test's folder).
  @visibleForTesting
  late bool alone = isPhone || _folder != null;
  // Held open: closing it gives up the lock. The pragma keeps it in a release
  // build, which otherwise drops a field nothing reads, and the lock with it.
  @pragma('vm:entry-point')
  // ignore: unused_field
  RandomAccessFile? _lock;
  static const _twice = 'Honu is open twice';

  void _save() {
    if (!alone || _several) return;
    try {
      writeWhole(
        _index,
        jsonEncode([
          for (final d in _all.values)
            {
              'item': d.of.values.first.raw,
              if (d.of.keys.first != '') 'user': d.of.keys.first,
              if (d.of.length > 1)
                'others': {
                  for (final e in d.of.entries.skip(1)) e.key: e.value.raw,
                },
              'bytes': d.bytes,
              'done': d.done,
              'server': ?d.server,
            },
        ]),
      );
    } on FileSystemException catch (e) {
      log('[downloads] could not save the list: ${e.message}');
    }
  }

  /// Everything saved or on its way, newest first.
  List<Download> get all {
    _load();
    return _all.values.where((d) => d.isFor(user)).toList().reversed.toList();
  }

  Download? of(String id) {
    _load();
    final d = _all[id];
    return d != null && d.isFor(user) ? d : null;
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
  /// (Not one deleted by hand: online, it streams instead.)
  File? fileOf(String id) {
    if (of(id)?.done != true) return null;
    final f = fileFor(id);
    return f.existsSync() ? f : null;
  }

  int get usedBytes => all.fold(0, (sum, d) => sum + d.bytes);

  /// Saves [items] (films, episodes, songs or books) to this device, one at
  /// a time in the order given. An album or a season: pass its tracks or
  /// episodes, and the album as [from]. From a playlist ([from]): its songs
  /// remember it, so it shows offline as saved.
  void add(Jellyfin jf, List<MediaItem> items, {MediaItem? from}) {
    _load();
    final mine = _mine;
    for (final item in items) {
      if (from != null && !from.isPlaylist && item.albumId == from.id) {
        // The library's name for it: a file's own tag may say another.
        item.raw['Album'] = from.name;
      }
      if (from != null && from.isPlaylist) {
        final song = of(item.id)?.item ?? item;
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
      if (of(item.id) != null || !isFileName(item.id)) continue;
      if (_all[item.id] case final theirs?) {
        if (!mine) continue;
        // Someone else here has it: the one file does for both.
        theirs.of[jf.userId ?? ''] = theirs.item = item;
        if (theirs.done && fileFor(item.id).existsSync()) continue;
        if (_going(item.id)) continue;
        theirs
          ..done = false
          ..server = jf.serverId;
      } else {
        _all[item.id] = Download(item, server: jf.serverId, user: jf.userId);
      }
      if (!mine) {
        _all[item.id]!.problem = _twice;
        _again?.cancel();
        _again = Timer(_wait, () => resume(jf));
        continue;
      }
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

  /// On its way already, or waiting its turn.
  bool _going(String id) =>
      id == _running || _sent.contains(id) || _queue.any((q) => q.$2 == id);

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
    _again?.cancel();
    _again = null;
    if (!_mine) {
      if (_all.values.any((d) => d.problem == _twice)) {
        _again = Timer(_wait, () => resume(jf));
      }
      return;
    }
    for (final d in _all.values) {
      final id = d.item.id;
      if (_tooMuch.contains(id) || !d.isFor(jf.userId)) continue;
      // Another server's: it wouldn't know it.
      if (d.server != null && jf.serverId != null && d.server != jf.serverId) {
        continue;
      }
      if (d.done || _going(id)) continue;
      if (_iosChannel != null) {
        // iOS keeps the ones it has (and their progress) and starts the rest.
        _toIos(jf, d);
        continue;
      }
      d
        ..bytes = 0
        ..problem = null;
      _queue.add((jf, id));
    }
    _next();
  }

  /// Signed out: [jf]'s key has ended, so nothing more is asked with it.
  /// What's unfinished waits for the next sign-in.
  void stop(Jellyfin jf) {
    _ended = jf.token;
    _again?.cancel();
    _again = null;
    _queue.removeWhere((q) => q.$1.token == _ended);
    if (_runningKey == _ended) _http?.close(force: true);
  }

  String? _ended, _runningKey;

  Future<void> _toIos(Jellyfin jf, Download d) async {
    _sent.add(d.item.id);
    d.problem = null;
    try {
      await jf.makeSure();
      if (!_sent.contains(d.item.id)) return; // stopped meanwhile
      final said = await _iosChannel!.invokeMethod<Object?>('start', {
        'id': d.item.id,
        'name': d.item.title,
        'url': '${jf.baseUrl}/Items/${d.item.id}/Download',
        'headers': jf.headers,
        'to': fileFor(d.item.id).path,
        'cellular': cellular,
        'size': _size(d.item),
      });
      if (said == 'noRoom') {
        _sent.remove(d.item.id);
        d.problem = 'Not enough space';
        notifyListeners();
      }
    } on Object catch (e) {
      _sent.remove(d.item.id);
      log('[downloads] could not start ${d.item.name}: $e');
    }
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
        final status = args['status'] as int?;
        d
          ..bytes = 0
          ..total = null
          ..problem = _Refused.has(status) ? _Refused(status!).words : null;
        _save();
    }
    notifyListeners();
  }

  /// Deletes each of [ids], saving the list and telling the pages once.
  void removeAll(List<String> ids) {
    _several = true;
    try {
      ids.forEach(remove);
    } finally {
      _several = false;
    }
    _save();
    notifyListeners();
  }

  bool _several = false;

  @override
  void notifyListeners() {
    if (!_several) super.notifyListeners();
  }

  /// Deletes a download, or stops one on its way.
  void remove(String id) {
    _load();
    if (!_mine) {
      // The other Honu's to delete; only what was asked for here goes.
      if (_all[id]?.problem == _twice) _all.remove(id);
      notifyListeners();
      return;
    }
    final d = _all[id];
    if (d == null || !d.isFor(user)) return;
    if (user != null && d.of.length > 1 && d.of.remove(user) != null) {
      // Someone else here saved it too: it stays for them.
      _show();
      _save();
      notifyListeners();
      return;
    }
    if (d.done) {
      try {
        if (fileFor(id).existsSync()) fileFor(id).deleteSync();
      } on FileSystemException catch (e) {
        // Still open (Windows, while it plays): it stays listed, to delete
        // later, instead of taking space unseen.
        log('[downloads] could not delete it: ${e.message}');
        return;
      }
    }
    _all.remove(id);
    _tooMuch.remove(id);
    // Its pictures, unless another download shows them (an album's songs).
    if (ImageStore.used) {
      final still = {
        for (final d in _all.values)
          for (final i in d.of.values) ..._art(i),
      };
      try {
        imageStore.forget([
          for (final a in {for (final i in d.of.values) ..._art(i)})
            if (!still.contains(a)) '/Items/${a.$1}/Images/${a.$2}?tag=${a.$3}',
        ]);
      } on FileSystemException {
        // A picture left behind is no reason to keep the film.
      }
    }
    _queue.removeWhere((q) => q.$2 == id);
    if (_running == id) {
      _http?.close(force: true); // the transfer stops and cleans up
    }
    // (Asked for before Honu last closed counts too.)
    if (_sent.remove(id) || !d.done) {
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

  /// Tries again what failed, waiting longer each time.
  Timer? _again;
  static const _firstWait = Duration(seconds: 30);
  static const _longestWait = Duration(minutes: 10);
  Duration _wait = _firstWait;
  Jellyfin? _failed; // something since the queue last emptied

  Future<void> _next() async {
    if (_running != null) return;
    if (_queue.isEmpty) {
      // Nothing else may notice the network was gone (a laptop slept). Once
      // for all that failed: an album is one wait, not one a song.
      if (_failed case final jf?) {
        _failed = null;
        _again?.cancel();
        _again = Timer(_wait, () => resume(jf));
        _wait = _wait * 2 > _longestWait ? _longestWait : _wait * 2;
      }
      return;
    }
    final (jf, id) = _queue.removeAt(0);
    final d = _all[id];
    if (d == null) return _next();
    _running = id;
    _runningKey = jf.token;
    try {
      await _fetch(jf, d);
      if (_all[id] == d) {
        d.done = true;
        d.total = null;
        _wait = _firstWait;
        log('[downloads] saved ${d.item.name} (${d.bytes} bytes)');
      }
    } on Object catch (e) {
      log('[downloads] ${d.item.name} failed: $e');
      // Left in the list, not done: [resume] tries again.
      d.problem = switch (e) {
        NoRoom() => 'Not enough space',
        final _Refused e => e.words,
        _ => 'Didn’t finish',
      };
      d.total = null;
      d.bytes = 0;
      if (e is TooMuch) {
        _tooMuch.add(id);
      } else if (e is! _Refused && _all[id] == d && jf.token != _ended) {
        _failed = jf;
      }
    }
    _running = _runningKey = null;
    _save();
    notifyListeners();
    unawaited(_next());
  }

  /// Kept free on a computer's disk, which other things need too.
  static const _leftFree = 1 << 30;

  /// Free bytes where [dir] is, on a Mac or Linux; else null.
  // shortcut: not known on Windows, where a full disk stops the download
  // itself; ask PowerShell once that can be tried on one.
  Future<int?> Function(Directory dir) freeSpace = _freeSpace;
  static Future<int?> _freeSpace(Directory dir) async {
    if (!Platform.isMacOS && !Platform.isLinux) return null;
    try {
      final r = await Process.run('df', ['-Pk', dir.path]);
      final cells = '${r.stdout}'.trim().split('\n').last.split(RegExp(r'\s+'));
      final at = cells.indexWhere((c) => c.endsWith('%'));
      final kb = at < 1 ? null : int.tryParse(cells[at - 1]);
      return kb == null ? null : kb * 1024;
    } on Object {
      return null;
    }
  }

  /// The file's size by the server's record, for a reply that doesn't say.
  static int? _size(MediaItem i) => switch (i.raw['MediaSources']) {
    [{'Size': final int size}, ...] => size,
    _ => null,
  };

  Future<void> _fetch(Jellyfin jf, Download d) async {
    // Before the key goes anywhere: on another network, home's address can
    // be someone else's machine.
    await jf.makeSure();
    if (_all[d.item.id] != d) return; // removed meanwhile
    if (jf.token == _ended && _ended != null) {
      throw const HttpException('signed out');
    }
    final to = fileFor(d.item.id), part = File('${to.path}.part');
    final http = _http = HttpClient();
    try {
      final req = await http.getUrl(
        Uri.parse('${jf.baseUrl}/Items/${d.item.id}/Download'),
      );
      jf.headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (_Refused.has(res.statusCode)) throw _Refused(res.statusCode);
      // A hotel's sign-in page says 200 too.
      if (res.statusCode != 200 ||
          res.headers.contentType?.mimeType == 'text/html') {
        throw HttpException('download -> ${res.statusCode}, not the file');
      }
      d.total = res.contentLength > 0 ? res.contentLength : null;
      await part.parent.create(recursive: true);
      final free = await freeSpace(part.parent);
      if (free != null && (d.total ?? 0) > free - _leftFree) throw NoRoom();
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
      if (d.bytes == 0 || (d.total == null && d.bytes < (_size(d.item) ?? 0))) {
        throw const HttpException('cut off');
      }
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
