// Watch parties (PRD SO-13, SO-14; Figma 09b, 16b, 16c, 16d). Only someone
// watching starts one (the player's menu), and only by invite; invited
// friends see the host's pod on Home and join with one press. SyncPlay
// (sync_play.dart) keeps everyone's video in step; Honu Social keeps who's
// invited and who's in.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../jellyfin/jellyfin_client.dart';
import '../jellyfin/live.dart';
import '../log.dart';
import 'sync_play.dart';

class Parties extends ChangeNotifier {
  Jellyfin? _jf;
  SyncPlay? sync;
  Timer? _poll;
  StreamSubscription<SyncQueue>? _queues;
  List<Party> _all = const [];

  /// The server's Honu Social has watch parties.
  bool available = false;

  Party? get hosting => _all.where((p) => p.role == 'host').firstOrNull;
  Party? get joined => _all.where((p) => p.role == 'member').firstOrNull;
  Party? get current => hosting ?? joined;

  /// In a SyncPlay group: the player follows the party.
  bool get inParty => sync?.groupId != null;

  /// What the player here shows (set while it's open).
  String? watching;

  /// Opens the player for a party's [item] at [at] (set by Home).
  void Function(MediaItem item, Duration at)? openPlayer;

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
    // A fresh start: out of any group left behind by an earlier run.
    s.cleanUp();
    _refresh();
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  void detach() {
    _poll?.cancel();
    _queues?.cancel();
    sync?.close();
    sync = null;
    _jf = null;
    _all = const [];
    available = false;
    _declined.clear();
    notifyListeners();
  }

  Future<void> lookNow() => _refresh();

  Future<void> _refresh() async {
    final jf = _jf;
    if (jf == null) return;
    final wasIn = current;
    try {
      // A host says what's on (the next episode), which keeps it alive.
      _all = await jf.parties(itemId: hosting == null ? null : watching);
      available = true;
    } on JellyfinException {
      return;
    }
    _declined.removeWhere(
      (id) => !_all.any((p) => p.id == id && p.role == 'invited'),
    );
    // Removed, or the host ended it: on your own again.
    if (wasIn != null && current == null) await sync?.leave();
    notifyListeners();
  }

  /// Why SyncPlay said no, in words.
  static String _problem(Object e, String doing) =>
      e is JellyfinException && e.error == JellyfinError.unauthorized
      ? 'Your account isn’t allowed to $doing watch parties. An admin can '
            'turn on SyncPlay for it in the server’s user settings.'
      : 'Couldn’t $doing it. Try again in a moment.';

  /// Starts a party (Figma 16c) with [item] playing here at [at]; the group
  /// plays [queue] (the rest of the season) from [index]. Invites [invites].
  /// Returns why it couldn't, or null.
  Future<String?> start(
    MediaItem item, {
    required List<String> queue,
    required int index,
    required Duration at,
    List<String> invites = const [],
  }) async {
    final jf = _jf, s = sync;
    if (jf == null || s == null) return 'Not signed in.';
    try {
      final group = await s.create('${jf.userName ?? 'Honu'}’s watch party');
      await s.setQueue(queue, index, at);
      final party = await jf.startParty(group, item.id);
      for (final id in invites) {
        await jf.inviteToParty(party.id, id);
      }
    } on Object catch (e) {
      log('[party] start: $e');
      await s.leave();
      await s.cleanUp();
      return _problem(e, 'start');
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
    try {
      final p = await jf.joinParty(party.id);
      if (p == null) {
        problem = 'That watch party is over.';
      } else {
        try {
          await s.join(p.groupId);
        } on Object {
          // Not in the group after all: not in the party either.
          await jf.leaveParty(party.id).catchError((Object _) {});
          rethrow;
        }
      }
    } on Object catch (e) {
      log('[party] join: $e');
      problem = _problem(e, 'join');
    }
    await _refresh();
    return problem;
  }

  Future<void> leave() async {
    final jf = _jf, party = joined;
    if (party != null) {
      _declined.add(party.id);
      await jf?.leaveParty(party.id).catchError((Object _) {});
    }
    await sync?.leave();
    await _refresh();
  }

  Future<void> end() async {
    final jf = _jf, party = hosting;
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

  /// A new queue from the group: the player opens the playing item if it
  /// isn't showing it (a guest joining; the next episode is the player's).
  Future<void> _queue(SyncQueue q) async {
    final jf = _jf;
    if (jf == null || q.items.isEmpty || watching != null) return;
    final id = q.items[q.index.clamp(0, q.items.length - 1)].itemId;
    try {
      final item = await jf.item(id);
      openPlayer?.call(item, q.start);
    } on JellyfinException catch (e) {
      log('[party] open: $e');
    }
  }
}

/// Item ids as SyncPlay and the API write them (with or without dashes).
bool sameId(String a, String b) =>
    a.replaceAll('-', '').toLowerCase() == b.replaceAll('-', '').toLowerCase();

/// The one for the app (Home attaches it once signed in).
final parties = Parties();
