// Your other devices: what each is playing, and moving music
// between them. Asks the server every few seconds. Music here always comes
// first; when nothing plays here but another device plays music, this one
// shows that song and its buttons control that device.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../jellyfin/jellyfin_client.dart';
import '../log.dart';
import '../layout_mode.dart';
import 'jams.dart';
import 'music.dart';

class Devices extends ChangeNotifier {
  // A jam you're a guest in shows as the host's device (MU-8).
  Devices() {
    jams.addListener(notifyListeners);
  }

  Jellyfin? _jf;
  Timer? _poll;
  List<OtherDevice> _all = const [];
  DateTime _heard = DateTime(0);

  List<OtherDevice> get all => _all;

  /// The server, once signed in.
  Jellyfin? get jellyfin => _jf;

  /// Another device with music (playing before paused), if any. In a
  /// jam as a guest: the host's.
  OtherDevice? get elsewhere {
    if (jams.guestDevice case final jam?) return jam;
    final music = [
      for (final d in _all)
        if (d.playing?.isTrack ?? false) d,
    ];
    final now =
        music.where((d) => !pausedOf(d)).firstOrNull ??
        music.firstOrNull ??
        _handedOff();
    if (now != null) {
      _last = (d: now, at: DateTime.now());
      return now;
    }
    // A device between songs (it restarts on a jump in its queue) or the
    // music moving here reports nothing for a moment: the last music it
    // had shows on through that, rather than an empty Now Playing.
    final last = _last;
    // A show just closed over music paused there: that music, paused,
    // until the device reports it (the pod goes straight from one to the
    // other, not through nothing).
    final ended = last == null ? null : _filmEnded[last.d.sessionId];
    if (last != null &&
        ended != null &&
        DateTime.now().difference(ended) < const Duration(seconds: 12) &&
        _all.any((d) => d.sessionId == last.d.sessionId)) {
      return _pausedCopy(last.d);
    }
    if (last != null &&
        DateTime.now().difference(last.at) < const Duration(seconds: 4) &&
        _all.any((d) => d.sessionId == last.d.sessionId)) {
      return last.d;
    }
    return null;
  }

  /// Another device playing a film or an episode (playing before
  /// paused), if any: a phone shows it and is its remote.
  OtherDevice? get film {
    final now = DateTime.now();
    final films = [
      for (final d in _all)
        if (d.playing case final p? when !p.isTrack)
          d
        // An older desktop with its music paused under a show reports each
        // in turn (both every 10 s, as one device): the show stays while
        // its last report is recent and the music there is still paused.
        else if (_films[d.sessionId] case final f?
            when now.difference(f.at) < const Duration(seconds: 15) &&
                d.playing != null &&
                d.paused)
          _runOn(f.d, f.at),
    ];
    return films.where((d) => !d.paused).firstOrNull ?? films.firstOrNull;
  }

  /// Each playing device's last report to the server, and when it was
  /// first seen here.
  final _moved = <String, ({String checkIn, DateTime when})>{};

  /// [d], unless it's gone quiet while "playing" (a laptop closed, which
  /// can't say so): paused after 25 s without a new report (it reports
  /// every 10 s), nothing playing after 3 minutes, so its time doesn't
  /// run on.
  OtherDevice _unlessQuiet(OtherDevice d, String? checkIn) {
    if (d.paused || d.playing == null || checkIn == null) {
      _moved.remove(d.sessionId);
      return d;
    }
    final was = _moved[d.sessionId];
    if (was == null || was.checkIn != checkIn) {
      _moved[d.sessionId] = (checkIn: checkIn, when: _heard);
      return d;
    }
    final quiet = _heard.difference(was.when);
    if (quiet < const Duration(seconds: 25)) return d;
    final gone = quiet > const Duration(minutes: 3);
    return _but(d, stopped: gone, paused: true);
  }

  /// When each device's film was last seen to stop (see [elsewhere]).
  final _filmEnded = <String, DateTime>{};

  OtherDevice _pausedCopy(OtherDevice d) => _but(d, paused: true);

  /// Each device's film when last reported (see [film]).
  final _films = <String, ({OtherDevice d, DateTime at})>{};

