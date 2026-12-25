import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'focusable.dart';
import 'layout.dart';
import 'plastic.dart';
import 'scroll_by_keys.dart';
import 'theme.dart';
import 'tokens.dart';

/// The description: as much as fits in [lines]. Longer: it ends in "…",
/// is focusable (up from the pod), and up and down scroll it a few lines at
/// a time before moving on; on desktop the wheel scrolls it under the mouse.
class LongText extends StatefulWidget {
  const LongText(
    this.text, {
    super.key,
    this.focusNode,
    this.lines = 6,
    this.style,
  });
  final String text;
  final FocusNode? focusNode;

  /// The most it shows at once.
  final int lines;

  /// Its size ([HonuText.body] if null).
  final TextStyle? style;

  @override
  State<LongText> createState() => _LongTextState();
}

class _LongTextState extends State<LongText> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _more(double step) {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    _scroll.animateTo(
      p.pixels >= p.maxScrollExtent - 1 ? 0 : p.pixels + step,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = (widget.style ?? HonuText.body).copyWith(
      color: c.textSecondary,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        final one = TextPainter(
          text: TextSpan(text: 'A', style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )..layout();
        // As many lines as the room allows, up to [lines] (the box adds 24).
        final lines = box.maxHeight.isFinite
            ? ((box.maxHeight - 24) / one.height).floor().clamp(
                2,
                math.max<int>(2, widget.lines),
              )
            : widget.lines;
        one.dispose();
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: lines,
        )..layout(maxWidth: box.maxWidth);
        final long = painter.didExceedMaxLines;
        final height = painter.height;
        final line = height / lines;
        painter.dispose();
        if (!long) return Text(widget.text, style: style);
        return ScrollByKeys(
          controller: _scroll,
          step: line * 3,
          child: HonuFocusable(
            focusNode: widget.focusNode,
            // All of it: only a few lines show at rest.
            semanticLabel: widget.text,
            reveal: false,
            // A: on a few lines (back to the top from the end).
            onSelect: () => _more(line * 3),
            // Out to the sides so the text stays where it was.
            builder: (context, focused) => Transform.translate(
              offset: const Offset(-16, -12),
              child: SizedBox(
                height: height + 24,
                child: Stack(
                  fit: StackFit.passthrough,
                  children: [
                    if (focused)
                      Positioned.fill(
                        child: PlasticPill.soft(
                          base: c.surfaceFloat,
                          blur: false,
                          radius: HonuRadius.card,
                          child: const SizedBox.expand(),
                        ),
                      ),
                    // At rest it ends in "…" so it reads as more; focused
                    // (or under the mouse) it scrolls: keys, A, or the wheel.
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: focused
                          ? SingleChildScrollView(
                              controller: _scroll,
                              physics: desktopLayout
                                  ? const ClampingScrollPhysics()
                                  : const NeverScrollableScrollPhysics(),
                              child: Text(widget.text, style: style),
                            )
                          : Text(
                              widget.text,
                              style: style,
                              maxLines: lines,
                              overflow: TextOverflow.ellipsis,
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
}
