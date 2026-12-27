// Another device's music, as a player: Now Playing shows its
// song and queue, and its buttons control that device, shuffle and repeat
// included. Reordering its queue does nothing (yet).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import '../jellyfin/jellyfin_client.dart';
import 'devices.dart';
import 'jams.dart';
import 'music.dart';

/// Another device as a player. Its queue isn't changed from here: these must
/// do nothing, or [MusicPlayer]'s own would start playing on this one.
abstract class RemotePlayer extends MusicPlayer {
  @override
  Jellyfin? get jellyfin => devices.jellyfin;

  @override
  MediaItem? get playingFrom => null;

  @override
  void playNext(Jellyfin jf, List<MediaItem> tracks, {MediaItem? from}) {}
  @override
  void addToQueue(Jellyfin jf, List<MediaItem> tracks, {MediaItem? from}) {}
  @override
  void move(int i, int by) {}
  @override
  void removeAt(int i) {}
}

class RemoteMusic extends RemotePlayer {
  RemoteMusic() {
    devices.addListener(_changed);
    // Its song moves on between the device's reports.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (playing) notifyListeners();
    });
    _changed();
  }

  late final Timer _tick;

  /// Songs fetched so far, by id.
  final _byId = <String, MediaItem>{};

  /// Asked for already: one you can't see never comes.
  final _wanted = <String>{};

  /// Songs seen playing since this page opened: not shown again from a
  /// stale queue report (some apps report songs already played).
  final _played = <String>{};
  String? _lastNow;

  OtherDevice? get _device => devices.elsewhere;

  /// The queue as shown: the playing song first, what the device last
  /// reported after it (minus songs already played), and songs queued
  /// here that it hasn't reported yet.
  List<String> _ids() {
    final d = _device;
    if (d == null) return const [];
    final now = d.playing?.id;
    // A Honu device shares its queue exactly (queueIndex set): shown as it
    // is. Other apps' reports can be stale, so songs seen played are left
    // out of those.
    final exact = d.queueIndex != null;
    final ids = [
      for (final id in d.queue)
        if (exact || id == now || !_played.contains(id)) id,
    ];
    if (now != null && !ids.contains(now)) ids.insert(0, now);
    for (final p in devices.pendingFor(d)) {
      final fresh = [
        for (final id in p.ids)
          if (!ids.contains(id)) id,
      ];
      if (p.command == 'PlayNext') {
        ids.insertAll(ids.indexOf(now ?? '') + 1, fresh);
      } else {
        ids.addAll(fresh);
      }
    }
    return ids;
  }

  void _changed() {
    final d = _device, jf = devices.jellyfin;
    // The device said what it's set to: that stands now.
    if (d?.repeat == _askedRepeat?.server) _askedRepeat = null;
    if (d?.shuffle == _askedShuffle) _askedShuffle = null;
    // Its volume, unless it was just set here (its report may be older).
    if (d?.volume case final v?
        when DateTime.now().difference(_volumeAskedAt).inSeconds >= 3) {
      _volumeFromDevice = true;
      _volume.value = v;
      _volumeFromDevice = false;
    }
    final now = d?.playing;
    if (now != null) {
      _byId[now.id] = now;
      if (_lastNow != null && _lastNow != now.id) _played.add(_lastNow!);
      _played.remove(now.id);
      _lastNow = now.id;
    }
    notifyListeners();
    if (jf == null) return;
    final missing = [
      for (final id in _ids())
        if (!_byId.containsKey(id) && _wanted.add(id)) id,
    ];
    if (missing.isEmpty) return;
    jf.itemsById(missing).then((songs) {
      for (final s in songs) {
        _byId[s.id] = s;
      }
      notifyListeners();
    }, onError: (Object _) => _wanted.removeAll(missing));
  }

  @override
  List<MediaItem> get queue => [for (final id in _ids()) ?_byId[id]];

  @override
  int get index {
    final d = _device, id = d?.playing?.id;
    final q = queue;
    // The shared place, when it's that song (a song can be queued twice).
    if (d?.queueIndex case final i? when i < q.length && q[i].id == id) {
      return i;
    }
    final i = q.indexWhere((s) => s.id == id);
    return i < 0 ? 0 : i;
  }

  @override
  MediaItem? get current => _device?.playing;

  @override
  VideoPlayerValue get value {
    final d = _device;
    if (d == null) return const VideoPlayerValue.uninitialized();
    return VideoPlayerValue(
      duration: d.playing?.runtime ?? Duration.zero,
      position: devices.positionOf(d),
      isPlaying: !devices.pausedOf(d),
      isInitialized: true,
    );
  }

  // Shuffle and repeat: as that device last reported them, or as just
  // asked for (until it reports again).
  MusicRepeat? _askedRepeat;
  bool? _askedShuffle;

  @override
  MusicRepeat get repeat =>
      _askedRepeat ??
      switch (_device?.repeat) {
        'RepeatAll' => MusicRepeat.all,
        'RepeatOne' => MusicRepeat.one,
        _ => MusicRepeat.off,
      };

  @override
  set repeat(MusicRepeat mode) {
    _askedRepeat = mode;
    notifyListeners();
    devices.setMode('SetRepeatMode', {'RepeatMode': mode.server});
  }

  @override
  bool get shuffle => _askedShuffle ?? _device?.shuffle ?? false;

  @override
  set shuffle(bool on) {
    _askedShuffle = on;
    notifyListeners();
    devices.setMode('SetShuffleQueue', {
      'ShuffleMode': on ? 'Shuffle' : 'Sorted',
    });
  }

  /// That device's volume (0–1), as it last reported it; setting it sends
  /// it there. In a jam, the host's (guests change it when the host lets
  /// them skip, pause and adjust volume).
  ValueNotifier<double>? get volume => _device == null ? null : _volume;

  late final _volume = ValueNotifier<double>(_device?.volume ?? 1)
    ..addListener(_volumeSet);
  bool _volumeFromDevice = false;
  DateTime _volumeAskedAt = DateTime(0);
  Timer? _volumeSend;

  void _volumeSet() {
    if (_volumeFromDevice) return;
    _volumeAskedAt = DateTime.now();
    // Once the slider rests, not at every step of a drag.
    _volumeSend?.cancel();
    _volumeSend = Timer(const Duration(milliseconds: 150), () {
      final level = (_volume.value * 100).round(), d = _device;
      if (d != null && Jams.isJam(d)) {
        jams.control('Volume', volume: level);
      } else {
        devices.setMode('SetVolume', {'Volume': '$level'});
      }
    });
  }

  @override
  void toggle() => devices.command('PlayPause');

  @override
  void pause() => devices.command('Pause');

  @override
  void resume() => devices.command('Unpause');

  @override
  void next() => devices.command('NextTrack');

  @override
  void previous() => devices.command('PreviousTrack');

  @override
  void seekTo(Duration at) => devices.command('Seek', at: at);

  /// Plays from song [i] of [queue] (as shown) on that device.
  @override
  void jumpTo(int i) {
    final d = _device, jf = devices.jellyfin, songs = queue;
    if (d == null || jf == null || i < 0 || i >= songs.length) return;
    if (Jams.isJam(d)) return; // a jam's host decides what plays
    jf
        .playOnDevice(d.sessionId, [for (final s in songs) s.id], start: i)
        .catchError((Object _) {});
  }

  /// Songs picked on Now Playing play on that device.
  @override
  Future<void> play(
    Jellyfin jf,
    List<MediaItem> tracks, {
    int start = 0,
    MediaItem? from,
    bool here = false,
    bool paused = false,
    bool wait = true,
  }) async {
    final d = _device;
    if (d == null || tracks.isEmpty) return;
    // In a jam, a picked song is added to it.
    if (Jams.isJam(d)) {
      await jams.add([tracks[start.clamp(0, tracks.length - 1)]]);
      return;
    }
    await jf.playOnDevice(d.sessionId, [
      for (final t in tracks) t.id,
    ], start: start);
  }

  @override
  Future<void> stop() => devices.command('Stop');

  // Not for another device's queue (yet).

  @override
  void dispose() {
    _tick.cancel();
    _volumeSend?.cancel();
    _volume.dispose();
    devices.removeListener(_changed);
    super.dispose();
  }
}
