// Songs on the iPhone through Apple's own player (AVPlayer, in
// ios/Runner/AppDelegate.swift): mdk's sound reached iOS late with the phone
// locked and glitched. It stands in for the video player's controller, as
// SoundOnlyController does, so MusicPlayer uses it unchanged.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

const _channel = MethodChannel('honu/song');

/// Open songs by id, for the native side's "this one ended".
final _open = <int, NativeSongController>{};
var _nextId = 0;
var _listening = false;

/// Downloaded files Apple's player opens (anything else plays through mdk).
const nativeSongFiles = {
  'mp3',
  'm4a',
  'aac',
  'mp4',
  'flac',
  'alac',
  'wav',
  'aif',
  'aiff',
  'caf',
};

class NativeSongController extends VideoPlayerController {
  NativeSongController(super.uri, {super.httpHeaders}) : super.networkUrl();

  final int _id = _nextId++;
  Timer? _tick;
  bool _gone = false;

  @override
  Future<void> initialize() async {
    if (!_listening) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'ended') _open[call.arguments as int]?._ended();
      });
    }
    _open[_id] = this;
    final ms = await _channel.invokeMethod<int>('open', {
      'id': _id,
      'url': dataSource,
      'headers': httpHeaders,
    });
    if (_gone) return;
    // The position, a few times a second while playing.
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) async {
      if (_gone || !value.isPlaying) return;
      final at = await _channel.invokeMethod<int>('position', {'id': _id});
      if (!_gone && at != null && value.isPlaying) {
        value = value.copyWith(position: Duration(milliseconds: at));
      }
    });
    value = value.copyWith(
      isInitialized: true,
      duration: Duration(milliseconds: ms ?? 0),
    );
  }

  void _ended() {
    if (_gone) return;
    value = value.copyWith(
      isPlaying: false,
      isCompleted: true,
      position: value.duration,
    );
  }

  Future<void> _call(String method, [Map<String, Object?> args = const {}]) =>
      _gone
      ? Future.value()
      : _channel.invokeMethod<void>(method, {'id': _id, ...args});

  @override
  Future<void> play() async {
    value = value.copyWith(isPlaying: true, isCompleted: false);
    await _call('play');
  }

  @override
  Future<void> pause() async {
    value = value.copyWith(isPlaying: false);
    await _call('pause');
  }

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position, isCompleted: false);
    await _call('seek', {'ms': position.inMilliseconds});
  }

  @override
  Future<void> setVolume(double volume) =>
      _call('volume', {'volume': volume.clamp(0.0, 1.0)});

  @override
  Future<void> dispose() async {
    if (_gone) return;
    await _call('close');
    _gone = true;
    _tick?.cancel();
    _open.remove(_id);
    await super.dispose();
  }
}
