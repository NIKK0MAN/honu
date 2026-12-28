// Music jams (Figma 11i–11m). The host's device plays the sound
// and keeps the queue; guests add songs and, when the host allows it,
// skip, pause, reorder and set the volume. Honu Social on the server holds the jam and
// passes guests' requests on to the host's device.
//
// Nearby: while hosting, Honu announces the jam on the local network; other
// Honus there hear it and offer to join, whichever way each reaches the
// server (home address or Tailscale). The host can also invite anyone.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../jellyfin/discovery.dart';
import '../jellyfin/jellyfin_client.dart';
import '../log.dart';
import '../layout_mode.dart';
import 'music.dart';
import 'volume.dart';

/// The local-network port jams are announced on.
const jamPort = 47313;

class Jams extends ChangeNotifier {
  Jellyfin? _jf;
  MusicPlayer? _music;
  Timer? _poll, _announce;
  RawDatagramSocket? _socket;

  List<Jam> _all = const [];

  /// The server's Honu Social has jams (an older one, or none, hasn't).
  bool available = false;

  /// The jam this device hosts.
  Jam? get hosting => _all
      .where((j) => j.role == 'host' && j.deviceId == _jf?.deviceId)
      .firstOrNull;

  /// The jam you're a guest in.
  Jam? get joined => _all.where((j) => j.role == 'member').firstOrNull;

  /// Either: the jam this device is in.
  Jam? get current => hosting ?? joined;

  /// Jams heard on the Wi-Fi, by id, and when last heard.
  final _nearby = <String, ({Jam jam, DateTime heard})>{};

  /// Nearby jams turned down ("Decline"), or left: not offered again.
  final _dismissed = <String>{};

  /// Invites turned down: hidden until the server drops them, so the host
  /// can invite again (a Decline by accident).
  final _declined = <String>{};

  /// The Join card's jam (Figma 11l): an invite, or a jam nearby. [invited]
  /// tells which.
  ({Jam jam, bool invited})? get offer {
    if (current != null) return null;
    for (final j in _all) {
      if (j.role == 'invited' && !_declined.contains(j.id)) {
        return (jam: j, invited: true);
      }
    }
    final now = DateTime.now();
    for (final n in _nearby.values) {
      if (!_dismissed.contains(n.jam.id) &&
          now.difference(n.heard) < const Duration(seconds: 15)) {
        return (jam: n.jam, invited: false);
      }
    }
    return null;
  }

  // Host: who added each queued song (the song objects in the queue).
  final _addedBy = Expando<String>();

  /// The last guest command done (host).
  int _ack = 0;

  // Guest: the jam's songs, fetched by id.
  final _songs = <String, MediaItem>{};

  /// Asked for already: one you can't see never comes.
  final _wanted = <String>{};

  /// What a guest's press should come to, shown from the moment it's made
  /// until the host reports it done (or, 5 s later, whatever is true).
  ({bool playing, int index, Duration position, double? volume, DateTime at})?
  _pressed;
  Timer? _pressing;

  /// A guest's own music, paused while in the jam and back after.
  ({List<MediaItem> queue, int index, Duration at})? _own;

  void attach(Jellyfin jf, MusicPlayer music) {
    _jf = jf;
    _music?.changes.removeListener(_hostChanged);
    _music = music;
    music.changes.addListener(_hostChanged);
    // Hosting, the end of the queue keeps the pod for guests' songs.
    music.holdAtEnd = () => hosting != null;
    _refresh();
    _poll?.cancel();
    // Locked: a jam you're in goes on (a host does what guests ask);
    // invites wait until you're back.
    // In a jam, close behind it; invites can take 10 s to show.
    _poll = Timer.periodic(const Duration(seconds: 2), (t) {
      if (t.tick % 5 != 0 && current == null) return;
      if (_waiting == 0 && (!phoneAway || current != null)) _refresh();
    });
    _listen();
  }

