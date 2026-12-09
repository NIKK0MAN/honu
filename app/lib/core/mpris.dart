// Linux's Now Playing and media keys (PRD MU-6): MPRIS on the session bus.
// GNOME, KDE and other desktops show the song in their media controls and
// send the media keys here; playerctl and friends work too. Pure Dart (the
// dbus package): no native code in the runner.
import 'package:dbus/dbus.dart';

import 'log.dart';

/// What's playing, as the bridge shares it; null: nothing.
typedef NowPlayingInfo = ({
  String id,
  String title,
  String artist,
  String album,
  Duration duration,
  Duration position,
  bool playing,

  /// The cover as a local file, when fetched.
  String? artPath,
});

class Mpris extends DBusObject {
  Mpris(this.onCommand) : super(DBusObjectPath('/org/mpris/MediaPlayer2'));

  /// play, pause, toggle, next, previous, or seek (with a position).
  final void Function(String name, {Duration? position}) onCommand;

  static const _root = 'org.mpris.MediaPlayer2';
  static const _player = 'org.mpris.MediaPlayer2.Player';

  DBusClient? _bus;
  NowPlayingInfo? _now;
  DateTime _at = DateTime.now(); // when _now's position was right

  Future<void> start() async {
    try {
      final bus = DBusClient.session();
      await bus.requestName('$_root.honu');
      await bus.registerObject(this);
      _bus = bus;
    } on Object catch (e) {
      log('[mpris] $e'); // no session bus: no media keys, nothing else lost
    }
  }

  Future<void> stop() async => _bus?.close();

  /// The song changed, or play/pause, or a seek.
  void update(NowPlayingInfo? now) {
    final was = _now;
    _now = now;
    _at = DateTime.now();
    if (_bus == null) return;
    emitPropertiesChanged(
      _player,
      changedProperties: {
        'PlaybackStatus': _status(),
        'Metadata': _metadata(),
        'CanPlay': DBusBoolean(now != null),
        'CanPause': DBusBoolean(now != null),
        'CanGoNext': DBusBoolean(now != null),
        'CanGoPrevious': DBusBoolean(now != null),
        'CanSeek': DBusBoolean(now != null),
      },
    );
    // A jump in the song (not just playing on): tell listeners.
    if (now != null && was?.id == now.id) {
      emitSignal(_player, 'Seeked', [DBusInt64(now.position.inMicroseconds)]);
    }
  }

  Duration get _position {
    final now = _now;
    if (now == null) return Duration.zero;
    return now.playing
        ? now.position + DateTime.now().difference(_at)
        : now.position;
  }

  DBusValue _status() => DBusString(
    _now == null
        ? 'Stopped'
        : _now!.playing
        ? 'Playing'
        : 'Paused',
  );

  DBusValue _metadata() {
    final now = _now;
    if (now == null) {
      return DBusDict.stringVariant({
        'mpris:trackid': DBusObjectPath(
          '/org/mpris/MediaPlayer2/TrackList/NoTrack',
        ),
      });
    }
    // Track ids are object paths: letters, digits and _ only.
    final safe = now.id.replaceAll(RegExp('[^A-Za-z0-9_]'), '_');
    return DBusDict.stringVariant({
      'mpris:trackid': DBusObjectPath('/org/honu/track/t$safe'),
      'mpris:length': DBusInt64(now.duration.inMicroseconds),
      'xesam:title': DBusString(now.title),
      if (now.artist.isNotEmpty) 'xesam:artist': DBusArray.string([now.artist]),
      if (now.album.isNotEmpty) 'xesam:album': DBusString(now.album),
      if (now.artPath case final path?)
        'mpris:artUrl': DBusString(Uri.file(path).toString()),
    });
  }

  Map<String, DBusValue> _properties(String interface) => switch (interface) {
    _root => {
      'CanQuit': const DBusBoolean(false),
      'CanRaise': const DBusBoolean(false),
      'HasTrackList': const DBusBoolean(false),
      'Identity': const DBusString('Honu'),
      'DesktopEntry': const DBusString('honu'),
      'SupportedUriSchemes': DBusArray.string([]),
      'SupportedMimeTypes': DBusArray.string([]),
    },
    _player => {
      'PlaybackStatus': _status(),
      'Rate': const DBusDouble(1),
      'MinimumRate': const DBusDouble(1),
      'MaximumRate': const DBusDouble(1),
      'Metadata': _metadata(),
      'Volume': const DBusDouble(1),
      'Position': DBusInt64(_position.inMicroseconds),
      'CanGoNext': DBusBoolean(_now != null),
      'CanGoPrevious': DBusBoolean(_now != null),
      'CanPlay': DBusBoolean(_now != null),
      'CanPause': DBusBoolean(_now != null),
      'CanSeek': DBusBoolean(_now != null),
      'CanControl': const DBusBoolean(true),
    },
    _ => const {},
  };

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async {
    final value = _properties(interface)[name];
    return value == null
        ? DBusMethodErrorResponse.unknownProperty()
        : DBusGetPropertyResponse(value);
  }

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async =>
      DBusGetAllPropertiesResponse(_properties(interface));

  @override
  Future<DBusMethodResponse> setProperty(
    String interface,
    String name,
    DBusValue value,
  ) async => DBusMethodErrorResponse.propertyReadOnly();

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall methodCall) async {
    if (methodCall.interface == _root) {
      // Raise and Quit: nothing to do (CanRaise, CanQuit are false).
      return DBusMethodSuccessResponse();
    }
    if (methodCall.interface != _player) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    switch (methodCall.name) {
      case 'Play':
        onCommand('play');
      case 'Pause' || 'Stop':
        onCommand('pause');
      case 'PlayPause':
        onCommand('toggle');
      case 'Next':
        onCommand('next');
      case 'Previous':
        onCommand('previous');
      case 'Seek':
        final by = (methodCall.values.first as DBusInt64).value;
        onCommand('seek', position: _position + Duration(microseconds: by));
      case 'SetPosition':
        final at = (methodCall.values[1] as DBusInt64).value;
        onCommand('seek', position: Duration(microseconds: at));
      case 'OpenUri':
        break;
      default:
        return DBusMethodErrorResponse.unknownMethod();
    }
    return DBusMethodSuccessResponse();
  }
}
