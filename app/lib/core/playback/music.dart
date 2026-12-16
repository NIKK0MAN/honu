// Music playback for the whole app (PRD MU-2): one queue that keeps
// playing while you browse. Screens listen to it; the album page, Now
// Playing and (next step) the mini player all show the same state.
import 'keep_awake.dart';
import 'native_song.dart';
import 'sound_only.dart';
import 'volume.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../downloads.dart';
import '../jellyfin/jellyfin_client.dart';
import '../log.dart';

/// What happens at the end of a song (and of the queue).
enum MusicRepeat {
  off('Off'),
  all('All'),
  one('This song');

  const MusicRepeat(this.label);
  final String label;

  /// Jellyfin's name for it (reports and commands between devices).
  String get server => switch (this) {
    off => 'RepeatNone',
    all => 'RepeatAll',
    one => 'RepeatOne',
  };
}

class MusicPlayer extends ChangeNotifier {
  MusicPlayer() {
    appVolume.addListener(_volumeChanged);
  }

  Timer? _volumeReport;

  void _volumeChanged() {
    _player?.setVolume(appVolume.value);
    // Your other devices see the new level once it settles.
    _volumeReport?.cancel();
    _volumeReport = Timer(
      const Duration(milliseconds: 400),
      () => _send(PlaybackPhase.progress),
    );
  }

  @override
  void dispose() {
    appVolume.removeListener(_volumeChanged);
    _volumeReport?.cancel();
    super.dispose();
  }

  Jellyfin? _jf;
  VideoPlayerController? _player;
  List<MediaItem> _queue = const [];
  int _index = 0;
  Timer? _report;
  bool _wasPlaying = false;

  /// Where each queued song came from (the album or playlist it was
  /// started from; null for songs added one by one).
  List<MediaItem?> _from = const [];

  // Every change passes here: awake while a song plays.
  @override
  void notifyListeners() {
    // Only sound from this device keeps it awake.
    keepAwake(this, _player?.value.isPlaying ?? false);
    _shareQueue();
    super.notifyListeners();
  }

  /// What was last shared with your other devices (MU-7).
  String _shared = '';

  /// Seeks so far: each one is shared (see [_shareQueue]).
  int _seeks = 0;

  /// Shares the queue when it, the playing song, play/pause or the place
  /// in the song (a seek) changed, so moving the music to another device
  /// takes it as it is now. In between, the other device counts on from
  /// the shared moment.
  void _shareQueue() {
    final jf = _jf;
    if (jf == null) return; // another device's music (RemoteMusic), or none
    final ids = [for (final t in _queue) t.id];
    final v = value;
    // Started: shared once the player is actually going (a moved song seeks
    // right after starting).
    final key = '$_index ${v.isPlaying} $_seeks ${ids.join(',')}';
    if (key == _shared) return;
    _shared = key;
    jf.shareQueue(ids, _index, position: v.position, playing: v.isPlaying);
  }

  /// The album or playlist the current song plays from, for Now Playing: the
  /// one it was started from, or (a song added to the queue) its own album.
  MediaItem? get playingFrom {
    final track = current;
    if (track == null) return null;
    final from = _from[_index.clamp(0, _from.length - 1)];
    if (from != null) return from;
    final albumId = track.albumId;
    return albumId == null
        ? null
        : MediaItem({
            'Id': albumId,
            'Type': 'MusicAlbum',
            'Name': track.album ?? '',
          });
  }

  MusicRepeat _repeat = MusicRepeat.off;
  MusicRepeat get repeat => _repeat;
  set repeat(MusicRepeat mode) {
    _repeat = mode;
    notifyListeners();
    _send(PlaybackPhase.progress); // your other devices see it at once
  }

  // Shuffle reorders the songs after the current one; the order from before
  // is kept, so turning it off puts the queue back.
  bool _shuffle = false;
  List<MediaItem>? _order;
  List<MediaItem?>? _orderFrom;
  bool get shuffle => _shuffle;
  set shuffle(bool on) {
    if (on == _shuffle) return;
    _shuffle = on;
    if (on) {
      _shuffleFrom(_index);
    } else {
      _unshuffle();
    }
    notifyListeners();
    _send(PlaybackPhase.progress);
  }