  void detach() {
    _poll?.cancel();
    _tell?.cancel();
    _tell = null;
    _music?.changes.removeListener(_hostChanged);
    _unpress();
    _announce?.cancel();
    _announce = null;
    _socket?.close();
    _socket = null;
    _jf = null;
    _music?.holdAtEnd = null;
    _all = const [];
    available = false;
    _nearby.clear();
    _dismissed.clear(); // another profile may sign in
    _declined.clear();
    _own = null;
    // Detached as its page closes (pages torn down): heard just after.
    scheduleMicrotask(notifyListeners);
  }

  /// Asks the server now (tests).
  Future<void> lookNow() => _refresh();

  // As in Devices: a late answer isn't news.
  int _waiting = 0, _asked = 0, _answered = 0;

  Future<void> _refresh() async {
    final jf = _jf;
    if (jf == null) return;
    final ask = ++_asked;
    final Jam? wasIn;
    _waiting++;
    try {
      final all = await jf.jams(_all);
      if (_jf != jf || ask < _answered) return;
      _answered = ask;
      wasIn = joined;
      _all = all;
      available = true;
      _settle();
      _declined.removeWhere(
        (id) => !_all.any((j) => j.id == id && j.role == 'invited'),
      );
    } on Object {
      return; // no Honu Social, offline for a moment, or an odd answer
    } finally {
      _waiting--;
    }
    final host = hosting;
    if (host != null) await _host(jf, host);
    if (_jf != jf) return;
    _announcing(host != null);
    final now = joined;
    if (wasIn != null && now == null) await _ownBack();
    if (now == null) {
      _songs.clear();
      _wanted.clear();
    } else {
      await _fetch(jf, now);
    }
    notifyListeners();
  }

  // --- Hosting ---------------------------------------------------------

  /// The queue the server has, and whose jam it's for: a long one goes
  /// again only once it changes.
  List<({String id, String? addedBy})>? _sent;
  String? _sentFor;

  List<({String id, String? addedBy})> _items() => [
    for (final s in _music!.queue) (id: s.id, addedBy: _addedBy[s]),
  ];

  /// The song and play or pause, as last told to the server.
  (int, bool)? _told;
  Timer? _tell;

  /// Guests hear of a change here at once, not at the next round.
  void _hostChanged() {
    final m = _music!;
    if (hosting != null && (m.index, m.going) != _told) _tellSoon();
  }

  /// A moment later, so one press is one report.
  void _tellSoon() => _tell ??= Timer(const Duration(milliseconds: 100), () {
    _tell = null;
    _refresh();
  });

  Map<String, Object?> _state(List<({String id, String? addedBy})>? items) {
    final m = _music!;
    _told = (m.index, m.going);
    return Jellyfin.jamState(
      items,
      m.index,
      position: m.value.position,
      playing: m.going, // the next song still opening isn't a pause
      volume: appVolume.value,
    );
  }

  /// Sends where the music is and does what guests asked.
  Future<void> _host(Jellyfin jf, Jam jam) async {
    final List<JamCommand>? todo;
    final items = _items();
    // (An older Honu Social needs it every time.)
    final same =
        jam.itemsRev != null && _sentFor == jam.id && listEquals(_sent, items);
    try {
      todo = await jf.hostJam(jam.id, _state(same ? null : items), _ack);
      _sent = items;
      _sentFor = jam.id;
    } on Object {
      _sent = null; // (it may have got there, or not)
      return;
    }
    if (todo == null) return; // over
    final music = _music!;
    for (final c in todo) {
      if (c.seq <= _ack) continue;
      _ack = c.seq;
      switch (c.kind) {
        case 'Add':
          try {
            final found = {for (final s in await jf.itemsById(c.ids)) s.id: s};
            final songs = [
              for (final id in c.ids)
                if (found[id] case final s? when s.isTrack) s,
            ];
            for (final s in songs) {
              _addedBy[s] = c.by;
            }
            if (music.active) {
              music.addToQueue(jf, songs);
            } else {
              await music.play(jf, songs, here: true);
            }
          } on Object catch (e) {
            log('[jams] add: $e');
          }
        case 'PlayPause':
          music.toggle();
        case 'Next':
          music.next();
        case 'Previous':
          music.previous();
        case 'Volume':
          appVolume.value = (c.volume / 100).clamp(0.0, 1.0);
      }
      _tellSoon();
    }
  }

