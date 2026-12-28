// Pictures from the server kept on this device, so pages open with their
// art (no download again each launch) and it's there offline. Two places:
// - the cache: whatever was shown, up to [ImageStore.limit]; the
//   least lately used go first. Settings can clear it.
// - kept art: a downloaded item's pictures, beside its download, never
//   cleared with the cache (gone when the download is).
// A file's name is its picture's (item, kind, tag) then its exact address,
// so offline any size of the right picture stands in.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' show max;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'downloads.dart';
import 'files.dart' show atMost;
import 'home_dir.dart';
import 'log.dart';

/// The server answered, without a picture.
class NoSuchPicture extends HttpException {
  const NoSuchPicture(super.message, {super.uri});
}

class ImageStore {
  ImageStore({this.cacheFolder, this.keptFolder});
  final String? cacheFolder, keptFolder; // tests: temporary folders

  /// Every device; widget tests load pictures from the network as before
  /// (no real files under fake time).
  static final used = !Platform.environment.containsKey('FLUTTER_TEST');

  static final _phone = Platform.isIOS || Platform.isAndroid;

  /// A computer or the TV box has room for more than a phone.
  static final limit = (_phone ? 500 : 2000) * 1000 * 1000;

  Directory get cacheDir => Directory(
    cacheFolder ??
        (_phone ? '$homeDir/Caches/Images' : '$homeDir/.cache/honu/images'),
  );
  Directory get keptDir => Directory(keptFolder ?? '${downloads.dir.path}/Art');

  int? _size; // the cache's bytes, counted once
  HttpClient _http = _client();
  static HttpClient _client() => HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    // Kept between scrolls: a new connection costs an extra trip there
    // and back (a quarter second away from home).
    ..idleTimeout = const Duration(minutes: 1);

