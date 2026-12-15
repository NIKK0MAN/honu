// Downloads to this device (PRD v2, Figma M14): films, episodes, songs and
// books saved as their original files, so they play or open offline. The
// list lives in a small JSON file beside them; the item's own record is kept
// so the Downloads page and the players need no server.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:material_ui/material_ui.dart';

import 'home_dir.dart';
import 'image_store.dart';
import 'jellyfin/jellyfin_client.dart';
import 'log.dart';

class Download {
  Download(this.item, {this.bytes = 0, this.done = false});
  final MediaItem item;
  int bytes; // the file's size (while downloading: so far)
  int? total; // while downloading, if the server says
  bool done;

  double? get progress =>
      done ? 1 : (total == null || total == 0 ? null : bytes / total!);
}

class Downloads extends ChangeNotifier {
  Downloads([this._folder]);
  final String? _folder; // tests: a temporary folder

  Directory get dir => Directory(_folder ?? '$homeDir/Downloads');
  File get _index => File('${dir.path}/downloads.json');
  File fileFor(String id) => File('${dir.path}/$id');

  final _all = <String, Download>{};
  bool _loaded = false;

  /// May use cellular data (Settings); off, downloads wait for Wi-Fi.
  /// iPhones only for now: elsewhere they go over whatever's there.
  bool cellular = true;

  /// iPhones hand downloads to iOS (ios/Runner/AppDelegate.swift), so they
  /// carry on locked or in the background; these are on their way there.
  static final _iosChannel = Platform.isIOS
      ? const MethodChannel('honu/download')
      : null;
  final _sent = <String>{};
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
        _all[d.item.id] = d;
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
      dir.createSync(recursive: true);
      _index.writeAsStringSync(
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

  /// The saved file for [id], once it has fully arrived.
  File? fileOf(String id) => of(id)?.done == true ? fileFor(id) : null;

  int get usedBytes => all.fold(0, (sum, d) => sum + d.bytes);

  /// Saves [items] (films, episodes, songs or books) to this device, one at
  /// a time in the order given. An album or a season: pass its tracks or
  /// episodes.
  void add(Jellyfin jf, List<MediaItem> items) {
    _load();
    for (final item in items) {
      if (_all.containsKey(item.id)) continue;
      _all[item.id] = Download(item);
      if (_iosChannel != null) {
        _toIos(jf, _all[item.id]!);
      } else {
        _queue.add((jf, item.id));
      }
      // Its pictures too, so it shows offline (phones keep them).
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

  static List<(String, String, String)> _art(MediaItem i) =>
      {?i.poster, ?i.cover, ?i.backdrop, ?i.wideImage}.toList();

  /// Kept art is saved this wide (sharp anywhere on a phone).
  static String _artUrl(Jellyfin jf, (String, String, String) a) =>
      jf.imageUrl(a, maxWidth: 1200);

  /// Starts again what didn't finish: cut off when the app closed, or by
  /// the network going (called when the server answers again).
  void resume(Jellyfin jf) {
    _load();
    for (final d in _all.values) {
      final id = d.item.id;
      if (d.done || id == _running || _queue.any((q) => q.$2 == id)) continue;
      if (_iosChannel != null) {
        // iOS keeps the ones it has (and their progress) and starts the rest.
        if (!_sent.contains(id)) _toIos(jf, d);
        continue;
      }
      d.bytes = 0;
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
    if (_sent.remove(id)) {
      _iosChannel?.invokeMethod<void>('cancel', {'id': id});
    }
    for (final f in [fileFor(id), File('${fileFor(id).path}.part')]) {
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
      // Left in the list, not done: the page offers to try again.
      d.total = null;
      d.bytes = 0;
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
      final sink = part.openWrite();
      var shown = DateTime.now();
      try {
        // Nothing for 20 s (the network went): it fails, and starts again
        // when the server answers, instead of sitting there.
        await for (final chunk in res.timeout(const Duration(seconds: 20))) {
          sink.add(chunk);
          d.bytes += chunk.length;
          // A few updates a second: enough for the bar.
          if (DateTime.now().difference(shown).inMilliseconds > 250) {
            shown = DateTime.now();
            notifyListeners();
          }
        }
      } finally {
        await sink.close();
      }
      if (_all[d.item.id] != d) {
        if (part.existsSync()) part.deleteSync(); // removed meanwhile
        return;
      }
      await part.rename(to.path);
    } finally {
      http.close();
      _http = null;
    }
  }
}

/// This device's downloads.
final downloads = Downloads();

/// "4.2 GB", "140 MB", "312 KB".
String byteSize(int bytes) => bytes >= 1e9
    ? '${(bytes / 1e9).toStringAsFixed(1)} GB'
    : bytes >= 1e6
    ? '${(bytes / 1e6).round()} MB'
    : '${(bytes / 1e3).round()} KB';