  void _shuffleFrom(int keep) {
    if (_queue.isEmpty) return;
    _order = List.of(_queue);
    _orderFrom = List.of(_from);
    final rest = [for (var i = 0; i < _queue.length; i++) i]
      ..removeAt(keep)
      ..shuffle();
    _queue = [_order![keep], for (final i in rest) _order![i]];
    _from = [_orderFrom![keep], for (final i in rest) _orderFrom![i]];
    _index = 0;
  }

  void _unshuffle() {
    final order = _order, orderFrom = _orderFrom, now = current;
    _order = _orderFrom = null;
    if (order == null || orderFrom == null || now == null) return;
    // Songs removed meanwhile stay out; songs added meanwhile go last.
    final kept = [
      for (final (i, t) in order.indexed)
        if (_queue.any((q) => identical(q, t))) (t, orderFrom[i]),
    ];
    final added = [
      for (final (i, t) in _queue.indexed)
        if (!order.any((o) => identical(o, t))) (t, _from[i]),
    ];
    final all = [...kept, ...added];
    _queue = [for (final e in all) e.$1];
    _from = [for (final e in all) e.$2];
    _index = _queue.indexWhere((t) => identical(t, now));
  }

  /// The server the queue plays from.
  Jellyfin? get jellyfin => _jf;

  List<MediaItem> get queue => _queue;
  int get index => _index;
  MediaItem? get current =>
      _queue.isEmpty ? null : _queue[_index.clamp(0, _queue.length - 1)];
  bool get active => current != null;

  VideoPlayerValue get value =>
      _player?.value ?? const VideoPlayerValue.uninitialized();
  bool get playing => value.isPlaying;

  /// While nothing plays here, the music may be on another of your devices
  /// (MU-7): then songs started or queued here go there. [command] is
  /// PlayNow, PlayNext or PlayLast; true when that device took them.
  Future<bool> Function(String command, List<MediaItem> tracks, int start)?
  elsewhere;

  /// Plays [tracks] from [start], replacing the queue; on the device with
  /// the music if that's another one, unless [here].
  Future<void> play(
    Jellyfin jf,
    List<MediaItem> tracks, {
    int start = 0,
    MediaItem? from,
    bool here = false,
    bool paused = false,
  }) async {
    if (tracks.isEmpty) return;
    if (!here && !active) {
      if (await elsewhere?.call('PlayNow', tracks, start) ?? false) return;
    }
    _jf = jf;
    _queue = List.of(tracks);
    _from = List.filled(tracks.length, from);
    _order = _orderFrom = null;
    if (_shuffle) {
      _shuffleFrom(start.clamp(0, tracks.length - 1));
      start = 0;
    }
    await _load(start, paused: paused);
  }

  // The next song, opened during the last seconds of this one, so it
  // starts the moment this ends (MU-3: no pause to load between songs).
  VideoPlayerController? _ready;
  MediaItem? _readyTrack;

  void _dropReady() {
    unawaited(_ready?.dispose());
    _ready = null;
    _readyTrack = null;
  }

  /// The song that follows this one on its own (not skipping), if any.
  int? get _following => switch (_repeat) {
    MusicRepeat.one => null, // the same song again: starts from the top
    _ when _index + 1 < _queue.length => _index + 1,
    MusicRepeat.all when _queue.isNotEmpty => 0,
    _ => null,
  };

  void _preloadNext() {
    final jf = _jf, i = _following;
    if (jf == null || i == null || _ready != null) return;
    final track = _queue[i];
    final next = _song(_songUri(jf, track), httpHeaders: jf.headers);
    _ready = next;
    _readyTrack = track;
    next.initialize().catchError((Object _) {
      if (_ready == next) _dropReady();
    });
  }

