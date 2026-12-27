// Honu: a Jellyfin client for TV, desktop and phones.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/downloads.dart';
import 'core/desktop_bridge.dart';
import 'core/log.dart';
import 'core/playback/engine.dart';
import 'core/playback/music.dart';
import 'core/playback/volume.dart';
import 'core/session/profiles.dart';
import 'core/session/settings.dart';
import 'core/updates.dart';
import 'features/home/signed_in.dart';
import 'ui/focusable.dart';
import 'ui/layout.dart';
import 'ui/motion.dart';

void main() {
  HonuBinding();
  openLog();
  // Framework errors into Honu's log too (print alone never reaches it).
  FlutterError.onError = (details) {
    log('[error] ${details.exceptionAsString()}\n${details.stack}');
    FlutterError.presentError(details);
  };
  final store = ProfileStore.standard();
  final settings = HonuSettings(store.dir);
  phoneLayout = touchInUse.value = isPhone;
  // Phones stay upright; the video player turns itself sideways.
  if (phoneLayout) turnScreen(sideways: false);
  desktopLayout = phoneLayout || decideLayout(settings.layout);
  // Every desktop: no video surface per song (fast skipping crashed it).
  soundOnlyMusic = Platform.isLinux || Platform.isMacOS || Platform.isWindows;
  // The iPhone: Apple's own player, which plays on with the phone locked.
  nativeMusic = Platform.isIOS;
  downloads.cellular = settings.downloadOnCellular;
  desktopBridge = true;
  layoutFollowsWindow = Platform.isMacOS;
  askReduceMotion();
  // The volume as you left it, saved a moment after it stops changing.
  appVolume.value = settings.volume;
  Timer? saveVolume;
  appVolume.addListener(() {
    saveVolume?.cancel();
    saveVolume = Timer(
      const Duration(milliseconds: 600),
      () => settings.volume = appVolume.value,
    );
  });
  setUpPlayer(hardwareDecoding: settings.hardwareDecoding);
  LicenseRegistry.addLicense(() async* {
    for (final font in ['DM Sans', 'DM Mono']) {
      final file = font.replaceAll(' ', '');
      yield LicenseEntryWithLineBreaks([
        font,
      ], await rootBundle.loadString('assets/fonts/OFL-$file.txt'));
    }
    // What the player and the book reader bring along: Flutter only knows
    // the packages' own licences.
    for (final (name, about, file) in [
      if (Platform.isIOS) ...[
        (
          'mpv',
          'Plays films (https://mpv.io), version 0.42.0, under the LGPL 2.1 '
              'or later. It and what it uses are files of their own inside '
              'the app, built from source by tools/mpv.sh in '
              'https://github.com/NIKK0MAN/honu.',
          'LGPL-2.1',
        ),
        (
          'FFmpeg',
          'Decodes films (https://ffmpeg.org), version 9.0.3, under the LGPL '
              '3 or later. Built from source by tools/mpv.sh in '
              'https://github.com/NIKK0MAN/honu.',
          'LGPL-3.0',
        ),
        ('libplacebo', 'Colours for films, under the LGPL 2.1.', 'LGPL-2.1'),
        ('FriBidi', 'Lays out subtitles, under the LGPL 2.1.', 'LGPL-2.1'),
        ('uchardet', 'Reads subtitles, under the LGPL 2.1.', 'LGPL-2.1'),
        ('Mbed TLS', 'Secure connections for films.', 'Apache-2.0'),
        (
          'media_kit',
          'How films get onto the screen (https://github.com/media-kit).',
          'media_kit',
        ),
      ] else
        (
          'FFmpeg',
          'Honu plays with FFmpeg (https://ffmpeg.org), under the LGPL 2.1 or '
              'later. It comes inside libmdk, built from FFmpeg commit 464fc8c or '
              'near it: https://github.com/FFmpeg/FFmpeg, with '
              'https://github.com/wang-bin/avbuild. On computers it is a file of '
              'its own, which you may replace with your own build.',
          'LGPL-2.1',
        ),
      ('libass', 'Draws styled subtitles.', 'libass'),
      ('dav1d', 'Decodes AV1 video.', 'dav1d'),
      ('PDFium', 'Shows PDF books.', 'PDFium'),
    ]) {
      final text = await rootBundle.loadString('assets/licences/$file.txt');
      yield LicenseEntryWithLineBreaks([name], '$about\n\n$text');
    }
    if (Platform.isIOS) return;
    yield const LicenseEntryWithLineBreaks(
      ['libmdk'],
      'Plays video and music. Closed source, by Wang Bin, free for Flutter '
      'apps through fvp: https://github.com/wang-bin/mdk-sdk',
    );
    if (storeBuild) return;
    yield const LicenseEntryWithLineBreaks(
      ['yt-dlp'],
      'Finds trailers on computers. A separate program Honu downloads from '
      'https://github.com/yt-dlp/yt-dlp; the downloaded file is under the '
      'GPLv3 or later.',
    );
  });
  // Quietly, in the background: Home shows a pod when one is ready.
  keepUpToDate();
  runApp(
    HonuApp(
      store: store,
      settings: settings,
      homeBuilder: (jf) => SignedIn(jellyfin: jf),
    ),
  );
}
