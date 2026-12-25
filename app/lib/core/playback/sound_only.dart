// Music without a video surface (every desktop and the TV box). fvp's video player
// gives every song with embedded cover art a GPU texture (the picture
// counts as a video track). Moving music between devices made and dropped
// them quickly, and on the box text and pictures turned to noise. This
// plays the song with mdk directly, its video and subtitles off, and never
// asks for a texture. It stands in for the video player's controller, so
// MusicPlayer uses it unchanged.
import 'dart:async';

import 'package:fvp/mdk.dart' as mdk;
import 'package:video_player/video_player.dart';

import '../log.dart';
import 'song_copy.dart';

class SoundOnlyController extends VideoPlayerController {
  SoundOnlyController(super.uri, {super.httpHeaders}) : super.networkUrl();

  final _player = mdk.Player();
  Timer? _tick;
  StreamSubscription<Object?>? _status;
  bool _gone = false;

  /// The server's song, kept here while it's open: jumps are quick.
  SongCopy? _copy;

  /// Where a jump goes, until it's there.
  Duration? _target;
  Future<void>? _jumping;

  /// Opening the song: closing it waits for this (freeing the player while
  /// it was still opening crashed when songs were skipped quickly).
  Future<int>? _preparing;

  @override
  Future<void> initialize() async {
    _player
      ..activeVideoTracks = []
      ..activeSubtitleTracks = []
      ..setProperty('avio.reconnect', '1')
      ..setProperty('avio.reconnect_delay_max', '7');
    if (dataSource.startsWith('http')) {
      final copy = await SongCopy.open(Uri.parse(dataSource), httpHeaders);
      if (_gone) return unawaited(copy?.close());
      _copy = copy;
    }
    if (_copy == null && httpHeaders.isNotEmpty) {
      _player.setProperty(
        'avio.headers',
        httpHeaders.entries.map((e) => '${e.key}: ${e.value}\r\n').join(),
      );
    }
    _player.media = _copy?.address.toString() ?? dataSource;
    final ok = await (_preparing = _player.prepare());
    if (_gone) return;
    if (ok < 0) throw StateError('Can’t open $dataSource ($ok)');
    // Over when playback stops by itself, not at MediaStatus.end: that's
    // the end of reading the file, and the seconds still buffered were cut.
    _status = _player.onStateChanged.listen((s) {
      if (_gone) return;
      // Told to play the moment it opened, the engine can still pause itself
      // as it finishes opening: the song showed as playing, silent at 0:00.
      if (s.newValue == mdk.PlaybackState.paused && value.isPlaying) {
        _player.state = mdk.PlaybackState.playing;
      }
      if (s.newValue == mdk.PlaybackState.stopped) {
        value = value.copyWith(
          isPlaying: false,
          isCompleted: true,
          position: value.duration,
        );
      }
    });
    // The position, a few times a second while playing.
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!_gone && value.isPlaying && _target == null) {
        value = value.copyWith(
          position: Duration(milliseconds: _player.position),
        );
      }
    });
    value = value.copyWith(
      isInitialized: true,
      duration: Duration(milliseconds: _player.mediaInfo.duration),
    );
  }

  @override
  Future<void> play() async {
    if (_gone) return;
    // Jumped while paused: there first, not a moment of the old place.
    if (_target != null) unawaited(_jump());
    _player.state = mdk.PlaybackState.playing;
    value = value.copyWith(isPlaying: true, isCompleted: false);
  }

  @override
  Future<void> pause() async {
    if (_gone) return;
    _player.state = mdk.PlaybackState.paused;
    value = value.copyWith(
      isPlaying: false,
      position: _target ?? Duration(milliseconds: _player.position),
    );
  }

  @override
  Future<void> seekTo(Duration position) async {
    if (_gone) return;
    value = value.copyWith(position: position, isCompleted: false);
    _target = position;
    // Paused, the engine only says it's there once it plays again.
    if (value.isPlaying) await _jump();
  }

  /// One at a time (the engine drops a jump made during another), and on to
  /// the newest place asked for.
  Future<void> _jump() => _jumping ??= () async {
    final took = Stopwatch()..start();
    for (Duration? to; !_gone && _target != to;) {
      to = _target!;
      await _player.seek(position: to.inMilliseconds);
    }
    _target = _jumping = null;
    if (took.elapsedMilliseconds > 400) {
      log(
        '[music] slow jump: ${took.elapsedMilliseconds} ms, '
        'copy=${_copy != null}',
      );
    }
  }();

  @override
  Future<void> setVolume(double volume) async {
    if (!_gone) _player.volume = volume.clamp(0.0, 1.0);
  }

  @override
  Future<void> dispose() async {
    if (_gone) return;
    _gone = true;
    _tick?.cancel();
    await _status?.cancel();
    await _preparing?.catchError((Object _) => -1);
    _player.state = mdk.PlaybackState.stopped;
    _player.dispose();
    unawaited(_copy?.close());
    await super.dispose();
  }
}
