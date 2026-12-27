// A live line to the server. Honu tells Jellyfin it can be
// controlled, and your other devices (Honu, or other Jellyfin apps) send it
// commands over Jellyfin's WebSocket: play these songs, pause, skip, seek,
// stop. Reconnects by itself when the line drops.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
        scheme: base.scheme == 'https' ? 'wss' : 'ws',
        path: '${base.path}/socket',
        queryParameters: {'deviceId': jellyfin.deviceId},
      );
      final socket = await WebSocket.connect(
        url.toString(),
        headers: jellyfin.headers,
      ).timeout(const Duration(seconds: 15));
      if (_closed) {
        await socket.close();
        return;
      }
      // A line that dropped without a word is noticed within a minute.
      socket.pingInterval = const Duration(seconds: 30);
      _socket = socket;
      _tries = 0;
      log('[live] connected');
      socket.listen(
        _message,
        onDone: _lost,
        onError: (Object e) => _lost(),
        cancelOnError: true,
      );
    } on Object catch (e) {
      log('[live] $e');
      _lost();
    }
  }

  // shortcut: a message can be any size (Dart's WebSocket has no limit): only
  // the server you signed in to can send one. Limit it once Dart can.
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