  /// FNV-1a, 64 bit, in hex: a name that's the same every run.
  static String _hash(String s) {
    var h = 0xcbf29ce484222325;
    for (final b in s.codeUnits) {
      h ^= b;
      h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return h.toUnsigned(64).toRadixString(16);
  }

  /// The picture's name without its size or server: its item, kind and
  /// tag.
  static String _group(Uri u) {
    final at = u.path.indexOf('/Items/');
    return _hash(
      '${u.path.substring(at < 0 ? 0 : at)}?${u.queryParameters['tag'] ?? ''}',
    );
  }

  /// Without its server's address: a server reached at home or away
  /// shows the same pictures.
  static String _name(String url) {
    final u = Uri.parse(url);
    final at = u.path.indexOf('/Items/');
    return '${_group(u)}-${_hash('${u.path.substring(at < 0 ? 0 : at)}?${u.query}')}';
  }

  File _in(Directory d, String url) => File('${d.path}/${_name(url)}');

  /// Any file of the same picture in [d] (another size), or null.
  File? _any(Directory d, String url) {
    final g = '${_group(Uri.parse(url))}-';
    try {
      for (final f in d.listSync().whereType<File>()) {
        if (f.uri.pathSegments.last.startsWith(g)) return f;
      }
    } on FileSystemException {
      // No folder yet.
    }
    return null;
  }

  /// As [_any], without holding up the page: a cache is thousands of files.
  /// [size]: only one of that many bytes.
  static Future<File?> _other(Directory d, String url, {int? size}) async {
    final g = '${_group(Uri.parse(url))}-';
    try {
      await for (final f in d.list()) {
        if (f is! File || !f.uri.pathSegments.last.startsWith(g)) continue;
        if (size == null ? _whole(f) : f.statSync().size == size) return f;
      }
    } on FileSystemException {
      // No folder yet.
    }
    return null;
  }

  /// The sizes of each picture seen since Honu opened: a bigger one does for
  /// a smaller (the window got narrow: the same pictures, smaller).
  final _sizes = <String, Map<int, String>>{};

  /// [url]'s file, or that of the same picture a bit bigger.
  File? _cached(String url) {
    final hit = _in(cacheDir, url);
    if (_whole(hit)) return hit;
    final width = _width(url);
    if (width == null) return null;
    for (final MapEntry(key: w, value: u) in {
      ...?_sizes[pictureOf(url)],
    }.entries) {
      // Much bigger costs more to decode than it saves.
      if (w <= width || w > width * 4) continue;
      final f = _in(cacheDir, u);
      if (_whole(f)) return f;
    }
    return null;
  }

  /// There, and not left empty (an older Honu's, cut off as it saved).
  static bool _whole(File f) {
    final s = f.statSync();
    return s.type == FileSystemEntityType.file && s.size > 0;
  }

  int _writing = 0;

  /// All of [data] at [f] or nothing, however it's cut off (a full disk,
  /// Honu closed). The name on the way is no picture's.
  Future<void> _write(File f, Uint8List data) async {
    await f.parent.create(recursive: true);
    final next = File(
      '${f.parent.path}/new${_writing++}-${f.uri.pathSegments.last}',
    );
    try {
      await next.writeAsBytes(data);
      await next.rename(f.path);
    } on FileSystemException {
      try {
        await next.delete();
      } on FileSystemException {
        // Never made.
      }
      rethrow;
    }
  }

  /// [url]'s file held [data], which is no picture: it goes, to be asked
  /// for again.
  Future<void> _broken(String url, Uint8List data) async {
    for (final d in [cacheDir, keptDir]) {
      final f = await _other(d, url, size: data.length);
      try {
        await f?.delete();
      } on FileSystemException {
        // Gone meanwhile.
      }
    }
  }

  static int? _width(String url) =>
      int.tryParse(Uri.parse(url).queryParameters['maxWidth'] ?? '');

  /// The picture at [url]: from the cache, kept art, or the server (then
  /// cached); with no server, any size of it on this device.
  Future<Uint8List> bytes(String url, Map<String, String> headers) async {
    final hit = _in(cacheDir, url), width = _width(url);
    if (_cached(url) case final f?) {
      if (width != null && f.path == hit.path) {
        (_sizes[pictureOf(url)] ??= {})[width] = url;
      }
      unawaited(_touch(f));
      return f.readAsBytes();
    }
    if (await _other(keptDir, url) case final kept?) return kept.readAsBytes();
    try {
      final data = await _fetch(url, headers);
      if (width != null) (_sizes[pictureOf(url)] ??= {})[width] = url;
      unawaited(_put(hit, data));
      return data;
    } on NoSuchPicture {
      rethrow; // the server says so: no size of it to look for
    } on Object {
      if (await _other(cacheDir, url) case final f?) return f.readAsBytes();
      rethrow;
    }
  }

  Future<Uint8List> _fetch(String url, Map<String, String> headers) async {
    const wait = Duration(seconds: 30);
    final http = _http;
    final HttpClientResponse res;
    final b = BytesBuilder(copy: false);
    try {
      final req = await http.getUrl(Uri.parse(url));
      // Jellyfin gives pictures without a sign-in: the key isn't sent to
      // whatever has the server's address on someone else's network.
      if (!url.contains('/Images/')) headers.forEach(req.headers.set);
      res = await req.close().timeout(wait);
      await atMost(res.timeout(wait), 64 << 20).forEach(b.add);
    } on Object {
      // Its connections may be dead (airplane mode): new ones next time.
      // Pictures still coming on the old ones finish by themselves.
      if (identical(http, _http)) {
        http.close();
        _http = _client();
      }
      rethrow;
    }
    if (res.statusCode >= 400) {
      final what = 'image -> ${res.statusCode}', uri = Uri.parse(url);
      // Busy or down (perhaps a proxy's answer) says nothing of the picture.
      throw res.statusCode >= 500 || res.statusCode == 429
          ? HttpException(what, uri: uri)
          : NoSuchPicture(what, uri: uri);
    }
    final data = b.takeBytes();
    await _refuseHuge(data);
    return data;
  }

  /// A few KB can say they're billions of pixels, and decode to gigabytes.
  static Future<void> _refuseHuge(Uint8List data) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(data);
    try {
      final d = await ui.ImageDescriptor.encoded(buffer);
      final pixels = d.width * d.height;
      d.dispose();
      if (pixels > 50000000) throw NoSuchPicture('image of $pixels pixels');
    } on NoSuchPicture {
      rethrow;
    } on Object {
      // No picture: showing it fails, as ever.
    } finally {
      buffer.dispose();
    }
  }

  Future<void> _touch(File f) async {
    try {
      await f.setLastModified(DateTime.now()); // used lately: kept longer
    } on FileSystemException {
      // Gone meanwhile.
    }
  }

