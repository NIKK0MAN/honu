// A film or episode on another of your devices (the box), as a player: a
// phone's Now Playing shows it and its click wheel controls it (Figma M09):
// play/pause, back and on 10 seconds, seek, subtitles, stop.
import 'dart:async';

import 'package:video_player/video_player.dart';

import '../jellyfin/jellyfin_client.dart';
import '../log.dart';
import 'devices.dart';
import 'music.dart';

class RemoteFilm extends MusicPlayer {
  RemoteFilm() {
    devices.addListener(notifyListeners);
    // Its time moves on between the device's reports.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (playing) notifyListeners();
    });
  }

  late final Timer _tick;

  /// What the side buttons skip.
  static const skip = Duration(seconds: 10);

  OtherDevice? get _device => devices.film;

  /// The device's name (Playing on).
  String? get deviceName => _device?.name;

  @override
  Jellyfin? get jellyfin => devices.jellyfin;

  @override
  MediaItem? get current => _device?.playing;

  @override
  List<MediaItem> get queue => [?current];

  @override
  int get index => 0;

  @override
  MediaItem? get playingFrom => null;

  /// Where a seek just asked for is heading (the device reports it a few
  /// seconds later); quick presses add up from there.
  ({Duration to, DateTime at})? _asked;

  @override
  VideoPlayerValue get value {
    final d = _device;
    if (d == null) return const VideoPlayerValue.uninitialized();
    final paused = devices.pausedOf(d);
    var at = devices.positionOf(d);
    if (_asked case final a?
        when DateTime.now().difference(a.at) < const Duration(seconds: 4)) {
      at = a.to + (paused ? Duration.zero : DateTime.now().difference(a.at));
    }
    return VideoPlayerValue(
      duration: d.playing?.runtime ?? Duration.zero,
      position: at,
      isPlaying: !paused,
      isInitialized: true,
    );
  }

  Future<void> _send(String command, {Duration? at}) async {
    final jf = jellyfin, d = _device;
    if (jf == null || d == null) return;
    try {
      await jf.controlDevice(d.sessionId, command, at: at);
    } on JellyfinException catch (e) {
      log('[remote film] $command: $e');
    }
    devices.lookSoon();
  }

  @override
  void toggle() => _send('PlayPause');

  @override
  void pause() => _send('Pause');

  @override
  void resume() => _send('Unpause');

  /// The wheel's right: on 10 seconds.
  @override
  void next() => seekTo(value.position + skip);

  /// The wheel's left: back 10 seconds.
  @override
  void previous() => seekTo(value.position - skip);

  @override
  void seekTo(Duration at) {
    final total = value.duration;
    final to = at < Duration.zero
        ? Duration.zero
        : total > Duration.zero && at > total
        ? total
        : at;
    _asked = (to: to, at: DateTime.now());
    notifyListeners();
    _send('Seek', at: to);
  }

  /// Subtitles on the device: a track's [index], or -1 for off.
  Future<void> setSubtitles(int index) async {
    final jf = jellyfin, d = _device;
    if (jf == null || d == null) return;
    try {
      await jf.commandDevice(d.sessionId, 'SetSubtitleStreamIndex', {
        'Index': '$index',
      });
    } on JellyfinException catch (e) {
      log('[remote film] subtitles: $e');
    }
  }

  @override
  Future<void> stop() => _send('Stop');

  // A film has no queue, shuffle or repeat.
  @override
  bool get shuffle => false;
  @override
  set shuffle(bool on) {}
  @override
  MusicRepeat get repeat => MusicRepeat.off;
  @override
  set repeat(MusicRepeat mode) {}
  @override
  void jumpTo(int i) {}
  @override
  Future<void> play(
    Jellyfin jf,
    List<MediaItem> tracks, {
    int start = 0,
    MediaItem? from,
    bool here = false,
    bool paused = false,
  }) async {}
  @override
  void playNext(Jellyfin jf, List<MediaItem> tracks, {MediaItem? from}) {}
  @override
  void addToQueue(Jellyfin jf, List<MediaItem> tracks, {MediaItem? from}) {}
  @override
  void move(int i, int by) {}
  @override
  void removeAt(int i) {}

  @override
  void dispose() {
    _tick.cancel();
    devices.removeListener(notifyListeners);
    super.dispose();
  }
}