  /// [d] as reported at [at], its place moved on to the last report
  /// (positionOf moves it on from there).
  OtherDevice _runOn(OtherDevice d, DateTime at) =>
      d.paused ? d : _but(d, position: d.position + _heard.difference(at));

  /// The music last seen on another device (see [elsewhere]).
  ({OtherDevice d, DateTime at})? _last;

  /// Music just sent to another device by [moveTo]: shown as playing there
  /// (its song, queue and place) until that device reports it itself, so
  /// Now Playing doesn't go empty for the moment in between.
  ({OtherDevice to, DateTime at})? _handoff;

  void _handOff(
    OtherDevice d,
    MediaItem track,
    List<String> ids,
    int index,
    Duration at,
  ) {
    _handoff = (
      to: (
        sessionId: d.sessionId,
        name: d.name,
        playing: track,
        paused: false,
        position: at, // when sent; see _handedOff
        queue: ids,
        queueIndex: index,
        repeat: null,
        shuffle: null,
        volume: null,
      ),
      at: DateTime.now(),
    );
    notifyListeners();
  }

  OtherDevice? _handedOff() {
    final h = _handoff;
    if (h == null) return null;
    final gone = DateTime.now().difference(h.at) > const Duration(seconds: 10);
    if (gone || !_all.any((d) => d.sessionId == h.to.sessionId)) {
      _handoff = null;
      return null;
    }
    // positionOf runs a position on from the last report (_heard); this
    // one runs from when it was sent.
    final d = h.to;
    final run = _heard.difference(h.at);
    return _but(
      d,
      paused: false,
      position: d.position + run < Duration.zero
          ? Duration.zero
          : d.position + run,
    );
  }

  // Changing song, an app briefly reports itself paused at the start while
  // the next one loads; that isn't shown as paused for a few seconds.
  final _loadingUntil = <String, DateTime>{};

  /// Whether [d] is paused, not just loading its next song.
  bool pausedOf(OtherDevice d) {
    if (Jams.isJam(d)) return d.paused;
    final until = _loadingUntil[d.sessionId];
    return d.paused && (until == null || DateTime.now().isAfter(until));
  }

  /// Where [d]'s song is now: its last report, moved on while it plays.
  Duration positionOf(OtherDevice d) => Jams.isJam(d)
      ? jams.positionNow()
      : pausedOf(d)
      ? d.position
      : d.position + DateTime.now().difference(_heard);

  // Songs queued from here (Play next, Add to queue), shown in its queue
  // until it plays them: some apps (Jellyfin's desktop app) never report
  // songs added from elsewhere.
  final _pending =
      <({String session, String command, List<String> ids, DateTime at})>[];

  /// Songs queued here for [d] that it hasn't played yet.
  List<({String command, List<String> ids})> pendingFor(OtherDevice d) {
    _pending.removeWhere(
      (p) => DateTime.now().difference(p.at) > const Duration(hours: 3),
    );
    return [
      for (final p in _pending)
        if (p.session == d.sessionId) (command: p.command, ids: p.ids),
    ];
  }

  void attach(Jellyfin jf) {
    _jf = jf;
    _refresh();
    _poll?.cancel();
    // Only for the screen: other devices control this one over JellyfinLive.
    // Every 10 s, or close behind what's playing on another device.
    _poll = Timer.periodic(const Duration(seconds: 2), (t) {
      final on = [?elsewhere, ?film].any((d) => !pausedOf(d));
      if (t.tick % 5 != 0 && !on) return;
      if (!phoneAway && _waiting == 0) _refresh();
    });
  }

  void detach() {
    _poll?.cancel();
    _jf = null;
    _all = const [];
    // Detached as its page closes (pages torn down): heard just after.
    scheduleMicrotask(notifyListeners);
  }

  /// Checks still waiting for the server, the last one asked and the last
  /// one that answered: an older answer coming late isn't news.
  int _waiting = 0, _asked = 0, _answered = 0;