  Future<void> _put(File f, Uint8List data) async {
    try {
      await _write(f, data);
      // Counted once from disk (this one in it), then kept up.
      // Off the screen's thread: there can be thousands of files.
      if (_tidying) {
        if (_size case final s?) _size = s + data.length;
        return;
      }
      _tidying = true;
      try {
        final dir = cacheDir.path;
        if (_size case final s?) {
          _size = s + data.length;
        } else {
          final counted = await Isolate.run(() => _count(dir));
          _size ??= counted;
        }
        final before = _size!;
        if (before > limit) {
          final most = limit * 0.9;
          final after = await Isolate.run(() => _trim(dir, most));
          // Saved or cleared meanwhile, too.
          _size = max(0, after + _size! - before);
        }
      } finally {
        _tidying = false;
      }
    } on FileSystemException catch (e) {
      log('[images] could not cache: ${e.message}');
    }
  }

  bool _tidying = false;

  static int _count(String dir) {
    try {
      return Directory(dir)
          .listSync()
          .whereType<File>()
          .fold(0, (sum, f) => sum + f.lengthSync());
    } on FileSystemException {
      return 0;
    }
  }

  /// The least lately used go until [dir] holds [most] bytes; what it holds
  /// then.
  static int _trim(String dir, double most) {
    final files = [
      for (final f in Directory(dir).listSync().whereType<File>())
        (f, f.statSync()),
    ]..sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    var size = files.fold(0, (sum, f) => sum + f.$2.size);
    for (final (f, stat) in files) {
      if (size <= most) break;
      try {
        f.deleteSync();
        size -= stat.size;
      } on FileSystemException {
        // Gone meanwhile (cleared).
      }
    }
    return size;
  }

  @visibleForTesting
  static int trimForTest(String dir, double most) => _trim(dir, most);

  /// How much the cache holds (Settings).
  int get cacheBytes => _size ??= _count(cacheDir.path);

  /// Empties the cache (kept art stays).
  void clear() {
    try {
      if (cacheDir.existsSync()) cacheDir.deleteSync(recursive: true);
    } on FileSystemException catch (e) {
      log('[images] could not clear: ${e.message}');
    }
    _size = 0; // what's on screen stays until it's left
  }

  final _keeping = <String>{};

  /// Saves [url] as kept art (a download's), whatever's cached.
  Future<void> keep(String url, Map<String, String> headers) async {
    final f = _in(keptDir, url);
    // An album's songs share a cover: fetched once.
    if (_whole(f) || !_keeping.add(f.path)) return;
    try {
      await _write(f, await _fetch(url, headers));
    } on Object catch (e) {
      log('[images] could not keep art: $e');
    } finally {
      _keeping.remove(f.path);
    }
  }

  /// Deletes the kept art of these pictures (any size).
  void forget(Iterable<String> urls) {
    for (final url in urls) {
      for (File? f; (f = _any(keptDir, url)) != null;) {
        f!.deleteSync();
      }
    }
  }
}

/// This device's pictures.
final imageStore = ImageStore();

/// A picture's address without its size.
String pictureOf(String url) => url.split('&maxWidth=').first;

/// A picture from the server, through the store: kept on disk, or [fresh]
/// from the server each time (its address stays when the picture changes).
ImageProvider serverImage(
  String url,
  Map<String, String>? headers, {
  bool fresh = false,
}) => ImageStore.used
    ? StoredImage(url, headers ?? const {}, fresh: fresh)
    : NetworkImage(url, headers: headers);

/// A picture from [ImageStore] (for Image's image).
@immutable
class StoredImage extends ImageProvider<StoredImage> {
  const StoredImage(this.url, this.headers, {this.fresh = false});
  final bool fresh;
  final String url;
  final Map<String, String> headers;

  @override
  Future<StoredImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    StoredImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _codec(key, decode),
    scale: 1,
    debugLabel: url,
  );

  Future<ui.Codec> _codec(StoredImage key, ImageDecoderCallback decode) async {
    try {
      final data = await (fresh
          ? imageStore._fetch(url, headers)
          : imageStore.bytes(url, headers));
      try {
        return await decode(await ui.ImmutableBuffer.fromUint8List(data));
      } on Object {
        if (!fresh) await imageStore._broken(url, data);
        rethrow;
      }
    } on Object {
      // Asked for again next time it's shown, as NetworkImage does.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is StoredImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
