// Music without a video surface (every desktop, the TV box and the iPhone,
// where a locked phone stalled the cover's texture and the sound stuttered). fvp's video player
// gives every song with embedded cover art a GPU texture (the picture
// counts as a video track). Moving music between devices made and dropped
// them quickly, and on the box text and pictures turned to noise. This
// plays the song with mdk directly, its video and subtitles off, and never
// asks for a texture. It stands in for the video player's controller, so
// MusicPlayer uses it unchanged.
import 'dart:async';
import 'dart:io';

import 'package:fvp/mdk.dart' as mdk;
import 'package:video_player/video_player.dart';

class SoundOnlyController extends VideoPlayerController {
  SoundOnlyController(super.uri, {super.httpHeaders}) : super.networkUrl();

  final _player = mdk.Player();
  Timer? _tick;
  StreamSubscription<Object?>? _status;
  bool _gone = false;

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
    // A locked iPhone reads and decodes in slower bursts: 30 s read ahead
    // (not mdk's 4) so the sound doesn't run dry and stutter.
    if (Platform.isIOS) _player.setBufferRange(min: 1000, max: 30000);
    if (httpHeaders.isNotEmpty) {
      _player.setProperty(
        'avio.headers',
        httpHeaders.entries.map((e) => '${e.key}: ${e.value}\r\n').join(),
      );
    }
    _player.media = dataSource;
    final ok = await (_preparing = _player.prepare());
    if (_gone) return;
    if (ok < 0) throw StateError('Can’t open $dataSource ($ok)');
    // Over when playback stops by itself, not at MediaStatus.end: that's
    // the end of reading the file, and the seconds still buffered were cut.
    _status = _player.onStateChanged.listen((s) {
      if (s.newValue == mdk.PlaybackState.stopped && !_gone) {
        value = value.copyWith(
          isPlaying: false,
          isCompleted: true,
          position: value.duration,
        );
      }
    });
    // The position, a few times a second while playing.
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!_gone && value.isPlaying) {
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
    _player.state = mdk.PlaybackState.playing;
    value = value.copyWith(isPlaying: true, isCompleted: false);
  }

  @override
  Future<void> pause() async {
    if (_gone) return;
    _player.state = mdk.PlaybackState.paused;
    value = value.copyWith(
      isPlaying: false,
      position: Duration(milliseconds: _player.position),
    );
  }

  @override
  Future<void> seekTo(Duration position) async {
    if (_gone) return;
    value = value.copyWith(position: position, isCompleted: false);
    await _player.seek(position: position.inMilliseconds);
  }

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
    await super.dispose();
  }
}
