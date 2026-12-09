// Playback engine set-up: fvp (libmdk) renders into Flutter's own GL
// context, which is what made playback smooth on SteamOS (media_kit's
// hand-off was not). The player screen is features/player.
import 'package:fvp/fvp.dart' as fvp;
import 'package:fvp/mdk.dart' as mdk;

import '../log.dart';

/// Call once before any player is created. Without [hardwareDecoding]
/// video is decoded on the CPU (a Settings › Device option).
void setUpFvp({bool hardwareDecoding = true}) {
  fvp.registerWith(
    options: {
      'platforms': ['linux', 'windows', 'macos'],
      'video.decoders': [if (hardwareDecoding) 'VAAPI', 'FFmpeg'],
    },
  );
  // Decoder choice, track changes and errors go to Honu's log.
  mdk.setLogHandler((level, msg) {
    if (level.index <= mdk.LogLevel.info.index) {
      log('[mdk/${level.name}] ${msg.trim()}');
    }
  });
}
