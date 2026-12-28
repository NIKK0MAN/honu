// Jellyfin's SyncPlay, as watch parties use it. The
// server keeps a group's videos in step: a pause or seek from anyone becomes
// a command for everyone, to carry out at the same moment ("When", on the
// server's clock); it waits for anyone loading or buffering (Ready /
// Buffering) before playing on.
import 'dart:async';

import '../jellyfin/jellyfin_client.dart';
import '../jellyfin/live.dart';
import '../log.dart';

/// What the group's queue is now: its songs (films, episodes), which one
/// plays and from where.
typedef SyncQueue = ({
  List<({String itemId, String playlistItemId})> items,
  int index,
  Duration start,
  bool playing,
});

/// A command to carry out at [at] (this device's clock): Unpause, Pause,
/// Seek or Stop, at [position] of [playlistItemId]. [forJoin]: the server's
/// own pause as someone joins, which nobody asked for.
typedef SyncCommand = ({
  bool forJoin,
  String kind,
  DateTime at,
  Duration position,
  String playlistItemId,
});

/// The time a party goes by (a test's own clock there).
DateTime Function() partyNow = DateTime.now;

class SyncPlay {
  SyncPlay(this.jf, Stream<RemoteCommand> messages) {
    _sub = messages.listen(_message);
  }

  final Jellyfin jf;
  late final StreamSubscription<RemoteCommand> _sub;

  /// The group we're in (null: none).
  String? groupId;
  SyncQueue? queue;

  final _queues = StreamController<SyncQueue>.broadcast();
  final _commands = StreamController<SyncCommand>.broadcast();

  /// A new queue or playing item (also on joining).
  Stream<SyncQueue> get queues => _queues.stream;
  Stream<SyncCommand> get commands => _commands.stream;

  Completer<String>? _joining;

  /// When someone else last joined, until the server's pause for it.
  DateTime? _joined;
  Timer? _ping;

  /// The server's clock minus this one's, and the round trip (for Ping).
  Duration _offset = Duration.zero;
  Duration _rtt = Duration.zero;
  Duration get roundTrip => _rtt;

  /// From asking for a queue to its "play": there, back, "ready", and the
  /// half second the server leaves for it to reach everyone.
  Duration get startsIn => const Duration(milliseconds: 500) + _rtt * 1.5;

  /// This device's moment for a time on the server's clock.
  DateTime localOf(DateTime server) => server.subtract(_offset);
  DateTime get serverNow => partyNow().toUtc().add(_offset);

  /// Measures the clocks' difference: the best of a few round trips.
  Future<void> syncClock() async {
    Duration? best;
    for (var i = 0; i < 4; i++) {
      try {
        final t0 = partyNow().toUtc();
        final t = await jf.serverTime();
        final t3 = partyNow().toUtc();
        final rtt = t3.difference(t0) - t.sent.difference(t.received);
        if (best == null || rtt < best) {
          best = rtt;
          _rtt = rtt;
          _offset = Duration(
            microseconds:
                (t.received.difference(t0).inMicroseconds +
                    t.sent.difference(t3).inMicroseconds) ~/
                2,
          );
        }
      } on Object catch (e) {
        log('[syncplay] clock: $e');
      }
    }
  }

  /// Starts a group and waits for the server to put us in it.
  Future<String> create(String name) async {
    await syncClock();
    _ignored = false;
    return _await(() => jf.syncPlay('New', {'GroupName': name}));
  }

  /// Joins [id] and waits until we're in. The server has paused everyone to
  /// wait for us: they play on at once, and we catch up by ourselves.
  Future<String> join(String id) async {
    await syncClock();
    final group = await _await(() => jf.syncPlay('Join', {'GroupId': id}));
    _ignored = true;
    await _ask('SetIgnoreWait', {'IgnoreWait': true});
    return group;
  }

  /// The group doesn't wait for this device (it joined).
  bool _ignored = false;

  /// A host who had to join again: waited for from here on, as before.
  Future<void> waitForMe() async {
    if (!_ignored) return;
    _ignored = false;
    await _ask('SetIgnoreWait', {'IgnoreWait': false});
  }

  Future<String> _await(Future<void> Function() ask) async {
    final done = _joining = Completer<String>();
    done.future.ignore(); // a refusal can come before we wait for it
    final String id;
    try {
      await ask();
      id = await done.future.timeout(const Duration(seconds: 10));
    } on Object {
      // The server may have made the group even so: don't leave it behind.
      _joining = null;
      await cleanUp();
      rethrow;
    }
    _ping?.cancel();
    // At once: until it knows our line, the server takes it for a slow one
    // and has everyone wait longer.
    await _pingNow();
    _ping = Timer.periodic(const Duration(seconds: 10), (_) => _pingNow());
    return id;
  }

