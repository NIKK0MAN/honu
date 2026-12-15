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
import 'features/home/home_page.dart';
import 'phone/phone_shell.dart';
import 'ui/layout.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  openLog();
  // Framework errors into Honu's log too (print alone never reaches it).
  FlutterError.onError = (details) {
    log('[error] ${details.exceptionAsString()}\n${details.stack}');
    FlutterError.presentError(details);
  };
  final store = ProfileStore.standard();
  final settings = HonuSettings(store.dir);
  phoneLayout = isPhone;
  // Phones stay upright; the video player turns itself sideways.
  if (phoneLayout) {
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }
  desktopLayout = phoneLayout || decideLayout(settings.layout);
  // Every desktop: no video surface per song (fast skipping crashed it).
  soundOnlyMusic = Platform.isLinux || Platform.isMacOS || Platform.isWindows;
  // The iPhone: Apple's own player, which plays on with the phone locked.
  nativeMusic = Platform.isIOS;
  downloads.cellular = settings.downloadOnCellular;
  desktopBridge = true;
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
  setUpFvp(hardwareDecoding: settings.hardwareDecoding);
  LicenseRegistry.addLicense(() async* {
    for (final font in ['DM Sans', 'DM Mono']) {
      final file = font.replaceAll(' ', '');
      yield LicenseEntryWithLineBreaks([
        font,
      ], await rootBundle.loadString('assets/fonts/OFL-$file.txt'));
    }
  });
  // Quietly, in the background: Home shows a pod when one is ready.
  checkForUpdate();
  runApp(
    HonuApp(
      store: store,
      settings: settings,
      homeBuilder: (jf) =>
          phoneLayout ? PhoneShell(jellyfin: jf) : HomePage(jellyfin: jf),
    ),
  );
}