  Future<void> _refresh() async {
    final jf = _jf;
    if (jf == null) return;
    final ask = ++_asked;
    _waiting++;
    try {
      final seen = await jf.otherDevices();
      if (_jf != jf || ask < _answered) return;
      _answered = ask;
      final before = {for (final d in _all) d.sessionId: d};
      _heard = DateTime.now();
      _all = [for (final d in seen) _unlessQuiet(d, jf.checkIns[d.sessionId])];
      for (final d in _all) {
        if (d.playing case final p? when !p.isTrack) {
          _films[d.sessionId] = (d: d, at: _heard);
        } else if (d.playing == null) {
          // Stopped: the remote closes now.
          if (_films.remove(d.sessionId) != null) {
            _filmEnded[d.sessionId] = _heard;
          }
        }
      }
      // The device the music went to reports it now: no stand-in needed.
      if (_all.any(
        (d) =>
            d.sessionId == _handoff?.to.sessionId &&
            (d.playing?.isTrack ?? false),
      )) {
        _handoff = null;
      }
      for (final d in _all) {
        // Queued songs it has reached (or all, once it stops) are done.
        for (final p in _pending.where((p) => p.session == d.sessionId)) {
          if (d.playing == null) {
            p.ids.clear();
          } else {
            p.ids.remove(d.playing!.id);
          }
        }
        _pending.removeWhere((p) => p.ids.isEmpty);
        final was = before[d.sessionId];
        if (!d.paused) {
          _loadingUntil.remove(d.sessionId);
        } else if (was != null &&
            was.playing?.id != d.playing?.id &&
            !was.paused &&
            d.position < const Duration(seconds: 3)) {
          _settling(d.sessionId);
        }
      }
      notifyListeners();
    } on JellyfinException {
      // Offline for a moment: keep what we knew.
    } finally {
      _waiting--;
    }
  }

  /// Asks the server now (see [lookSoon]).
  Future<void> lookNow() => _refresh();

  /// The music here was just stopped from another device (it may have
  /// taken it over): look again soon, as that device starts.
  void lookSoon() {
    for (final ms in [700, 1500, 2500]) {
      Timer(Duration(milliseconds: ms), _refresh);
    }
  }

  void _settling(String session) =>
      _loadingUntil[session] = DateTime.now().add(const Duration(seconds: 6));

  /// Play/pause, next, previous, seek… on the device with the music.
  /// Shuffle, repeat or volume on the device with the music ([name]:
  /// SetShuffleQueue, SetRepeatMode, SetVolume). Not for a jam (the host's choice).
  Future<void> setMode(String name, Map<String, String> arguments) async {
    final jf = _jf, d = elsewhere;
    if (jf == null || d == null || Jams.isJam(d)) return;
    try {
      await jf.commandDevice(d.sessionId, name, arguments);
    } on JellyfinException catch (e) {
      log('[devices] $name: $e');
    }
    lookSoon();
  }

  Future<void> command(String name, {Duration? at}) async {
    final jf = _jf, d = elsewhere, id = d?.sessionId;
    if (jf == null || d == null || id == null) return;
    if (Jams.isJam(d)) {
      // A guest: only what the host allows (no seeking or stopping).
      final kind = switch (name) {
        'PlayPause' => 'PlayPause',
        'Pause' => pausedOf(d) ? null : 'PlayPause',
        'Unpause' => pausedOf(d) ? 'PlayPause' : null,
        'NextTrack' => 'Next',
        'PreviousTrack' => 'Previous',
        _ => null,
      };
      if (kind != null) await jams.control(kind);
      return;
    }
    // Stopped on purpose: no music to show on through the gap.
    if (name == 'Stop') _last = null;
    // Skipping while it plays: it keeps playing through the change.
    if ((name == 'NextTrack' || name == 'PreviousTrack') && !pausedOf(d)) {
      _settling(id);
    }
    try {
      await jf.controlDevice(id, name, at: at);
    } on JellyfinException catch (e) {
      log('[devices] $name: $e');
    }
    // Show the result soon, not at the next round.
    Timer(const Duration(milliseconds: 600), _refresh);
  }

  /// [d]'s queue and the playing song's place in it: what it shared, when
  /// that still matches its song; else found by the song.
  static ({List<String> ids, int start}) _queueOf(OtherDevice d) {
    final track = d.playing!;
    final ids = d.queue.isEmpty ? [track.id] : d.queue;
    final i = d.queueIndex;
    final start = i != null && i < ids.length && ids[i] == track.id
        ? i
        : ids.indexOf(track.id);
    return (ids: ids, start: start < 0 ? 0 : start);
  }