  /// Leaves any group this device is in, known or not: a group left from
  /// a failed start, or from a run that quit or crashed, would otherwise
  /// stay open on the server under this device.
  Future<void> cleanUp() async {
    try {
      await jf.syncPlay('Leave');
    } on Object {
      // Not in one, or no SyncPlay: nothing to clean.
    }
  }

  Future<void> leave() async {
    if (groupId == null) return;
    _out();
    try {
      await jf.syncPlay('Leave');
    } on Object catch (e) {
      log('[syncplay] leave: $e');
    }
  }

  void _out() {
    groupId = null;
    queue = null;
    _ping?.cancel();
  }

  static int _ticks(Duration d) => d.inMicroseconds * 10;

  /// The group plays [ids] from [index], [start] into it.
  Future<void> setQueue(List<String> ids, int index, Duration start) =>
      jf.syncPlay('SetNewQueue', {
        'PlayingQueue': ids,
        'PlayingItemPosition': index,
        'StartPositionTicks': _ticks(start),
      });

  Future<void> pause() => _ask('Pause');
  Future<void> unpause() => _ask('Unpause');
  Future<void> seek(Duration to) => _ask('Seek', {'PositionTicks': _ticks(to)});

  /// The item ended: on to the next (the server takes it once for all).
  Future<void> next(String playlistItemId) =>
      _ask('NextItem', {'PlaylistItemId': playlistItemId});

  /// Loaded and waiting ([buffering] false), or buffering, at [position].
  Future<void> state(
    String playlistItemId,
    Duration position, {
    required bool playing,
    bool buffering = false,
  }) => _ask(buffering ? 'Buffering' : 'Ready', {
    'When': serverNow.toIso8601String(),
    'PositionTicks': _ticks(position),
    'IsPlaying': playing,
    'PlaylistItemId': playlistItemId,
  });

  Future<void> _ask(String what, [Map<String, Object?>? body]) async {
    if (groupId == null) return;
    try {
      await jf.syncPlay(what, body);
    } on Object catch (e) {
      log('[syncplay] $what: $e');
    }
  }

  Future<void> _pingNow() => _ask('Ping', {'Ping': _rtt.inMilliseconds});

  void _message(RemoteCommand m) {
    try {
      _take(m);
    } on Object catch (e) {
      log('[syncplay] an odd message: $e');
    }
  }

  void _take(RemoteCommand m) {
    final d = m.data;
    if (m.type == 'SyncPlayCommand') {
      if (d['GroupId'] != groupId) return;
      final kind = d['Command'] as String? ?? '', joined = _joined;
      _joined = null;
      _commands.add((
        forJoin:
            kind == 'Pause' &&
            joined != null &&
            partyNow().difference(joined) < const Duration(seconds: 3),
        kind: kind,
        at: localOf(DateTime.parse(d['When'] as String)),
        position: fromTicks(d['PositionTicks']),
        playlistItemId: d['PlaylistItemId'] as String? ?? '',
      ));
      return;
    }
    if (m.type != 'SyncPlayGroupUpdate') return;
    final data = d['Data'];
    switch (d['Type']) {
      case 'GroupJoined' when data is Map:
        groupId = data['GroupId'] as String? ?? d['GroupId'] as String?;
        if (groupId != null) _joining?.complete(groupId!);
        _joining = null;
      case 'UserJoined':
        _joined = partyNow();
      case 'GroupLeft' || 'NotInGroup' || 'GroupDoesNotExist':
        _joining?.completeError(StateError('${d['Type']}'));
        _joining = null;
        if (groupId != null) _out();
      case 'PlayQueue' when data is Map:
        final q = (
          items: [
            for (final i in (data['Playlist'] as List? ?? const []).cast<Map>())
              (
                itemId: i['ItemId'] as String,
                playlistItemId: i['PlaylistItemId'] as String,
              ),
          ],
          index: data['PlayingItemIndex'] as int? ?? 0,
          start: fromTicks(data['StartPositionTicks']),
          playing: data['IsPlaying'] == true,
        );
        // A new group's first word is the queue with nothing picked yet
        // (index -1): the pick follows at once.
        if (q.index < 0) return;
        queue = q;
        _queues.add(q);
    }
  }

  /// The playing item's id, if any.
  String? get itemId {
    final q = queue;
    if (q == null || q.items.isEmpty) return null;
    return q.items[q.index.clamp(0, q.items.length - 1)].itemId;
  }

  /// Something follows the playing item (past the last, the server does
  /// nothing when asked for the next).
  bool get hasNext => switch (queue) {
    final q? => q.index + 1 < q.items.length,
    _ => false,
  };

  /// The playing item's playlist id, if any.
  String? get playlistItemId {
    final q = queue;
    if (q == null || q.items.isEmpty) return null;
    return q.items[q.index.clamp(0, q.items.length - 1)].playlistItemId;
  }

  Future<void> close() async {
    await leave();
    await _sub.cancel();
  }
}
