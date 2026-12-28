// Watch parties (Figma 09b, 16b, 16c, 16d). Only someone
// watching starts one (the player's menu), and only by invite; invited
// friends see the host's pod on Home and join with one press. SyncPlay
// (sync_play.dart) keeps everyone's video in step; Honu Social keeps who's
// invited and who's in.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../jellyfin/jellyfin_client.dart';
import '../jellyfin/live.dart';
import '../log.dart';
import '../layout_mode.dart';
import 'sync_play.dart';

/// Someone (or several) joined or left a party, or it ended (its host).
enum PartyChange { joined, left, ended }

typedef PartyNews = ({
  PartyChange change,
  List<({String id, String name})> people,
});

class Parties extends ChangeNotifier {
  Jellyfin? _jf;
  SyncPlay? sync;
  Timer? _poll;
  StreamSubscription<SyncQueue>? _queues;
  StreamSubscription<SyncCommand>? _commands;
  StreamSubscription<RemoteCommand>? _others;
  List<Party> _all = const [];

  /// The server's Honu Social has watch parties.
  bool available = false;

  Party? get hosting => _all.where((p) => p.role == 'host').firstOrNull;
  Party? get joined => _all.where((p) => p.role == 'member').firstOrNull;
  Party? get current => hosting ?? joined;

  /// In a SyncPlay group: the player follows the party.
  bool get inParty => sync?.groupId != null;

  /// The player that set [watching]: one closing after a newer one took
  /// over (the next episode, a swap) leaves it be.
  Object? watcher;

  /// What the player here shows (set while it's open). Closing it shows
  /// the party's pod (on a phone), so listeners hear of it, a moment later
  /// (it changes while the player is built and torn down).
  String? get watching => _watching;
  String? _watching;
  set watching(String? id) {
    if (id == _watching) return;
    _watching = id;
    scheduleMicrotask(notifyListeners);
  }

  /// What the group is watching (for the pod while the player's closed).
  MediaItem? playing;

  /// The group's last pause, play or seek: where it is now.
  SyncCommand? _last;

  /// The server holds its clock while someone joins; everyone here plays on.
  /// So its "play" is behind them by that much ([_ahead]): the clock all of
  /// them go by, the one who joins too, starts from where they really are
  /// and runs a touch slower ([glide]) until it's the server's again.
  Duration _ahead = Duration.zero;
  static const glide = 0.05;

  /// The server's pause for a join, until its "play" (or it's a real one).
  Timer? _hold;

  /// You joined: when the server's clock stopped for it, and where.
  ({DateTime when, Duration at})? _mine;

  /// Joined, and not yet told whether the group plays.
  bool get joining => _mine != null;

  /// Where the group is in [playing], as near as this device knows: its end
  /// at most.
  Duration get at {
    final now = _at(partyNow()), all = playing?.runtime ?? Duration.zero;
    return all > Duration.zero && now > all ? all : now;
  }

  Duration _at(DateTime now) {
    final last = _last, q = sync?.queue;
    if (last == null) return q?.start ?? Duration.zero;
    if (last.kind != 'Unpause') return last.position;
    final since = now.difference(last.at);
    if (_ahead == Duration.zero) {
      return last.position + (since.isNegative ? Duration.zero : since);
    }
    final left = since.isNegative ? _ahead : _ahead - since * glide;
    return last.position + since + (left.isNegative ? Duration.zero : left);
  }

  /// How long that clock still runs slower (zero: it's the server's).
  Duration get gliding {
    final last = _last;
    if (last == null || _ahead == Duration.zero) return Duration.zero;
    final left = _ahead * (1 / glide) - partyNow().difference(last.at);
    return left.isNegative ? Duration.zero : left;
  }

  /// How fast the group's film goes by.
  double get rate => gliding > Duration.zero ? 1 - glide : 1;

  /// How long the server's pause for a join goes unheeded: past it, someone
  /// uses another app, which has everyone wait until it's loaded.
  static const joinHold = Duration(milliseconds: 1500);

  void _command(SyncCommand c) {
    if (c.kind != 'Unpause' && c.kind != 'Pause' && c.kind != 'Seek') return;
    if (c.forJoin && groupPlaying) {
      _hold?.cancel();
      _hold = Timer(joinHold, () {
        _hold = null;
        _take(c);
      });
      return;
    }
    final last = _last;
    // Said again, to someone who asked: nothing new.
    if (c.kind == 'Unpause' &&
        last?.kind == 'Unpause' &&
        last!.position == c.position &&
        last.at.difference(c.at).abs() < const Duration(milliseconds: 100)) {
      return;
    }
    var ahead = Duration.zero;
    if (c.kind == 'Unpause') {
      final mine = _mine;
      if (_hold != null) {
        ahead = _at(c.at) - c.position;
      } else if (mine != null &&
          mine.at == c.position &&
          partyNow().difference(mine.when) < joinHold) {
        ahead = c.at.difference(mine.when);
      }
    }
    _take(c, ahead.isNegative ? Duration.zero : ahead);
  }

