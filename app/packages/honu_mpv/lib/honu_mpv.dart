/// Films on the iPhone, played with mpv: video_player's engine there, as fvp
/// is on every other system.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class HonuMpv extends VideoPlayerPlatform {
  /// [log] gets what mpv says.
  HonuMpv({this.log}) {
    _channel.setMethodCallHandler(_heard);
  }

  final void Function(String text)? log;

  static const _channel = MethodChannel('honu/mpv');
  final _events = <int, StreamController<VideoEvent>>{};

  /// Told when mpv has no font for the subtitles it's drawing.
  final _unreadable = <int, void Function()>{};

  Future<T?> _call<T>(
    String what,
    int id, [
    Map<String, Object?> more = const {},
  ]) => _channel.invokeMethod<T>(what, {'id': id, ...more});

  Future<void> _heard(MethodCall call) async {
    final said = (call.arguments as Map).cast<String, Object?>();
    if (call.method == 'log') return log?.call(said['text']! as String);
    if (call.method == 'unreadable') {
      return _unreadable.remove(said['id'])?.call();
    }
    final events = _events[said['id']];
    if (events == null || events.isClosed) return;
    final on = said['on'] == true;
    switch (call.method) {
      case 'ready':
        events.add(
          VideoEvent(
            eventType: VideoEventType.initialized,
            duration: _time(said['duration']),
            size: Size(said['width']! as double, said['height']! as double),
          ),
        );
      case 'buffering':
        events.add(
          VideoEvent(
            eventType: on
                ? VideoEventType.bufferingStart
                : VideoEventType.bufferingEnd,
          ),
        );
      case 'buffered':
        events.add(
          VideoEvent(
            eventType: VideoEventType.bufferingUpdate,
            buffered: [DurationRange(Duration.zero, _time(said['until']))],
          ),
        );
      case 'playing':
        events.add(
          VideoEvent(
            eventType: VideoEventType.isPlayingStateUpdate,
            isPlaying: on,
          ),
        );
      case 'completed':
        events.add(VideoEvent(eventType: VideoEventType.completed));
      case 'error':
        events.addError(
          PlatformException(code: 'mpv', message: said['message'] as String?),
        );
    }
  }

  static Duration _time(Object? seconds) => Duration(
    milliseconds: ((seconds as double? ?? 0).clamp(0, 1e9) * 1000).round(),
  );

  @override
  Future<void> init() => _channel.invokeMethod<void>('init');

  @override
  Future<int?> create(DataSource dataSource) async {
    final id = await _channel.invokeMethod<int>('open', {
      'url': switch (dataSource.uri) {
        final uri? when uri.startsWith('file:') => Uri.parse(uri).toFilePath(),
        final uri => uri,
      },
      'headers': dataSource.httpHeaders,
    });
    if (id != null) _events[id] = StreamController();
    return id;
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) =>
      create(options.dataSource);

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    // Listening now: nothing it says is missed.
    _call<void>('start', playerId);
    return _events[playerId]!.stream;
  }

  @override
  Future<void> dispose(int playerId) async {
    _unreadable.remove(playerId);
    unawaited(_events.remove(playerId)?.close());
    await _call<void>('close', playerId);
  }

  @override
  Future<void> play(int playerId) => _call('play', playerId);

  @override
  Future<void> pause(int playerId) => _call('pause', playerId);

  @override
  Future<void> setLooping(int playerId, bool looping) =>
      _call('loop', playerId, {'on': looping});

  @override
  Future<void> setVolume(int playerId, double volume) =>
      _call('volume', playerId, {'volume': volume});

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) =>
      _call('speed', playerId, {'speed': speed});

  @override
  Future<void> seekTo(int playerId, Duration position) =>
      _call('seek', playerId, {'seconds': position.inMilliseconds / 1000});

  @override
  Future<Duration> getPosition(int playerId) async =>
      _time(await _call<double>('position', playerId));

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<void> setAllowBackgroundPlayback(bool allowBackgroundPlayback) async {}

  @override
  Widget buildView(int playerId) => Texture(textureId: playerId);

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      buildView(options.playerId);

  /// The file's own [track]th sound.
  Future<void> setAudioTrack(int playerId, int track) =>
      _call('audio', playerId, {'track': track});

  /// The file's own [track]th subtitles, or those in a file of their own at
  /// [url]; neither: none. [onUnreadable]: mpv has no font for them.
  Future<void> setSubtitles(
    int playerId, {
    int? track,
    String? url,
    void Function()? onUnreadable,
  }) {
    _unreadable.remove(playerId);
    if (onUnreadable != null) _unreadable[playerId] = onUnreadable;
    return url == null
        ? _call('subtitle', playerId, {'track': track})
        : _call('subtitleFile', playerId, {'url': url});
  }

  /// What's playing and how, for the log.
  Future<String> describe(int playerId) async =>
      await _call<String>('tracks', playerId) ?? 'closed';
}
