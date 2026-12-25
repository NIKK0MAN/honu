// A page's big title (album, artist, book, film, person): tight lines, and
// a long one steps down a size (88 → 64 → 44) to fit rather than being cut
// short at the big size. Only an extreme one ends in "…".
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

class FittedTitle extends StatelessWidget {
  const FittedTitle(this.text, {super.key, required this.color});

  final String text;
  final Color color;

  /// The sizes tried, biggest first, with how many lines each may take.
  static final _steps = [
    (style: HonuText.title.copyWith(height: 1.02), lines: 2),
    (style: HonuText.section.copyWith(height: 1.05), lines: 2),
    (style: HonuText.heading.copyWith(height: 1.1), lines: 3),
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context);
      var pick = _steps.last;
      for (final step in _steps) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: step.style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: step.lines,
        )..layout(maxWidth: box.maxWidth);
        final fits = !painter.didExceedMaxLines;
        painter.dispose();
        if (fits) {
          pick = step;
          break;
        }
      }
      return Text(
        text,
        maxLines: pick.lines,
        overflow: TextOverflow.ellipsis,
        style: pick.style.copyWith(color: color),
      );
    },
  );
}