  /// Opens song [i] and plays it ([paused]: ready, but not started).
  Future<void> _load(int i, {bool paused = false}) async {
    final jf = _jf;
    if (jf == null || i < 0 || i >= _queue.length) return;
    _stopReporting();
    final old = _player;
    old?.removeListener(_changed);
    _index = i;
    notifyListeners();
    final track = _queue[i];
    // Already opened (the one that follows): no wait. Anything else
    // opened ahead is dropped.
    final reuse = identical(_readyTrack, track) ? _ready : null;
    if (reuse == null) _dropReady();
    _ready = null;
    _readyTrack = null;
    final player = reuse ?? _song(_songUri(jf, track), httpHeaders: jf.headers);
    _player = player;
    unawaited(old?.dispose()); // closing the last song never holds up the next
    try {
      if (!player.value.isInitialized) await player.initialize();
      await player.setVolume(appVolume.value);
      if (!paused) await player.play();
    } on Object catch (e) {
      log('[music] ${track.name}: $e');
      notifyListeners();
      return;
    }
    if (_player != player) return; // skipped again meanwhile
    _wasPlaying = true;
    player.addListener(_changed);
    _send(PlaybackPhase.started);
    _report = Timer.periodic(const Duration(seconds: 10), (_) {
      // Paused under a film: quiet, or this device's now playing (one
      // session for both) would swap between them on other devices.
      if (!underVideo || playing) _send(PlaybackPhase.progress);
    });
    notifyListeners();
  }

  /// A film's open in the player here (it paused this music).
  bool get underVideo => _underVideo;
  bool _underVideo = false;
  set underVideo(bool on) {
    _underVideo = on;
    // The film closed: this music says it's still here (paused) just
    // after the film's last report, so other devices go from the film
    // straight to it rather than to nothing for up to 10 s.
    if (!on && active) {
      Future<void>.delayed(const Duration(seconds: 1), () {
        if (active && !_underVideo) _send(PlaybackPhase.progress);
      });
    }
  }

  void _changed() {
    final v = value;
    if (v.isCompleted) {
      // On to the next song (or this one again); the end of the queue
      // stops, or starts over when repeating everything.
      if (_repeat == MusicRepeat.one) {
        _load(_index);
      } else if (_index + 1 < _queue.length) {
        _load(_index + 1);
      } else if (_repeat == MusicRepeat.all) {
        _load(0);
      } else {
        _stopReporting();
      }
    } else if (v.isPlaying != _wasPlaying) {
      _wasPlaying = v.isPlaying;
      _send(PlaybackPhase.progress);
    }
    // The last seconds: open the next song now.
    if (v.isPlaying &&
        v.duration > Duration.zero &&
        v.duration - v.position < const Duration(seconds: 12)) {
      _preloadNext();
    }
    notifyListeners();
  }

  void _send(PlaybackPhase phase) {
    final jf = _jf, track = current;
    if (jf == null || track == null) return;
    jf
        .reportPlayback(
          phase,
          track,
          value.position,
          // Started: playing, though the player may not say so yet (other
          // devices showed it paused until the next report, 10 s later).
          paused: phase == PlaybackPhase.started ? false : !playing,
          // The whole queue, so another device can take it over (MU-7).
          queue: [for (final t in _queue) t.id],
          repeat: _repeat.server,
          shuffle: _shuffle,
          volume: appVolume.value,
        )
        .catchError((Object _) {});
  }

  void _stopReporting() {
    if (_report == null) return;
    _report?.cancel();
    _report = null;
    _send(PlaybackPhase.stopped);
  }

  /// Pauses (a film or episode is starting).
  void pause() => _player?.pause();

  void toggle() => playing ? _player?.pause() : _player?.play();

  /// Carries on (remote control, MU-7).
  void resume() => _player?.play();

  /// Jumps within the song (remote control, MU-7).
  void seekTo(Duration at) {
    _seeks++;
    _player?.seekTo(at);
  }

  /// Next song; previous restarts the song unless it's just begun.
  void next() => _load(
    _index + 1 < _queue.length || _repeat != MusicRepeat.all ? _index + 1 : 0,
  );
  void previous() => value.position > const Duration(seconds: 3)
      ? seekTo(Duration.zero)
      : _load(_index - 1);

  void jumpTo(int i) => _load(i);

  /// Puts [tracks] right after the current song (or plays them if nothing
  /// is). [from]: the album they belong to, for Now Playing.
  void playNext(Jellyfin jf, List<MediaItem> tracks, {MediaItem? from}) =>
      _elsewhereOr('PlayNext', tracks, () {
        _insert(jf, tracks, _index + 1, from);
      });

