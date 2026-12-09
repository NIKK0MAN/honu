import 'package:material_ui/material_ui.dart';

/// What a controller input means for focus navigation.
enum PadAction {
  up,
  down,
  left,
  right,
  select,
  back,
  prevTab,
  nextTab,
  pod,
  menu,
}

/// Where the left stick points (-1..1 each way), for screens that drift
/// with it (Explore). Zero when centred.
final leftStick = ValueNotifier<Offset>(Offset.zero);

/// Steam's virtual controller. In Gaming Mode Steam re-sends every physical
/// controller through it, so listening to both would double every press.
const steamVendorId = 0x28de;

/// Turns raw gamepad events into navigation actions.
///
/// Linux (joystick API) numbers inputs: buttons 0 = A/Cross, 1 = B/Circle,
/// 2 = X/Square, 3 = Y/Triangle, 4/5 = left/right bumper;
/// axes 0/1 = left stick, 6/7 = D-pad. Values are raw (-32767..32767).
/// shortcut: Xbox/PlayStation layouts only; add a per-platform table when
/// other controllers are tested outside Steam.
class GamepadNavigator {
  GamepadNavigator({this.ignoredPads = const {}});

  /// Pads to skip entirely, e.g. a DualSense's separate "Motion Sensors" device.
  final Set<String> ignoredPads;
  bool _steamPresent = false;

  /// Direction each stick/D-pad axis is currently held in, per pad.
  final _held = <String, int>{};

  void steamPadConnected() => _steamPresent = true;

  /// Whether a stick or D-pad axis is still pushed (for hold-to-repeat).
  bool isHeld(String pad, String key) => _held.containsKey('$pad/$key');

  PadAction? handle({
    required String pad,
    required String key,
    required double value,
    required bool analog,
    int? vendorId,
  }) {
    if (ignoredPads.contains(pad)) return null;
    if (vendorId == steamVendorId) _steamPresent = true;
    if (_steamPresent && vendorId != steamVendorId) return null;

    if (!analog) {
      if (value < 0.5) return null; // release
      return switch (key) {
        '0' => PadAction.select,
        '1' => PadAction.back,
        '2' => PadAction.menu,
        '3' => PadAction.pod,
        '4' => PadAction.prevTab,
        '5' => PadAction.nextTab,
        _ => null,
      };
    }

    // Live left-stick position (dead zone 0.2) for drifting screens.
    if (key == '0' || key == '1') {
      final v = (value / 32767).clamp(-1.0, 1.0);
      final live = v.abs() < 0.2 ? 0.0 : v;
      final s = leftStick.value;
      leftStick.value = key == '0' ? Offset(live, s.dy) : Offset(s.dx, live);
    }
    final horizontal = key == '0' || key == '6';
    final vertical = key == '1' || key == '7';
    if (!horizontal && !vertical) return null;
    // Linux joystick values are always raw; a resting stick reports 1, not 100%.
    final v = value / 32767;
    final id = '$pad/$key';
    final held = _held[id] ?? 0;
    if (v.abs() < 0.3) {
      _held.remove(id); // back to centre: the next push counts again
      return null;
    }
    if (v.abs() < 0.6) return null;
    final dir = v.sign.toInt();
    if (held == dir) return null; // still held from the last move
    _held[id] = dir;
    if (horizontal) return dir < 0 ? PadAction.left : PadAction.right;
    return dir < 0 ? PadAction.up : PadAction.down;
  }
}