  void _take(SyncCommand c, [Duration ahead = Duration.zero]) {
    _hold?.cancel();
    _hold = _mine = null;
    _last = c;
    _ahead = ahead;
    starting = false;
    if (ahead > Duration.zero) log('[party] held ${ahead.inMilliseconds} ms');
    notifyListeners();
  }

  /// The group's video is playing.
  bool get groupPlaying =>
      _last == null ? sync?.queue?.playing ?? false : _last!.kind == 'Unpause';

  /// Starting one here: the film plays on, until the group does.
  bool starting = false;

  /// Just joined: the player opens with the group's queue.
  bool _openOnQueue = false;

  /// Opens the player for a party's [item] at [at] (set by Home).
  void Function(MediaItem item, Duration at)? openPlayer;

  final _news = StreamController<PartyNews>.broadcast();

  /// Someone else joined or left the party here, or it ended (not by you).
  Stream<PartyNews> get news => _news.stream;

  /// The party you're leaving or ending yourself: no news.
  String? _quitting;

  /// The party this device is in (your others may be in it instead), and
  /// whether it's busy getting into or out of one.
  String? _here;
  bool _busy = false;

  /// Invites turned down: hidden until the server drops them.
  final _declined = <String>{};

  /// An invite to show as the host's pod on Home (Figma 16b).
  Party? get offer {
    if (current != null) return null;
    return _all
        .where((p) => p.role == 'invited' && !_declined.contains(p.id))
        .firstOrNull;
  }

  void attach(Jellyfin jf, Stream<RemoteCommand> messages) {
    _jf = jf;
    final s = sync = SyncPlay(jf, messages);
    _queues = s.queues.listen(_queue);
    _commands = s.commands.listen(_command);
    // Someone came or went: seen at once, not at the next look.
    _others = messages.listen((m) {
      if (m case (
        type: 'SyncPlayGroupUpdate',
        // (Not in the group: the line dropped, see [_back].)
        data: {'Type': 'UserLeft' || 'UserJoined' || 'NotInGroup'},
      )) {
        _refresh();
      }
    });
    // A fresh start: out of any group left behind by an earlier run.
    s.cleanUp();
    _refresh();
    _poll?.cancel();
    // As jams: locked, only a party you're in goes on.
    _poll = Timer.periodic(const Duration(seconds: 3), (t) {
      if (t.tick % 3 != 0 && current == null && !inParty) return;
      if (_waiting == 0 && (!phoneAway || current != null || inParty)) {
        _refresh();
      }
    });
  }

  void detach() {
    _poll?.cancel();
    _queues?.cancel();
    _commands?.cancel();
    _others?.cancel();
    _hold?.cancel();
    _hold = _mine = _last = null;
    _ahead = Duration.zero;
    starting = _openOnQueue = _busy = false;
    playing = null;
    _here = _told = null;
    sync?.close();
    sync = null;
    _jf = null;
    _all = const [];
    available = false;
    _declined.clear();
    // Detached as Home closes (its pages torn down): heard just after.
    scheduleMicrotask(notifyListeners);
  }

  Future<void> lookNow() => _refresh();

  // As in Devices: a late answer isn't news.
  int _waiting = 0, _asked = 0, _answered = 0;

