// Linux joystick discovery from sysfs. Gamepads.list() never returned in
// SteamOS Gaming Mode, so devices are read directly.
import 'dart:io';

/// USB vendor id of a Linux joystick device (/dev/input/jsN), or null.
int? linuxVendor(String deviceId) => _vendors.putIfAbsent(deviceId, () {
  final f = File(
    '/sys/class/input/${deviceId.split('/').last}/device/id/vendor',
  );
  if (!f.existsSync()) return null;
  return int.tryParse(f.readAsStringSync().trim(), radix: 16);
});
final _vendors = <String, int?>{};

/// Joysticks present now, keyed by /dev/input/jsN, with name and vendor.
Map<String, ({String name, int? vendor})> linuxPads() {
  final dir = Directory('/dev/input');
  if (!Platform.isLinux || !dir.existsSync()) return {};
  return {
    for (final e in dir.listSync())
      if (e.path.split('/').last.startsWith('js'))
        e.path: (name: _readSys(e.path, 'name'), vendor: linuxVendor(e.path)),
  };
}

String _readSys(String devicePath, String file) {
  final f = File('/sys/class/input/${devicePath.split('/').last}/device/$file');
  return f.existsSync() ? f.readAsStringSync().trim() : '';
}