  /// Continue here: [d]'s queue plays on this device from where it was,
  /// and [d] stops.
  Future<void> continueHere(OtherDevice d, MusicPlayer music) async {
    final jf = _jf, track = d.playing;
    if (jf == null || track == null) return;
    final (:ids, start: at0) = _queueOf(d);
    final at = positionOf(d);
    try {
      final songs = await jf.itemsById(ids);
      final start = songs.indexWhere((s) => s.id == track.id);
      // Its music moves: songs queued for it move with it.
      _pending.removeWhere((p) => p.session == d.sessionId);
      // Started here first (it tells the server), then stopped there: the
      // other device can find where the music went the moment it stops.
      await music.play(
        jf,
        songs,
        // The same song can be queued twice: its shared place decides.
        start: at0 < songs.length && songs[at0].id == track.id
            ? at0
            : (start < 0 ? 0 : start),
        here: true,
      );
      music.seekTo(at);
      await jf.controlDevice(d.sessionId, 'Stop');
    } on JellyfinException catch (e) {
      log('[devices] continue here: $e');
    }
    _refresh();
  }

  /// Songs started or queued here while the music is on another device
  /// (see [MusicPlayer.elsewhere]): they go to that device. False when no
  /// other device has music (or it didn't answer).
  Future<bool> sendSongs(
    String command,
    List<MediaItem> tracks,
    int start,
  ) async {
    final jf = _jf, d = elsewhere;
    if (jf == null || d == null) return false;
    // A guest's songs go into the jam (Add to jam).
    if (Jams.isJam(d)) return jams.add(tracks);
    try {
      await jf.playOnDevice(
        d.sessionId,
        [for (final t in tracks) t.id],
        start: start,
        command: command,
      );
    } on JellyfinException catch (e) {
      log('[devices] $command on ${d.name}: $e');
      return false;
    }
    if (command != 'PlayNow') {
      _pending.add((
        session: d.sessionId,
        command: command,
        ids: [for (final t in tracks) t.id], // emptied as it plays them
        at: DateTime.now(),
      ));
      notifyListeners();
    }
    Timer(const Duration(milliseconds: 800), _refresh);
    return true;
  }

  /// The music moves to [d]: from here, or from the device it's on.
  Future<void> moveTo(OtherDevice d, MusicPlayer music) async {
    final jf = _jf;
    if (jf == null) return;
    try {
      if (music.active) {
        final ids = [for (final t in music.queue) t.id];
        await jf.playOnDevice(
          d.sessionId,
          ids,
          start: music.index,
          at: music.value.position,
        );
        _handOff(d, music.current!, ids, music.index, music.value.position);
        await music.stop();
      } else {
        final from = elsewhere, track = from?.playing;
        if (from == null || track == null || from.sessionId == d.sessionId) {
          return;
        }
        final (:ids, :start) = _queueOf(from);
        final at = positionOf(from);
        await jf.playOnDevice(d.sessionId, ids, start: start, at: at);
        _handOff(d, track, ids, start, at);
        await jf.controlDevice(from.sessionId, 'Stop');
        // Its music moved: songs queued for it moved with it.
        _pending.removeWhere((p) => p.session == from.sessionId);
      }
    } on JellyfinException catch (e) {
      log('[devices] move to ${d.name}: $e');
      return;
    }
    Timer(const Duration(seconds: 1), _refresh);
  }
}

/// The one for the app (the mini player and Now Playing read it; Home
/// attaches it once signed in).
final devices = Devices();

/// [d] with some of it changed; [stopped]: playing nothing.
OtherDevice _but(
  OtherDevice d, {
  bool stopped = false,
  bool? paused,
  Duration? position,
}) => (
  sessionId: d.sessionId,
  name: d.name,
  playing: stopped ? null : d.playing,
  paused: paused ?? d.paused,
  position: position ?? d.position,
  queue: d.queue,
  queueIndex: d.queueIndex,
  repeat: d.repeat,
  shuffle: d.shuffle,
  volume: d.volume,
);