  Future<void> _refresh() async {
    final jf = _jf;
    if (jf == null) return;
    final ask = ++_asked;
    final Party? wasIn;
    final bool news;
    _waiting++;
    try {
      // A host says what's on (the next episode), which keeps it alive.
      // (The group's item while the host's player is closed.)
      final all = await jf.parties(
        itemId: hosting == null ? null : watching ?? playing?.id,
      );
      if (_jf != jf || ask < _answered) return;
      _answered = ask;
      wasIn = current;
      // The same as before: the same objects, so nothing shows it as new.
      final says = [for (final p in all) p.said].join('\n');
      news = says != _told;
      if (news) _all = all;
      _told = says;
      available = true;
    } on Object {
      return; // no Honu Social, offline for a moment, or an odd answer
    } finally {
      _waiting--;
    }
    _declined.removeWhere(
      (id) => !_all.any((p) => p.id == id && p.role == 'invited'),
    );
    final now = current;
    if (wasIn != null && wasIn.id != _quitting) {
      if (now == null) {
        _news.add((
          change: PartyChange.ended,
          people: [(id: wasIn.hostId, name: wasIn.hostName)],
        ));
      } else if (now.id == wasIn.id) {
        for (final (change, there, before) in [
          (PartyChange.left, wasIn.members, now.members),
          (PartyChange.joined, now.members, wasIn.members),
        ]) {
          final people = [
            for (final m in there)
              if (!before.any((b) => b.id == m.id)) m,
          ];
          if (people.isNotEmpty) _news.add((change: change, people: people));
        }
      }
    }
    // Removed, or the host ended it: on your own again.
    if (wasIn != null && now == null) {
      _here = null;
      await sync?.leave();
      playing = null;
      _forget();
    }
    if (now != null && now.id == _here && !inParty && !_busy) {
      unawaited(_back(now));
    }
    // Only news is told: this looks every 3 seconds.
    if (news) notifyListeners();
  }

  /// What the server last said of the parties (null: nothing yet).
  String? _told;

  /// Forgets where the group was.
  void _forget() {
    _hold?.cancel();
    _hold = _mine = _last = null;
    _ahead = Duration.zero;
  }

  /// The connection dropped, and the server took this device out of the
  /// group for it: back in, as someone joining. (Tried again at each look
  /// while it can't.)
  Future<void> _back(Party party) async {
    final s = sync;
    if (s == null) return;
    log('[party] out of the group: joining again');
    _busy = _rejoining = true;
    _forget();
    var gone = false;
    try {
      await s.join(party.groupId);
      // Left meanwhile.
      if (_here != party.id) await s.leave();
    } on Object catch (e) {
      log('[party] rejoin: $e');
      // Everyone dropped at once: the server closed the group.
      gone = e is StateError && e.message == 'GroupDoesNotExist';
    } finally {
      _busy = _rejoining = false;
    }
    if (sync != s) return;
    notifyListeners();
    if (!gone || _here != party.id) return;
    await (party.role == 'host'
            ? _jf?.endParty(party.id)
            : _jf?.leaveParty(party.id))
        ?.catchError((Object _) {});
    await _refresh();
  }

  bool _rejoining = false;

  /// Why SyncPlay said no, in words.
  static String _problem(Object e, String doing) =>
      e is JellyfinException && e.error == JellyfinError.unauthorized
      ? 'Your account isn’t allowed to $doing watch parties. An admin can '
            'turn on SyncPlay for it in the server’s user settings.'
      : 'Couldn’t $doing it. Try again in a moment.';

  /// Starts a party (Figma 16c) with [item] playing here, [at] by now; the group
  /// plays [queue] (the rest of the season) from [index]. Invites [invites].
  /// Returns why it couldn't, or null.
  Future<String?> start(
    MediaItem item, {
    required List<String> queue,
    required int index,
    required Duration Function() at,
    List<String> invites = const [],
    bool paused = false,
  }) async {
    final jf = _jf, s = sync;
    if (jf == null || s == null) return 'Not signed in.';
    _busy = true;
    Party? made;
    try {
      final group = await s.create('${jf.userName ?? 'Honu'}’s watch party');
      starting = true;
      // Where the film here will be when the group starts.
      await s.setQueue(queue, index, at() + s.startsIn);
      // A new group plays by itself: a paused film stays paused.
      if (paused) await s.pause();
      final party = made = await jf.startParty(group, item.id);
      _here = party.id;
      for (final id in invites) {
        await jf.inviteToParty(party.id, id);
      }
    } on Object catch (e) {
      log('[party] start: $e');
      starting = false;
      _here = null;
      // An invite failed: no party left behind without its group.
      if (made != null) {
        await jf.endParty(made.id).catchError((Object _) {});
      }
      await s.leave();
      await s.cleanUp();
      return _problem(e, 'start');
    } finally {
      _busy = false;
    }
    await _refresh();
    return null;
  }

  /// Join (from the host's pod on Home): the player opens in step.
  /// Returns why it couldn't, or null.
  Future<String?> join(Party party) async {
    final jf = _jf, s = sync;
    if (jf == null || s == null) return 'Not signed in.';
    String? problem;
    _busy = true;
    try {
      _quitting = null;
      final p = await jf.joinParty(party.id);
      if (p == null) {
        problem = 'That watch party is over.';
      } else {
        try {
          _openOnQueue = true;
          _here = party.id;
          await s.join(p.groupId);
        } on Object {
          // Not in the group after all: not in the party either (which
          // isn't the party ending).
          _quitting = party.id;
          _here = null;
          await jf.leaveParty(party.id).catchError((Object _) {});
          rethrow;
        }
      }
    } on Object catch (e) {
      log('[party] join: $e');
      _openOnQueue = false;
      problem = _problem(e, 'join');
    } finally {
      _busy = false;
    }
    await _refresh();
    return problem;
  }

