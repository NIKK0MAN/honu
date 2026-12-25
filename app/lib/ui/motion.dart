// Reduce Motion, the device's own setting. Flutter shortens every one-off
// animation to a blink by itself, but only when Android or Linux asks; here
// the iPhone, the Mac and Windows count too. What runs for ever (the disc,
// the bars, a long title) stops in PacedTickerProvider, and pages, trays
// and menus wear a [QuickFade] in place of their slide.
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the device asks for less movement.
bool get reduceMotion => SemanticsBinding.instance.disableAnimations;

/// What a Mac or Windows says: Flutter doesn't ask them.
// shortcut: read once at launch, listen for changes if anyone misses it.
bool systemReduceMotion = false;

class HonuBinding extends WidgetsFlutterBinding {
  @override
  bool get disableAnimations =>
      super.disableAnimations ||
      accessibilityFeatures.reduceMotion ||
      systemReduceMotion;
}

/// With Reduce Motion, [child] fades in quickly where it stands; otherwise
/// it's as given (its page or tray moves it).
class QuickFade extends StatefulWidget {
  const QuickFade({super.key, required this.child});
  final Widget child;

  @override
  State<QuickFade> createState() => _QuickFadeState();
}

class _QuickFadeState extends State<QuickFade>
    with SingleTickerProviderStateMixin {
  late final _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
    animationBehavior: AnimationBehavior.preserve,
    value: reduceMotion ? 0 : 1,
  );

  @override
  void initState() {
    super.initState();
    if (reduceMotion) _in.forward();
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _in, child: widget.child);
}
