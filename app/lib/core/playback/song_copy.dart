import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../files.dart' show atMost;
import '../home_dir.dart';
import '../log.dart';

/// A song as it arrives from the server, in pieces, kept on disk while it's
/// open. The engine reads it from [address], on this computer. Jumping in a
/// FLAC takes it up to 17 looks around the file: away from home, asking the
/// server each time took 1 to 13 seconds. Here most of them are already in,
/// and the pieces it's waiting for are fetched before the rest.
class SongCopy {
  SongCopy._(this._from, this._headers, this._piece);

  /// Opens the song at [from]. Null when it can't be kept (the server can't
  /// send pieces, or it's a recording too big for the disk): play it direct.
  static Future<SongCopy?> open(
    Uri from,
    Map<String, String> headers, {
    Directory? folder,
    int piece = 256 << 10,
  }) async {
    final copy = SongCopy._(from, headers, piece);
    try {
      return await copy._open(folder ?? _songs) ? copy : null;
    } on Object catch (e) {
      log('[music] no copy of the song: ${e.runtimeType}');
      await copy.close();
      return null;
    }
  }

  static final _songs = Directory('$homeDir/.cache/honu/songs');
  static bool _tidied = false;

  final Uri _from;
  final Map<String, String> _headers;
  final int _piece;
  final _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..autoUncompress = false;
  // Only the engine is told it: other programs here can't guess it.
  final _path =
      '/${List.generate(32, (_) => Random.secure().nextInt(16).toRadixString(16)).join()}';
  late final HttpServer _server;
  File? _file;
  RandomAccessFile? _disk;
  late final int _size;
  late final List<bool> _have;
  final _asked = <int>{};

  /// The pieces the engine's waiting for, and where it last read.
  final _waiting = <int>[];
  int _reading = 0;
  var _news = Completer<void>();
  bool _closed = false;

  Uri get address => Uri.parse('http://127.0.0.1:${_server.port}$_path');

  Future<bool> _open(Directory folder) async {
    if (!_tidied) {
      _tidied = true; // left by a Honu that was shut down mid-song
      await folder.delete(recursive: true).catchError((Object _) => folder);
    }
    final res = await _ask(0);
    final size = int.tryParse(
      res.headers.value('content-range')?.split('/').last ?? '',
    );
    if (res.statusCode != 206 || size == null || size < 1 || size > 400 << 20) {
      await close();
      return false;
    }
    _size = size;
    _have = List.filled((size / _piece).ceil(), false);
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    await folder.create(recursive: true);
    _file = File('${folder.path}/${_path.substring(1)}');
    _disk = await _file!.open(mode: FileMode.write);
    _server.listen(_answer);
    _asked.add(0);
    for (var i = 0; i < 4; i++) {
      unawaited(_fetch(i == 0 ? res : null));
    }
    return true;
  }

  Future<HttpClientResponse> _ask(int i) async {
    final req = await _http.getUrl(_from);
    _headers.forEach(req.headers.set);
    req.headers.set('range', 'bytes=${i * _piece}-${(i + 1) * _piece - 1}');
    return req.close().timeout(const Duration(seconds: 10));
  }

  Future<void> _keep(int i, HttpClientResponse res) async {
    final bytes = BytesBuilder(copy: false);
    await atMost(
      res.timeout(const Duration(seconds: 10)),
      _piece,
    ).forEach(bytes.add);
    if (_closed) return;
    if (res.statusCode != 206 ||
        bytes.length != min(_piece, _size - i * _piece)) {
      throw HttpException('piece $i: ${res.statusCode}, ${bytes.length}');
    }
    _disk!
      ..setPositionSync(i * _piece)
      ..writeFromSync(bytes.takeBytes());
    _have[i] = true;
    _tell();
  }

  void _tell() {
    final news = _news;
    _news = Completer<void>();
    news.complete();
  }

  /// What to fetch next: what's waited for, newest first; the next few from
  /// where it's reading; the end (a jump looks there first); all the rest.
  int? get _next {
    final all = _have.length;
    final order = [
      ..._waiting.reversed,
      for (var n = 0; n < 4; n++) (_reading + n) % all,
      all - 1,
      for (var n = 4; n < all; n++) (_reading + n) % all,
    ];
    return order.where((i) => !_have[i] && !_asked.contains(i)).firstOrNull;
  }

  Future<void> _fetch([HttpClientResponse? first]) async {
    for (int? i; !_closed && (i = first == null ? _next : 0) != null;) {
      _asked.add(i!);
      try {
        await _keep(i, first ?? await _ask(i));
        _waiting.remove(i);
      } on Object catch (_) {
        // The connection dropped: again in a moment.
        if (!_closed) await Future<void>.delayed(const Duration(seconds: 1));
      }
      first = null;
      _asked.remove(i);
    }
  }

  Future<void> _answer(HttpRequest r) async {
    final res = r.response;
    try {
      if (r.uri.path != _path) {
        res.statusCode = 404;
        return await res.close();
      }
      final m = RegExp(r'bytes=(\d+)-(\d*)')
          .firstMatch(r.headers.value('range') ?? '');
      var at = m == null ? 0 : int.parse(m[1]!);
      final end = min(_size, (int.tryParse(m?[2] ?? '') ?? _size - 1) + 1);
      if (at >= end) {
        res.statusCode = 416;
        res.headers.set('content-range', 'bytes */$_size');
        return await res.close();
      }
      res
        ..statusCode = m == null ? 200 : 206
        ..contentLength = end - at
        ..bufferOutput = false;
      res.headers.set('accept-ranges', 'bytes');
      if (m != null) {
        res.headers.set('content-range', 'bytes $at-${end - 1}/$_size');
      }
      while (at < end) {
        final i = at ~/ _piece;
        _reading = i;
        while (!_have[i]) {
          if (_closed) return;
          if (!_waiting.contains(i)) _waiting.add(i);
          await _news.future;
        }
        if (_closed) return;
        _disk!.setPositionSync(at);
        // Small: the engine often leaves after a look.
        final part = _disk!.readSync(
          min(32 << 10, min(end, (i + 1) * _piece) - at),
        );
        at += part.length;
        res.add(part);
        await res.flush();
      }
      await res.close();
    } on Object catch (_) {
      // The engine hung up, to look elsewhere.
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _http.close(force: true);
    _tell();
    final disk = _disk;
    if (disk == null) return;
    try {
      await _server.close(force: true);
      await disk.close();
      await _file!.delete();
    } on Object catch (e) {
      log('[music] a song’s copy stayed: ${e.runtimeType}');
    }
  }
}