  Future<void> leave() async {
    final jf = _jf, party = joined;
    _quitting = party?.id;
    _here = null;
    if (party != null) {
      _declined.add(party.id);
      await jf?.leaveParty(party.id).catchError((Object _) {});
    }
    await sync?.leave();
    await _refresh();
  }

  Future<void> end() async {
    final jf = _jf, party = hosting;
    _quitting = party?.id;
    _here = null;
    if (party != null) await jf?.endParty(party.id).catchError((Object _) {});
    await sync?.leave();
    await _refresh();
  }

  Future<void> invite(String userId) async {
    final party = hosting;
    if (party == null) return;
    await _jf?.inviteToParty(party.id, userId).catchError((Object _) {});
    await _refresh();
  }

  Future<void> remove(String userId) async {
    final party = hosting;
    if (party == null) return;
    await _jf?.removeFromParty(party.id, userId).catchError((Object _) {});
    await _refresh();
  }

  /// Decline on the host's pod: hidden until the host invites again.
  Future<void> decline(Party party) async {
    _declined.add(party.id);
    notifyListeners();
    await _jf?.leaveParty(party.id).catchError((Object _) {});
  }

  /// A new queue from the group: what's on (for the pod). Just joined, the
  /// player opens on it (the next episode is the player's; a player you
  /// closed stays closed: the pod has Rejoin).
  Future<void> _queue(SyncQueue q) async {
    final jf = _jf;
    if (jf == null || q.items.isEmpty) return;
    if (_openOnQueue || _rejoining) {
      _mine = (when: partyNow().subtract(sync!.roundTrip ~/ 2), at: q.start);
    }
    final id = q.items[q.index.clamp(0, q.items.length - 1)].itemId;
    try {
      if (playing == null || !sameId(playing!.id, id)) {
        // A new item: from the queue's start (before the wait: the group can
        // play on meanwhile).
        _last = null;
        _ahead = Duration.zero;
        // (Now, as everyone loads it: this one says when it has.)
        if (hosting != null && watching != null) {
          unawaited(sync?.waitForMe());
        }
        final item = await itemOf(q);
        if (item == null) {
          // Joined for a film this account can't get: not left half in.
          if (_openOnQueue && sync?.queue == q) {
            _openOnQueue = false;
            final id = _quitting = _here;
            _here = null;
            if (id != null) {
              _declined.add(id);
              await jf.leaveParty(id).catchError((Object _) {});
            }
            await sync?.leave();
            await _refresh();
          }
          return;
        }
        playing = item;
      }
      notifyListeners();
      if (_openOnQueue && watching == null) {
        _openOnQueue = false;
        openPlayer?.call(playing!, at);
      }
    } on Object catch (e) {
      log('[party] open: $e');
    }
  }

  /// What [q] plays, asked for again for a minute if the server doesn't
  /// answer. Null when it never does, or the group has moved on.
  Future<MediaItem?> itemOf(SyncQueue q) async {
    final jf = _jf, s = sync;
    if (jf == null || s == null || q.items.isEmpty) return null;
    final id = q.items[q.index.clamp(0, q.items.length - 1)].itemId;
    bool on() => _jf == jf && s.queue == q;
    for (var tries = 0; tries < 12 && on(); tries++) {
      if (tries > 0) {
        await Future<void>.delayed(Duration(seconds: tries < 3 ? tries : 5));
        if (!on()) return null;
      }
      try {
        final item = await jf.item(id);
        return on() ? item : null;
      } on JellyfinException catch (e) {
        log('[party] $id: $e');
        if (e.missing || e.error == JellyfinError.unauthorized) return null;
      }
    }
    return null;
  }

  /// Back into the party's video, where the group is.
  void rejoin() {
    final item = playing;
    if (item == null || watching != null) return;
    openPlayer?.call(item, at);
  }
}

/// Item ids as SyncPlay and the API write them (with or without dashes).
bool sameId(String a, String b) =>
    a.replaceAll('-', '').toLowerCase() == b.replaceAll('-', '').toLowerCase();

/// The one for the app (Home attaches it once signed in).
final parties = Parties();