  /// Starts a jam with the music here (Figma 11i).
  Future<void> start({required bool guestsControl}) async {
    final jf = _jf;
    if (jf == null) return;
    _ack = 0;
    try {
      await jf.startJam(guestsControl: guestsControl, state: _state(_items()));
    } on JellyfinException catch (e) {
      log('[jams] start: $e');
      return;
    }
    await _refresh();
  }

  Future<void> end() async {
    final jf = _jf, jam = hosting;
    if (jf == null || jam == null) return;
    try {
      await jf.endJam(jam.id);
    } on JellyfinException catch (e) {
      log('[jams] end: $e');
    }
    await _refresh();
  }

  Future<void> invite(String userId) async {
    final jf = _jf, jam = hosting;
    if (jf == null || jam == null) return;
    try {
      await jf.inviteToJam(jam.id, userId);
    } on JellyfinException catch (e) {
      log('[jams] invite: $e');
    }
    await _refresh();
  }

  Future<void> remove(String userId) async {
    final jf = _jf, jam = hosting;
    if (jf == null || jam == null) return;
    try {
      await jf.removeFromJam(jam.id, userId);
    } on JellyfinException catch (e) {
      log('[jams] remove: $e');
    }
    await _refresh();
  }

  /// Who added queue song [i] (null: the host's own), for Now Playing.
  String? addedBy(MusicPlayer music, int i) {
    final jam = current;
    if (jam == null || i < 0 || i >= music.queue.length) return null;
    if (jam == hosting) return jam.nameOf(_addedBy[music.queue[i]]);
    return i < jam.items.length ? jam.nameOf(jam.items[i].addedBy) : null;
  }

  // --- Joining ---------------------------------------------------------

  /// Returns why it couldn't, or null.
  Future<String?> join(Jam jam) async {
    final jf = _jf, music = _music;
    if (jf == null || music == null) return 'Not signed in.';
    Jam? into;
    String? problem;
    try {
      into = await jf.joinJam(jam.id);
      if (into == null) problem = 'That jam is over.';
    } on JellyfinException catch (e) {
      log('[jams] join: $e');
      problem = 'Couldn’t join it. Try again in a moment.';
    }
    _nearby.remove(jam.id);
    // In: your own music pauses (back, paused, when you leave). Over
    // meanwhile, or no answer: it plays on.
    if (into != null && music.active) {
      _own = (queue: music.queue, index: music.index, at: music.value.position);
      await music.stop();
    }
    await _refresh();
    return problem;
  }

  /// Leaves the jam you're in (or turns down an invite: [dismiss]).
  Future<void> leave() async {
    final jf = _jf, jam = joined;
    if (jf == null || jam == null) return;
    _dismissed.add(jam.id); // its nearby card doesn't come straight back
    try {
      await jf.leaveJam(jam.id);
    } on JellyfinException catch (e) {
      log('[jams] leave: $e');
    }
    await _refresh();
  }

  /// "Decline" on the Join card: an invite is turned down; a nearby jam
  /// isn't offered again.
  Future<void> dismiss(Jam jam) async {
    (jam.role == 'invited' ? _declined : _dismissed).add(jam.id);
    notifyListeners();
    if (jam.role == 'invited') {
      try {
        await _jf?.leaveJam(jam.id);
      } on JellyfinException {
        // Its card stays dismissed either way.
      }
    }
  }

