// Playback engine set-up: fvp (libmdk) renders into Flutter's own GL
// context, which is what made playback smooth on SteamOS (media_kit's
// hand-off was not). The player screen is features/player.
import 'dart:io';

import 'package:fvp/fvp.dart' as fvp;
import 'package:fvp/mdk.dart' as mdk;

import '../log.dart';

/// Call once before any player is created. Without [hardwareDecoding]
/// video is decoded on the CPU (a Settings › Device option, Linux only).
void setUpFvp({bool hardwareDecoding = true}) {
  fvp.registerWith(
    options: {
      // Phones too: Apple's own player can't open MKV and most of a library.
      'platforms': ['linux', 'windows', 'macos', 'ios', 'android'],
      // VAAPI is Linux's: asked for on Windows it crashed the first frame.
      'video.decoders': [
        if (hardwareDecoding && Platform.isLinux) 'VAAPI',
        if (Platform.isIOS) 'VT',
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
