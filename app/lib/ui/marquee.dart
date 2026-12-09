// One line of text that never wraps: shows as much as fits (ending "…"),
// and while [active] (its row focused) scrolls through the rest, pausing at
// each end.
import 'package:material_ui/material_ui.dart';

class HonuMarquee extends StatefulWidget {
  const HonuMarquee(
    this.text, {
    super.key,
    required this.style,
    this.active = false,
    this.align = TextAlign.end,
    this.pace = 40,
    this.hold = 1.5,
  });

  /// Pixels a second while it moves.
  final double pace;

  /// Seconds it rests at each end.
  final double hold;

  final String text;
  final TextStyle style;
  final bool active;

  /// Where it sits when it fits (rows: at their end, by their value).
  final TextAlign align;

  @override
  State<HonuMarquee> createState() => _HonuMarqueeState();
}

class _HonuMarqueeState extends State<HonuMarquee>
    with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this);

  /// The run the animation was timed for: a new text or width starts over
  /// at the right pace (it sped up or crawled when they changed).
  double _timedFor = 0;

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(text: widget.text, style: widget.style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final full = painter.width;
      final height = painter.height;
      painter.dispose();
      final extra = full - box.maxWidth;
      if (!widget.active || extra <= 0) {
        if (_run.isAnimating) _run.stop();
        _timedFor = 0;
        return Text(
          widget.text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          textAlign: widget.align,
          style: widget.style,
        );
      }
      // [pace] px a second to the end, a pause, the same way back, a pause:
      // a gentle back and forth, never a jump.
      final seconds = extra / widget.pace;
      final hold = widget.hold;
      final total = 2 * seconds + 2 * hold;
      if ((extra - _timedFor).abs() > 1) {
        _timedFor = extra;
        _run.stop();
      }
      if (!_run.isAnimating) {
        _run
          ..duration = Duration(milliseconds: (total * 1000).round())
          ..repeat();
      }
      double along(double v) {
        final at = v * total;
        if (at < hold) return 0;
        if (at < hold + seconds) return (at - hold) / seconds;
        if (at < 2 * hold + seconds) return 1;
        return 1 - (at - 2 * hold - seconds) / seconds;
      }

      // One line tall: in a box with no height limit (a column) the
      // overflow box would otherwise have no size and show nothing.
      return SizedBox(
        height: height,
        child: ClipRect(
          child: AnimatedBuilder(
            animation: _run,
            builder: (context, child) {
              final t = along(_run.value).clamp(0.0, 1.0);
              return Transform.translate(
                offset: Offset(-extra * Curves.easeInOut.transform(t), 0),
                child: child,
              );
            },
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              maxWidth: double.infinity,
              child: Text(widget.text, maxLines: 1, style: widget.style),
            ),
          ),
        ),
      );
    },
  );
}
