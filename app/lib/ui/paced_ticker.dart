// A ticker for slow, endless motion (the spinning disc): it redraws the
// screen only so many times a second, not on every frame the screen can
// show. Between ticks nothing is scheduled, so the phone can rest.
import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'motion.dart';

class PacedTicker extends Ticker {
  PacedTicker(super.onTick, {required this.fps});

  /// Even steps need a rate the screen's 60 divides by: 30, 20, 15 or 12.
  /// Null: on every frame.
  double? fps;
  Timer? _wait;

  /// Those between ticks.
  static final _waiting = <PacedTicker>{};

  @override
  void scheduleTick({bool rescheduling = false}) {
    final fps = this.fps;
    // The first tick (started, or shown again) comes at once.
    if (!rescheduling || fps == null) {
      return super.scheduleTick(rescheduling: rescheduling);
    }
    _waiting.add(this);
    // Woken a little before the frame it's for, so it never lands one late.
    // Others no faster tick with it: two on a screen share their redraws.
    _wait = Timer(Duration(microseconds: 1000000 ~/ fps - 6000), () {
      for (final t in _waiting.toList()) {
        if ((t.fps ?? 0) <= fps) t.soon();
      }
    });
  }

  /// Ticks on the next frame rather than when it's due.
  void soon() {
    if (!_waiting.remove(this)) return;
    _wait?.cancel();
    super.scheduleTick();
  }

  @override
  void unscheduleTick() {
    _waiting.remove(this);
    _wait?.cancel();
    super.unscheduleTick();
  }
}

/// For a state with one animation that runs for long: paced, and still
/// while its page is covered or hidden, or with Reduce Motion.
mixin PacedTickerProvider<T extends StatefulWidget> on State<T>
    implements TickerProvider {
  /// Redraws a second (null: every frame).
  double? get fps => 30;
  PacedTicker? _ticker;
  bool _covered = false;

  @override
  Ticker createTicker(TickerCallback onTick) =>
      _ticker = PacedTicker(onTick, fps: fps)..muted = _covered;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read here, so turning the setting on or off stops or starts it.
    final less =
        reduceMotion ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
        (MediaQuery.maybeReduceMotionOf(context) ?? false);
    _covered = less || !TickerMode.valuesOf(context).enabled;
    _ticker?.muted = _covered;
  }
}