  Future<void> _ownBack() async {
    final own = _own, jf = _jf, music = _music;
    _own = null;
    if (own == null || jf == null || music == null || music.active) return;
    await music.play(jf, own.queue, start: own.index, here: true, paused: true);
    music.seekTo(own.at);
  }

  Future<void> _fetch(Jellyfin jf, Jam jam) async {
    final missing = [
      for (final i in jam.items)
        if (!_songs.containsKey(i.id) && _wanted.add(i.id)) i.id,
    ];
    if (missing.isEmpty) return;
    try {
      for (final s in await jf.itemsById(missing)) {
        _songs[s.id] = s;
      }
    } on Object {
      _wanted.removeAll(missing); // the next look asks again
    }
  }

  /// A guest's songs go into the jam's queue.
  Future<bool> add(List<MediaItem> songs) async {
    final jf = _jf, jam = joined;
    if (jf == null || jam == null || songs.isEmpty) return false;
    try {
      await jf.jamCommand(jam.id, 'Add', ids: [for (final s in songs) s.id]);
    } on JellyfinException catch (e) {
      log('[jams] add: $e');
      return false;
    }
    Timer(const Duration(seconds: 1), _refresh);
    return true;
  }

  /// A guest's play/pause, next, previous or volume (0 to 100) when the
  /// host allows it.
  Future<void> control(String kind, {int volume = 0}) async {
    final jf = _jf, jam = joined;
    if (jf == null || jam == null || !jam.guestsControl) return;
    final at = DateTime.now();
    _press(kind, volume, at);
    try {
      await jf.jamCommand(jam.id, kind, volume: volume);
    } on JellyfinException catch (e) {
      log('[jams] $kind: $e');
      if (_pressed?.at == at) {
        _unpress();
        notifyListeners();
      }
    }
    Timer(const Duration(milliseconds: 1500), _refresh);
  }

  /// The jam as shown: the press just made, else the host's last report.
  ({bool playing, int index, Duration position, double? volume, DateTime at})
  _shown(Jam jam) =>
      _pressed ??
      (
        playing: jam.playing,
        index: jam.index,
        position: jam.position,
        volume: jam.volume,
        at: jam.heard,
      );

  void _press(String kind, int volume, DateTime at) {
    final jam = joined!, was = _shown(jam), here = positionNow();
    final song = switch (kind) {
      'Next' => was.index + 1,
      'Previous' when here <= const Duration(seconds: 3) => was.index - 1,
      _ => was.index,
    };
    // Past either end: the host's to say (it may repeat).
    if (song < 0 || song >= jam.items.length) return;
    _pressed = (
      playing: switch (kind) {
        'PlayPause' => !was.playing,
        _ => was.playing || song != was.index, // another song starts playing
      },
      index: song,
      position: kind == 'Next' || kind == 'Previous' ? Duration.zero : here,
      volume: kind == 'Volume' ? volume / 100 : was.volume,
      at: at,
    );
    _pressing?.cancel();
    _pressing = Timer.periodic(const Duration(seconds: 1), (t) {
      if (t.tick < 5) {
        _refresh();
        return;
      }
      _unpress(); // never done: back to what's true
      notifyListeners();
    });
    notifyListeners();
  }

  /// The press is done with once a report made after it says the same: an
  /// older one, or one from just before the host did it, doesn't.
  void _settle() {
    final jam = joined, p = _pressed;
    if (p == null) return;
    if (jam == null) return _unpress();
    int percent(double? v) => ((v ?? p.volume ?? 0) * 100).round();
    final apart = positionNow() - _positionOf(jam);
    if (jam.heard.subtract(jam.age).isAfter(p.at) &&
        jam.playing == p.playing &&
        jam.index == p.index &&
        percent(jam.volume) == percent(p.volume) &&
        apart.abs() < const Duration(seconds: 4)) {
      _unpress();
    }
  }

  void _unpress() {
    _pressing?.cancel();
    _pressing = null;
    _pressed = null;
  }

