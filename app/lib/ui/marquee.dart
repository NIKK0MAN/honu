// One line of text that never wraps: shows as much as fits (ending "…"),
// and while [active] (its row focused) scrolls left in a seamless loop,
// like a ticker: the end, a gap, then the start comes round again and rests.
// Text of items parted by dots ("10 songs · 27 min") is parted from its
// copy by the same dot, so it reads as one run: songs · min · songs · …
import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'paced_ticker.dart';

class HonuMarquee extends StatefulWidget {
  const HonuMarquee(
    this.text, {
    super.key,
    required this.style,
    this.active = false,
    this.align = TextAlign.end,
    this.pace = 40,
    this.hold = 1.5,
    this.times,
  });

  /// How often it comes round before it stays still (null: always), for one
  /// that's on screen for long.
  final int? times;

  /// Pixels a second while it moves.
  final double pace;

  /// Seconds it rests with its start in place, each time round.
  final double hold;

  final String text;
  final TextStyle style;
  final bool active;

  /// Where it sits when it fits (rows: at their end, by their value).
  final TextAlign align;

  @override
  State<HonuMarquee> createState() => _HonuMarqueeState();
}

class _HonuMarqueeState extends State<HonuMarquee> with PacedTickerProvider {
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
      // Its own dot, spaces and all, between the copies.
      // (No-break spaces: a trailing space would otherwise not be laid out.)
      final dot = RegExp(r'\s*·\s*')
          .firstMatch(widget.text)
          ?.group(0)
          ?.replaceAll(RegExp(r'\s'), '\u00A0');
      if (dot != null) {
        painter
          ..text = TextSpan(text: dot, style: widget.style)
          ..layout();
      }
      final dotWidth = painter.width;
      painter.dispose();
      if (!widget.active || reduceMotion || full <= box.maxWidth) {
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
      // A pause, then [pace] px a second until the second copy sits where
      // the first began: the loop restarts on the same picture, never a jump.
      final gap = dot == null ? height * 2 : dotWidth;
      final run = full + gap;
      final seconds = run / widget.pace;
      final hold = widget.hold;
      final total = seconds + hold;
      if ((run - _timedFor).abs() > 1) {
        _timedFor = run;
        _run.reset();
      }
      if (!_run.isAnimating && !_run.isCompleted) {
        _run
          ..duration = Duration(milliseconds: (total * 1000).round())
          ..repeat(count: widget.times);
      }
      double along(double v) {
        final at = v * total;
        return at < hold ? 0 : (at - hold) / seconds;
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
                offset: Offset(-run * t, 0),
                child: child,
              );
            },
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              maxWidth: double.infinity,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.text, maxLines: 1, style: widget.style),
                  if (dot == null)
                    SizedBox(width: gap)
                  else
                    ExcludeSemantics(
                      child: Text(dot, maxLines: 1, style: widget.style),
                    ),
                  // The copy coming round: drawn only, so it is read once.
                  ExcludeSemantics(
                    child: RichText(
                      maxLines: 1,
                      textScaler: MediaQuery.textScalerOf(context),
                      text: TextSpan(
                        text: widget.text,
                        style: DefaultTextStyle.of(context).style
                            .merge(widget.style),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
