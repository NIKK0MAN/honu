// The Lyrics tab: lines that follow the song, the sung one large.
part of 'album_page.dart';

/// The playing song's lyrics (Figma 11d). Synced lyrics follow the song:
/// the line being sung is large and bright, the page keeps it in view.
/// Unsynced ones are shown as they are.
class _LyricsView extends StatefulWidget {
  const _LyricsView({
    required this.focusNode,
    required this.lines,
    required this.position,
    required this.tabNode,
    required this.onSide,
  });
  final FocusNode focusNode;

  /// The Lyrics tab, and moving along the tabs from it (Left and Right
  /// here go along the tabs, as if from the Lyrics tab).
  final FocusNode tabNode;
  final void Function(TraversalDirection) onSide;
  final List<({Duration? at, String text})> lines;
  final Duration position;

  @override
  State<_LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<_LyricsView> {
  final _scroll = ScrollController();
  int _shown = -1;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Puts line [i]'s middle in the middle of the lyrics you can see (above
  /// the pod). Aims at where the lines will be once they've grown and
  /// shrunk, so it runs alongside that rather than after it.
  void _centre(int i) {
    final width = (context.findRenderObject() as RenderBox?)?.size.width;
    if (!mounted || width == null || !_scroll.hasClients) return;
    final scaler = MediaQuery.textScalerOf(context);
    double height(int j) =>
        _fit(
          _lyric(widget.lines[j].text),
          j == i ? HonuText.heading : HonuText.bodySmall,
          width,
          scaler,
        ).height +
        16;
    var top = _fadeTop;
    for (var j = 0; j < i; j++) {
      top += height(j);
    }
    final p = _scroll.position;
    _scroll.animateTo(
      math.max(
        p.minScrollExtent,
        top + height(i) / 2 - (p.viewportDimension - _underPod) / 2,
      ),
      duration: _lyricPace,
      curve: Curves.easeOutCubic,
    );
  }

  /// Up / Down scroll the lyrics a few lines; at the top, Up leaves them
  /// (to the tabs), and at the end Down goes on to the pod.
  void _move(TraversalDirection d) {
    final vertical = d == TraversalDirection.up || d == TraversalDirection.down;
    final p = _scroll.position;
    final up = d == TraversalDirection.up;
    final atEdge = up
        ? p.pixels <= p.minScrollExtent
        : p.pixels >= p.maxScrollExtent;
    if (!vertical) {
      // As from the Lyrics tab: Left to the tab before it.
      widget.tabNode.requestFocus();
      widget.onSide(d);
      return;
    }
    if (up && atEdge) {
      widget.tabNode.requestFocus(); // up to the tabs
      return;
    }
    if (atEdge) {
      widget.focusNode.focusInDirection(d);
      return;
    }
    _scroll.animateTo(
      (p.pixels + (up ? -180 : 180)).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      ),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  int get _current {
    var at = -1;
    for (final (i, l) in widget.lines.indexed) {
      final start = l.at;
      if (start == null || start > widget.position) break;
      at = i;
    }
    return at;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final synced = widget.lines.any((l) => l.at != null);
    final now = synced ? _current : -1;
    if (now != _shown) {
      _shown = now;
      WidgetsBinding.instance.addPostFrameCallback((_) => _centre(now));
    }
    // Focusable, so the D-pad can scroll them (lyrics without timings
    // don't move by themselves). Full width and no scrollbar: it flashed up
    // at every new line.
    return Actions(
      actions: {
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (i) => _move(i.direction),
        ),
      },
      child: Focus(
        focusNode: widget.focusNode,
        // Reached only on purpose (Down from the tabs, Up from the pod):
        // the area runs down beside the pod, and moving across the pod
        // mustn't land here.
        skipTraversal: true,
        // Focused, the other lines brighten a little: you're scrolling them.
        onFocusChange: (_) => setState(() {}),
        child: Stack(
          children: [
            ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: SingleChildScrollView(
                controller: _scroll,
                // Room to scroll the first and last lines clear of the fades.
                padding: EdgeInsets.only(
                  top: _fadeTop,
                  bottom: _underPod + _fadeBottom / 2,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, l) in widget.lines.indexed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: AnimatedDefaultTextStyle(
                            duration: _lyricPace,
                            curve: Curves.easeOutCubic,
                            style: i == now
                                ? HonuText.heading.copyWith(
                                    color: c.textPrimary,
                                  )
                                : HonuText.bodySmall.copyWith(
                                    color: synced && !widget.focusNode.hasFocus
                                        ? c.textTertiary
                                        : c.textSecondary,
                                  ),
                            child: _LyricLine(_lyric(l.text)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            // Soft edges instead of a hard cut: the page colour fading in
            // at the top and bottom (two-stop gradients; longer ones
            // misdraw on the box).
            // From the pod's top edge down, plain page colour.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: _underPod,
              child: IgnorePointer(child: ColoredBox(color: c.ground)),
            ),
            for (final top in [true, false])
              Positioned(
                left: 0,
                right: 0,
                top: top ? 0 : null,
                bottom: top ? null : _underPod,
                height: top ? _fadeTop : _fadeBottom,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: top
                            ? Alignment.topCenter
                            : Alignment.bottomCenter,
                        end: top ? Alignment.bottomCenter : Alignment.topCenter,
                        colors: [c.ground, c.ground.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A lyric line: up to two lines at its full size (lines stay much the
/// same size); only one too long even for two shrinks to fit them.
class _LyricLine extends StatelessWidget {
  const _LyricLine(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final (:scale, height: _) = _fit(
        text,
        DefaultTextStyle.of(context).style,
        box.maxWidth,
        MediaQuery.textScalerOf(context),
      );
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: box.maxWidth / scale,
          child: Text(text, maxLines: 2),
        ),
      );
    },
  );
}

String _lyric(String text) => text.isEmpty ? '♪' : text;

// How long a lyric line takes to grow (or shrink back), and the scroll
// that centres it runs as long.
const _lyricPace = Duration(milliseconds: 250);

/// A lyric line's shrink (1 if it fits two lines at full size) and the
/// height it then takes.
({double scale, double height}) _fit(
  String text,
  TextStyle style,
  double width,
  TextScaler scaler,
) {
  // Kept: the position ticks four times a second, and measuring every line
  // again each time made the lyrics stutter as they moved.
  final key = (text, style.fontSize, style.fontWeight, width, scaler);
  if (_fits[key] case final known?) return known;
  if (_fits.length > 2000) _fits.clear();
  return _fits[key] = _measure(text, style, width, scaler);
}

final _fits =
    <
      (String, double?, FontWeight?, double, TextScaler),
      ({double scale, double height})
    >{};

({double scale, double height}) _measure(
  String text,
  TextStyle style,
  double width,
  TextScaler scaler,
) {
  var scale = 1.0;
  while (true) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 2,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: width / scale);
    final over = painter.didExceedMaxLines, height = painter.height * scale;
    painter.dispose();
    if (!over || scale <= 0.5) return (scale: scale, height: height);
    scale -= 0.05;
  }
}

// The lyrics' soft edges. The bottom one is tall, so lines dim gradually
// over two or three; it reaches its end just under the top of the pod's
// pill, so lines are still faintly there right down to the pod (ending
// above it left an empty band; ending lower showed them behind it). The top
// one is short, leaving room for the line being sung.
const _fadeTop = 56.0, _fadeBottom = 170.0;

// From the screen's bottom edge to where the lyrics have faded out: 12 px
// under the top of the pod's pill (at y 903).
// From the bottom up to just under the pod's top edge (35 below it).
double get _underPod => podTopFromBottom - 35;
