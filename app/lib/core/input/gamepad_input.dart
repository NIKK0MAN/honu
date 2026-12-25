// App-wide controller input: D-pad / left stick move focus, A selects,
// B goes back (closes the top route, e.g. a sheet), with hold-to-repeat.
// Keyboard arrows / Enter / Esc keep working through Flutter's shortcuts.
import 'dart:async';
import 'dart:io';

import 'package:gamepads/gamepads.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/focusable.dart';
import 'gamepad_navigator.dart';
import 'linux_pads.dart';

/// A held D-pad or stick is repeating: what it moves now is a repeat, not
/// a fresh press (the details page stops a held Down at Friends).
bool get padRepeating => _padRepeating;
bool _padRepeating = false;

class GamepadInput extends StatefulWidget {
  const GamepadInput({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<GamepadInput> createState() => _GamepadInputState();
}

class _GamepadInputState extends State<GamepadInput> {
  StreamSubscription<GamepadEvent>? _pads;
  Timer? _repeat;

  @override
  void initState() {
    super.initState();
    // Read joysticks straight from sysfs: Gamepads.list() never returned in
    // Gaming Mode, which left the app with no controller listener at all.
    final pads = linuxPads();
    final nav = GamepadNavigator(
      ignoredPads: {
        for (final p in pads.entries)
          if (p.value.name.contains('Motion Sensors')) p.key,
      },
    );
    // Spot Steam's virtual pad before the first press, so it isn't doubled.
    if (pads.values.any((p) => p.vendor == steamVendorId)) {
      nav.steamPadConnected();
    }
    _pads = Gamepads.events.listen((e) {
      final action = nav.handle(
        pad: e.gamepadId,
        key: e.key,
        value: e.value,
        analog: e.type == KeyType.analog,
        vendorId: linuxVendor(e.gamepadId) ?? e.vendorId,
      );
      if (action == null) return;
      _apply(action);
      _repeat?.cancel();
      // Hold-to-repeat: after a short pause, keep moving while held.
      if (e.type == KeyType.analog && action.index <= PadAction.right.index) {
        final pad = e.gamepadId, key = e.key;
        _repeat = Timer(const Duration(milliseconds: 400), () {
          _repeat = Timer.periodic(const Duration(milliseconds: 110), (t) {
            if (!nav.isHeld(pad, key)) return t.cancel();
            _padRepeating = true;
            _apply(action);
            _padRepeating = false;
          });
        });
      }
    }, onError: (Object e) => stdout.writeln('[pads] $e'));
  }

  void _apply(PadAction action) {
    pointerInUse.value = touchInUse.value = false;
    final focus = FocusManager.instance.primaryFocus;
    final ctx = focus?.context;
    // Same intents as the arrow keys, so a widget can take over a direction
    // (the hero's suggestion dots use left and right).
    void move(TraversalDirection d) {
      if (ctx != null &&
          Actions.maybeFind<DirectionalFocusIntent>(ctx) != null) {
        Actions.invoke(ctx, DirectionalFocusIntent(d));
      } else {
        focus?.focusInDirection(d);
      }
    }

    switch (action) {
      case PadAction.up:
        move(TraversalDirection.up);
      case PadAction.down:
        move(TraversalDirection.down);
      case PadAction.left:
        move(TraversalDirection.left);
      case PadAction.right:
        move(TraversalDirection.right);
      case PadAction.select:
        if (ctx != null) Actions.maybeInvoke(ctx, const ActivateIntent());
      case PadAction.prevTab || PadAction.nextTab:
        if (ctx != null) {
          Actions.maybeInvoke(
            ctx,
            TabIntent(action == PadAction.prevTab ? -1 : 1),
          );
        }
      case PadAction.pod:
        // Y / Triangle: focus jumps to the pod (the page's, or the mini
        // player).
        if (ctx != null) Actions.maybeInvoke(ctx, const PodIntent());
      case PadAction.menu:
        if (ctx != null) Actions.maybeInvoke(ctx, const MenuIntent());
      case PadAction.back:
        if (ctx != null &&
            Actions.maybeInvoke(ctx, const LeavePodIntent()) == true) {
          return;
        }
        widget.navigatorKey.currentState?.maybePop();
    }
  }

  @override
  void dispose() {
    _pads?.cancel();
    _repeat?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
