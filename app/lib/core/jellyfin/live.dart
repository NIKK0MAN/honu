// A live line to the server. Honu tells Jellyfin it can be
// controlled, and your other devices (Honu, or other Jellyfin apps) send it
// commands over Jellyfin's WebSocket: play these songs, pause, skip, seek,
// stop. Reconnects by itself when the line drops.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../log.dart';
import 'jellyfin_client.dart';

/// A command from another device: "Playstate" (Data: Command, and
/// SeekPositionTicks for a seek) or "Play" (Data: ItemIds, StartIndex,
/// StartPositionTicks, PlayCommand); or SyncPlay's (watch parties):
/// "SyncPlayCommand" and "SyncPlayGroupUpdate".
typedef RemoteCommand = ({String type, Map data});

class JellyfinLive {
  JellyfinLive(this.jellyfin);
  final Jellyfin jellyfin;

  final _commands = StreamController<RemoteCommand>.broadcast();
  Stream<RemoteCommand> get commands => _commands.stream;

  WebSocket? _socket;
  Timer? _keepAlive, _retry;
  bool _closed = false;
  int _tries = 0;

  void start() => _connect();

  Future<void> _connect() async {
    if (_closed) return;
    try {
      await jellyfin.reportCapabilities();
      final base = Uri.parse(jellyfin.baseUrl);
      final url = base.replace(
        path: '${base.path}/socket',
        queryParameters: {'deviceId': jellyfin.deviceId},
      );
      final (socket, line) = await _open(url);
      if (_closed) {
        await socket.close();
        return;
      }
      // A line that dropped without a word is noticed within a minute.
      socket.pingInterval = const Duration(seconds: 30);
      _socket = socket;
      log('[live] connected');
      socket.listen(
        (raw) {
          line.since = 0;
          _tries = 0; // a line that works
          _message(raw);
        },
        onDone: _lost,
        onError: (Object e) => _lost(),
        cancelOnError: true,
      );
    } on Object catch (e) {
      log('[live] $e');
      _lost();
    }
  }

  static final _http = HttpClient();

  /// As WebSocket.connect does, which has no limit on a message sent in many
  /// pieces. Without compression: a small one could unpack to gigabytes.
  Future<(WebSocket, _Line)> _open(Uri url) async {
    HttpClientRequest? asked;
    var late = false;
    Future<(WebSocket, _Line)> open() async {
      final req = asked = await _http.getUrl(url);
      if (late) req.abort();
      jellyfin.headers.forEach(req.headers.set);
      final random = Random.secure();
      req.headers
        ..set('Connection', 'Upgrade')
        ..set('Upgrade', 'websocket')
        ..set('Sec-WebSocket-Version', '13')
        ..set(
          'Sec-WebSocket-Key',
          base64Encode([for (var i = 0; i < 16; i++) random.nextInt(256)]),
        );
      final res = await req.close();
      final line = _Line(await res.detachSocket());
      if (late || res.statusCode != HttpStatus.switchingProtocols) {
        line.destroy();
        throw HttpException('live line -> ${res.statusCode}');
      }
      return (
        WebSocket.fromUpgradedSocket(
          line,
          serverSide: false,
          compression: CompressionOptions.compressionOff,
        ),
        line,
      );
    }

    return open().timeout(
      answerWithin,
      onTimeout: () {
        late = true;
        asked?.abort();
        throw TimeoutException('live line', answerWithin);
      },
    );
  }

  @visibleForTesting
  static Duration answerWithin = const Duration(seconds: 15);

  void _message(dynamic raw) {
    final Object? m;
    try {
      m = jsonDecode('$raw');
    } on FormatException {
      return;
    }
    if (m is! Map) return;
    final type = m['MessageType'], data = m['Data'];
    switch (type) {
      // The server asks for a keep-alive within this many seconds.
      case 'ForceKeepAlive':
        final seconds = (data is int ? data : 60).clamp(10, 300);
        _keepAlive?.cancel();
        _keepAlive = Timer.periodic(
          Duration(seconds: seconds ~/ 2),
          (_) => _send({'MessageType': 'KeepAlive'}),
        );
        _send({'MessageType': 'KeepAlive'});
      case final String type &&
              ('Playstate' ||
                  'Play' ||
                  'GeneralCommand' ||
                  'SyncPlayCommand' ||
                  'SyncPlayGroupUpdate')
          when data is Map:
        _commands.add((type: type, data: data));
    }
  }

  void _send(Map message) {
    try {
      _socket?.add(jsonEncode(message));
    } on Object {
      // A dropped line reconnects by itself.
    }
  }

  /// Tries again, waiting longer each time (up to a minute).
  void _lost() {
    _keepAlive?.cancel();
    _socket = null;
    if (_closed) return;
    _retry?.cancel();
    _retry = Timer(
      Duration(seconds: (2 << _tries.clamp(0, 5)).clamp(2, 60)),
      _connect,
    );
    _tries++;
  }

  void close() {
    _closed = true;
    _retry?.cancel();
    _keepAlive?.cancel();
    unawaited(_socket?.close());
    unawaited(_commands.close());
  }
}

/// The live line's connection, dropped when [most] bytes come without a
/// whole message: a server can send one without end.
class _Line extends StreamView<Uint8List> implements Socket {
  _Line(this._socket) : super(_socket);
  static const most = 16 << 20;
  final Socket _socket;
  int since = 0; // bytes since the last whole message

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _socket
      .map((part) {
        if ((since += part.length) > most) {
          destroy();
          throw const HttpException('a live message without end');
        }
        return part;
      })
      .listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );

  @override
  void add(List<int> data) => _socket.add(data);
  @override
  Future<void> addStream(Stream<List<int>> stream) => _socket.addStream(stream);
  @override
  Future<void> flush() => _socket.flush();
  @override
  Future<void> close() => _socket.close();
  @override
  Future<void> get done => _socket.done;
  @override
  void destroy() => _socket.destroy();

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _socket.addError(error, stackTrace);
  @override
  void write(Object? object) => _socket.write(object);
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      _socket.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => _socket.writeCharCode(charCode);
  @override
  void writeln([Object? object = '']) => _socket.writeln(object);
  @override
  Encoding get encoding => _socket.encoding;
  @override
  set encoding(Encoding to) => _socket.encoding = to;
  @override
  InternetAddress get address => _socket.address;
  @override
  InternetAddress get remoteAddress => _socket.remoteAddress;
  @override
  int get port => _socket.port;
  @override
  int get remotePort => _socket.remotePort;
  @override
  bool setOption(SocketOption option, bool enabled) =>
      _socket.setOption(option, enabled);
  @override
  Uint8List getRawOption(RawSocketOption option) =>
      _socket.getRawOption(option);
  @override
  void setRawOption(RawSocketOption option) => _socket.setRawOption(option);
}