  /// Puts [tracks] at the end of the queue (or plays them if nothing is).
  void addToQueue(Jellyfin jf, List<MediaItem> tracks, {MediaItem? from}) =>
      _elsewhereOr('PlayLast', tracks, () {
        _insert(jf, tracks, _queue.length, from);
      });

  /// To the other device's queue when the music is there, else [here].
  void _elsewhereOr(String command, List<MediaItem> tracks, VoidCallback here) {
    final send = elsewhere;
    if (active || send == null) return here();
    send(command, tracks, 0).then((took) {
      if (!took) here();
    });
  }

  void _insert(Jellyfin jf, List<MediaItem> tracks, int at, MediaItem? from) {
    if (tracks.isEmpty) return;
    if (!active) {
      play(jf, tracks, from: from);
      return;
    }
    _queue = [..._queue]..insertAll(at, tracks);
    _from = [..._from]..insertAll(at, List.filled(tracks.length, from));
    notifyListeners();
  }

  /// Moves song [i] one place [by] (−1 up, 1 down); the playing song
  /// keeps playing wherever it ends up.
  void move(int i, int by) {
    final to = i + by;
    if (by.abs() != 1 || i < 0 || to < 0 || i >= _queue.length) return;
    if (to >= _queue.length) return;
    List<T> swap<T>(List<T> l) => [...l]
      ..[i] = l[to]
      ..[to] = l[i];
    _queue = swap(_queue);
    _from = swap(_from);
    if (_index == i) {
      _index = to;
    } else if (_index == to) {
      _index = i;
    }
    notifyListeners();
  }

  /// Moves song [from] to place [to] (a dragged song dropped), one place at
  /// a time with [move].
  void reorder(int from, int to) {
    while (from != to) {
      final by = to > from ? 1 : -1;
      move(from, by);
      from += by;
    }
  }

  /// Takes song [i] out of the queue; removing the current one moves on.
  void removeAt(int i) {
    if (i < 0 || i >= _queue.length) return;
    if (i == _index) {
      if (_queue.length == 1) {
        stop();
        return;
      }
      _queue = [..._queue]..removeAt(i);
      _from = [..._from]..removeAt(i);
      _load(i.clamp(0, _queue.length - 1));
      return;
    }
    _queue = [..._queue]..removeAt(i);
    _from = [..._from]..removeAt(i);
    if (i < _index) _index--;
    notifyListeners();
  }

  /// Stops and clears the queue (signing out, switching profile).
  Future<void> stop() async {
    _stopReporting();
    _dropReady();
    final old = _player;
    _player = null;
    _queue = const [];
    _from = const [];
    _order = _orderFrom = null;
    old?.removeListener(_changed);
    unawaited(old?.dispose());
    notifyListeners();
  }
}

/// Songs play sound only (see [SoundOnlyController]): set at launch on
/// Linux (the TV box); off in tests, which fake the video player.
bool soundOnlyMusic = false;

/// Songs play through Apple's own player (the iPhone); off in tests.
bool nativeMusic = false;

/// A song's player: Apple's when [nativeMusic], sound only when
/// [soundOnlyMusic], else the video player's own.
VideoPlayerController _song(
  Uri uri, {
  Map<String, String> httpHeaders = const {},
}) => nativeMusic
    ? NativeSongController(uri, httpHeaders: httpHeaders)
    : soundOnlyMusic
    ? SoundOnlyController(uri, httpHeaders: httpHeaders)
    : uri.isScheme('file')
    ? VideoPlayerController.file(
        File(uri.toFilePath()),
        videoPlayerOptions: _background,
      )
    : VideoPlayerController.networkUrl(
        uri,
        httpHeaders: httpHeaders,
        videoPlayerOptions: _background,
      );

/// Music plays on with the phone locked or in another app (the player
/// pauses itself in the background otherwise; films still do).
final _background = VideoPlayerOptions(allowBackgroundPlayback: true);

/// A song's saved copy on this device, else the server's file.
Uri _songUri(Jellyfin jf, MediaItem track) => switch (downloads.fileOf(
  track.id,
)) {
  final f? => Uri.file(f.path),
  null => Uri.parse(nativeMusic ? jf.appleAudioUrl(track) : jf.audioUrl(track)),
};
