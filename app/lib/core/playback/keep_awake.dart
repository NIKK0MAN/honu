// Keep the device awake while something plays (PRD PL-13): no screensaver,
// Steam wallpaper slideshow or sleep in the middle of a film. On Linux this
// inhibits the desktop's screensaver (org.freedesktop.ScreenSaver), which
// Steam's Gaming Mode follows; Windows and macOS have their own.
import 'package:wakelock_plus/wakelock_plus.dart';

import '../log.dart';

final _holders = <Object>{};

/// [who] (a player) is playing, or not; awake while anyone is.
void keepAwake(Object who, bool playing) {
  final was = _holders.isNotEmpty;
  playing ? _holders.add(who) : _holders.remove(who);
  final now = _holders.isNotEmpty;
  if (now == was) return;
  WakelockPlus.toggle(enable: now).catchError((Object e) => log('[awake] $e'));
}
