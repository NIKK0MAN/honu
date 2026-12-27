// Playback engine set-up: fvp (libmdk) renders into Flutter's own GL
// context, which is what made playback smooth on SteamOS (media_kit's
// hand-off was not). On the iPhone films play with mpv instead: libmdk has
// FFmpeg locked inside it there, which FFmpeg's licence doesn't allow. The
// player screen is features/player.
import 'dart:io';

import 'package:fvp/fvp.dart' as fvp;
import 'package:fvp/mdk.dart' as mdk;
import 'package:honu_mpv/honu_mpv.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../log.dart';

/// Call once before any player is created. Without [hardwareDecoding]
/// video is decoded on the CPU (a Settings › Playback option, Linux and Mac).
void setUpPlayer({bool hardwareDecoding = true}) {
  if (Platform.isIOS) {
    VideoPlayerPlatform.instance = HonuMpv(log: (text) => log('[mpv] $text'));
    return;
  }
  fvp.registerWith(
    options: {
      'platforms': ['linux', 'windows', 'macos', 'android'],
      // VAAPI is Linux's: asked for on Windows it crashed the first frame.
      'video.decoders': [
        if (hardwareDecoding && Platform.isLinux) 'VAAPI',
        // Not 'VT', libmdk's own: it shows the filler lines H.264 pads films
        // with (8 under every 1080p one).
        if (hardwareDecoding && Platform.isMacOS) 'VideoToolbox',
        if (Platform.isAndroid) 'AMediaCodec',
        'FFmpeg',
      ],
    },
  );
  // Decoder choice, track changes and errors go to Honu's log.
  mdk.setLogHandler((level, msg) {
    if (level.index <= mdk.LogLevel.info.index) {
      log('[mdk/${level.name}] ${msg.trim()}');
    }
  });
}

/// Points [video] at its file's [audio]th sound (null: as it is) and its
/// [subtitle]th subtitles, or those in a file of their own at [subtitleFile];
/// with neither, none. [hadFile]: a subtitle file is loaded already.
/// [nudge]: mid-film, where fvp only changes over once it seeks.
/// [onUnreadable]: the iPhone's engine has no font for these subtitles.
void chooseTracks(
  VideoPlayerController video, {
  int? audio,
  int? subtitle,
  String? subtitleFile,
  bool hadFile = false,
  bool nudge = false,
  void Function()? onUnreadable,
}) {
  if (VideoPlayerPlatform.instance case final HonuMpv mpv) {
    // ignore: invalid_use_of_visible_for_testing_member
    final id = video.playerId;
    if (audio != null) mpv.setAudioTrack(id, audio);
    mpv.setSubtitles(
      id,
      track: subtitle,
      url: subtitleFile,
      onUnreadable: onUnreadable,
    );
    mpv.describe(id).then((now) => log('[tracks] now $now'));
    // Half a minute in: whether a big film (4K, HDR) keeps up.
    Future.delayed(const Duration(seconds: 30), () async {
      try {
        log('[tracks] later ${await mpv.describe(id)}');
      } on Object {
        // Closed by then.
      }
    });
    return;
  }
  final info = video.getMediaInfo();
  log(
    '[tracks] file has audio=${info?.audio?.length} '
    'subtitles=${info?.subtitle?.length}',
  );
  if (audio != null) video.setAudioTracks([audio]);
  if (hadFile && subtitleFile == null) video.setExternalSubtitle('');
  if (subtitleFile != null) video.setExternalSubtitle(subtitleFile);
  video.setSubtitleTracks([if (subtitleFile != null) 0 else ?subtitle]);
  log(
    '[tracks] now audio=${video.getActiveAudioTracks()} '
    'subtitles=${video.getActiveSubtitleTracks()}',
  );
  if (nudge) video.seekTo(video.value.position);
}