  /// The jam as "another device" for the mini player and Now Playing: the
  /// host's, with the jam's song and queue.
  OtherDevice? get guestDevice {
    final jam = joined;
    if (jam == null || jam.items.isEmpty) return null;
    final now = _shown(jam), i = now.index.clamp(0, jam.items.length - 1);
    return (
      sessionId: 'jam:${jam.id}',
      name: jam.hostName,
      // Past the songs a jam shows (a very long queue): none, not a wrong one.
      playing: now.index == i ? _songs[jam.items[i].id] : null,
      paused: !now.playing,
      position: now.position,
      queue: [for (final s in jam.items) s.id],
      queueIndex: i,
      repeat: null,
      shuffle: null,
      volume: now.volume,
    );
  }

  static bool isJam(OtherDevice d) => d.sessionId.startsWith('jam:');

  /// Where the jam's song is now.
  Duration positionNow() {
    final jam = joined;
    if (jam == null) return Duration.zero;
    final p = _pressed;
    if (p == null) return _positionOf(jam);
    return p.playing
        ? p.position + DateTime.now().difference(p.at)
        : p.position;
  }

  Duration _positionOf(Jam jam) => jam.playing
      ? jam.position + DateTime.now().difference(jam.heard)
      : jam.position;

  // --- Nearby (the local network) ----------------------------------------

  Future<void> _listen() async {
    if (_socket != null) return;
    try {
      final s = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        jamPort,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
      s.broadcastEnabled = true;
      s.listen((e) {
        if (e != RawSocketEvent.read) return;
        final d = s.receive();
        if (d != null) heard(d.data);
      });
      _socket = s;
    } on Object catch (e) {
      log('[jams] nearby: $e'); // jams still work by invite
    }
  }

  void _announcing(bool on) {
    if (!on) {
      _announce?.cancel();
      _announce = null;
      return;
    }
    _announce ??= Timer.periodic(const Duration(seconds: 3), (_) async {
      final jam = hosting;
      final socket = _socket;
      if (jam == null || socket == null) return;
      try {
        await broadcast(
          socket,
          jsonEncode({'honu': 'jam', 'id': jam.id}),
          jamPort,
        );
      } on Object catch (e) {
        log('[jams] announce: $e');
      }
    });
  }

  static final _jamId = RegExp(r'^[0-9a-fA-F-]{32,36}$');

  /// When the server was last asked about jams heard nearby.
  final _askedNearby = <DateTime>[];

  @visibleForTesting
  Future<void> heard(List<int> data) async {
    final jf = _jf;
    final String id;
    try {
      final m = jsonDecode(utf8.decode(data)) as Map;
      if (m['honu'] != 'jam') return;
      id = m['id'] as String;
    } on Object {
      return;
    }
    // Anyone on the Wi-Fi can send these: only a real id goes into an
    // address, and only a few new ones are asked about.
    if (!_jamId.hasMatch(id)) return;
    if (jf == null || _all.any((j) => j.id == id)) return;
    final known = _nearby[id];
    if (known != null &&
        DateTime.now().difference(known.heard) < const Duration(seconds: 30)) {
      // Heard again: still nearby (asked the server at most every 30 s).
      _nearby[id] = (jam: known.jam, heard: DateTime.now());
      return;
    }
    final now = DateTime.now();
    _askedNearby.removeWhere(
      (t) => now.difference(t) > const Duration(seconds: 30),
    );
    if (_askedNearby.length >= 10) return;
    _askedNearby.add(now);
    try {
      // Only a jam on this server (another server's isn't found).
      final jam = await jf.jam(id);
      if (jam == null || jam.role != 'none') {
        _nearby.remove(id);
      } else {
        _nearby[id] = (jam: jam, heard: DateTime.now());
      }
      notifyListeners();
    } on Object {
      // Asked again next time it's heard (an odd answer is ignored too).
    }
  }
}

/// The one for the app (Home attaches it once signed in).
final jams = Jams();
