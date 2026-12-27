// The desktop's own bits of the system: the system's Now
// Playing with the media keys, and fullscreen. The Mac's are in
// macos/Runner/MainFlutterWindow.swift, Windows' (its media controls,
// SMTC) in windows/runner/flutter_window.cpp; Linux's media keys are MPRIS
// (mpris.dart) and its fullscreen is in linux/runner/my_application.cc.
// An iPhone has the Now Playing half (the lock screen, Control Centre,
// AirPods), in ios/Runner/AppDelegate.swift.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

import 'jellyfin/jellyfin_client.dart';
import '../ui/motion.dart';
import 'files.dart';
import 'home_dir.dart';
import 'image_store.dart';
import 'mpris.dart';
import 'playback/devices.dart';
import 'playback/music.dart';
import 'playback/remote.dart' show filmCommands;
import 'playback/remote_music.dart';

const _channel = MethodChannel('honu/desktop');

/// Switched on at launch (off in tests, which have no native side).
bool desktopBridge = false;

/// Whether this system has the bridge (a desktop).
bool get _here =>
    desktopBridge &&
    (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

/// Whether this system shows Now Playing through the bridge (a desktop, or
/// an iPhone).
bool get _nowPlayingHere => _here || (desktopBridge && Platform.isIOS);

/// Fullscreen on or off (F).
Future<void> toggleFullScreen() async {
  if (_here) await _channel.invokeMethod<void>('toggleFullScreen');
}

/// Whether the Mac or Windows is set to less movement (Linux tells Flutter).
Future<void> askReduceMotion() async {
  if (!_here || Platform.isLinux) return;
  systemReduceMotion =
      await _channel.invokeMethod<bool>('reduceMotion') ?? false;
}

(Object, void Function())? _settings;
final _settingsOff = <Object>{};

/// What Honu › Settings… in the Mac's menu bar does; null: greyed out.
void Function()? get settingsMenu =>
    _settingsOff.isEmpty ? _settings?.$2 : null;

/// [home] is signed in and opens Settings with [open], or (null) is gone.
void setSettingsMenu(Object home, void Function()? open) {
  // Switching profile, the new Home arrives before the old one goes.
  if (open == null && _settings?.$1 != home) return;
  _settings = open == null ? null : (home, open);
  _tellSettingsMenu();
}

/// Settings can't open over [page]: a film, or Settings itself.
void holdSettingsMenu(Object page, bool hold) {
  hold ? _settingsOff.add(page) : _settingsOff.remove(page);
  _tellSettingsMenu();
}

void _tellSettingsMenu() {
  if (_here && Platform.isMacOS) {
    _channel.invokeMethod<void>('settingsMenu', settingsMenu != null);
  }
}

/// Shows the music in the Mac's Now Playing and takes the media keys:
/// this device's, or (nothing playing here) another device's, which the
/// keys then control.
class NowPlayingBridge {
  NowPlayingBridge(this.local) {
    if (!_nowPlayingHere) return;
    if (Platform.isLinux) {
      _mpris = Mpris((name, {position}) => apply(name, position))..start();
    } else {
      _channel.setMethodCallHandler(_command);
    }
    local.addListener(_update);
    devices.addListener(_update);
  }

  Mpris? _mpris;

  final MusicPlayer local;
  RemoteMusic? _remote;

  MusicPlayer? get _music => local.active
      ? local
      : devices.elsewhere != null
      ? (_remote ??= RemoteMusic())
      : null;

  // What was sent last: the song and play/pause, and where it was then (the
  // Mac counts on by itself while playing; a seek is sent again).
  String _sent = '';
  Duration _at = Duration.zero;
  DateTime _when = DateTime(0);
  final _art = <String, Uint8List?>{};

  void _update() {
    final music = _music, song = music?.current;
    if (music == null || song == null) {
      if (_sent.isNotEmpty) {
        _sent = '';
        _mpris?.update(null);
        if (_mpris == null) _channel.invokeMethod<void>('nowPlaying');
      }
      return;
    }
    final v = music.value;
    final key = '${song.id} ${v.isPlaying} ${_art[song.id] != null}';
    final expected = v.isPlaying ? _at + DateTime.now().difference(_when) : _at;
    final jumped = (v.position - expected).abs() > const Duration(seconds: 2);
    if (key == _sent && !jumped) return;
    _sent = key;
    _at = v.position;
    _when = DateTime.now();
    final art = _art[song.id];
    // The Mac and iPhone take the cover as bytes; Linux as a file; Windows by its
    // address on the server.
    final artPath = art == null || !Platform.isLinux ? null : _artFile(song.id);
    final cover = song.cover, jf = music.jellyfin;
    final artUrl = !Platform.isWindows || cover == null || jf == null
        ? null
        : jf.imageUrl(cover, maxWidth: 600, jpeg: true);
    if (_mpris case final mpris?) {
      mpris.update((
        id: song.id,
        title: song.name,
        artist: song.artist ?? '',
        album: song.album ?? '',
        duration: v.duration,
        position: v.position,
        playing: v.isPlaying,
        artPath: artPath,
      ));
    } else {
      _channel.invokeMethod<void>('nowPlaying', {
        'title': song.name,
        'artist': song.artist ?? '',
        'album': song.album ?? '',
        'duration': v.duration.inMilliseconds.toDouble(),
        'position': v.position.inMilliseconds.toDouble(),
        'playing': v.isPlaying,
        if (Platform.isMacOS || Platform.isIOS) 'art': ?art,
        'artUrl': ?artUrl,
      });
    }
    // Windows fetches the cover itself (artUrl).
    if (!Platform.isWindows && !_art.containsKey(song.id)) {
      _fetchArt(music, song.id);
    }
  }

  /// The cover, once per song (Now Playing shows it when it arrives).
  Future<void> _fetchArt(MusicPlayer music, String id) async {
    // The playing song's only: hours of covers would add up.
    _art
      ..clear()
      ..[id] = null;
    final jf = music.jellyfin, cover = music.current?.cover;
    if (jf == null || cover == null) return;
    final url = jf.imageUrl(cover, maxWidth: 600, jpeg: true);
    final client = HttpClient();
    try {
      if (ImageStore.used) {
        // Through the picture store: a download's kept art offline.
        _art[id] = await imageStore.bytes(url, jf.headers);
      } else {
        final req = await client.getUrl(Uri.parse(url));
        jf.headers.forEach(req.headers.set);
        final res = await req.close();
        if (res.statusCode != 200) return;
        final bytes = BytesBuilder();
        await atMost(res, 64 << 20).forEach(bytes.add);
        _art[id] = bytes.takeBytes();
      }
      if (Platform.isLinux) {
        final file = File(_artFile(id));
        await file.parent.create(recursive: true);
        await file.writeAsBytes(_art[id]!);
      }
      _update();
    } on Object {
      // No cover in Now Playing: the song still shows.
    } finally {
      client.close();
    }
  }

  /// Where a song's cover is kept for Linux (not /tmp, which every user of
  /// the computer shares).
  static String _artFile(String id) =>
      '$homeDir/.cache/honu/art/${fileName(id)}.jpg';

  Future<Object?> _command(MethodCall call) async {
    if (call.method != 'command') return null;
    final args = (call.arguments as Map).cast<String, Object?>();
    final at = args['position'] as num?;
    apply(
      args['name'] as String? ?? '',
      at == null ? null : Duration(milliseconds: at.toInt()),
    );
    return null;
  }

  /// A media key, the system's media controls, or the Mac's menu bar.
  @visibleForTesting
  void apply(String name, Duration? position) {
    if (name == 'settings') return settingsMenu?.call();
    final music = _music;
    if (music == null) return;
    // A film's open over the paused music: play and pause are the film's.
    if (music.underVideo) {
      final film = switch (name) {
        'play' => 'Unpause',
        'pause' => 'Pause',
        'toggle' => 'PlayPause',
        _ => null,
      };
      if (film != null) {
        filmCommands?.call((type: 'Playstate', data: {'Command': film}));
      }
      return;
    }
    switch (name) {
      case 'play':
        music.resume();
      case 'pause':
        music.pause();
      case 'toggle':
        music.toggle();
      case 'next':
        music.next();
      case 'previous':
        music.previous();
      case 'seek':
        if (position != null) music.seekTo(position);
    }
  }
}
