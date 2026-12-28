// The tab bar, folding to a circle as a page scrolls.
part of 'phone_shell.dart';

/// The tab bar (Figma M21d, Glass A): the sections' icons in a plastic
/// pill [phoneControl] tall, the one you're on in a raised face; ☰ has the
/// rest. As iOS's: slide a finger along it and the face follows, the tab
/// changing when it lifts; tapping the tab you're on again goes to its top.
class PhoneTabBar extends StatefulWidget {
  const PhoneTabBar({
    super.key,
    required this.tabs,
    required this.chosen,
    required this.onChoose,
    this.fold = 0,
    this.glide = 0,
    this.shrink = 0,
    this.onUnfold,
    this.icons = _NavTrayState._icons,
  });

  /// One per tab (the sections', or Music mode's views).
  final List<HonuIcons> icons;

  /// Folded into the pod's circle at its right end (1): the pod's plastic
  /// holds it, the tab you're on in a face the size of the pod's buttons.
  final double fold;

  /// The icons gone from their places to the folded circle's (1).
  final double glide;

  /// The bar drawn in to a circle round the tab you're on (1).
  final double shrink;

  /// The folded circle tapped: open it back out.
  final VoidCallback? onUnfold;

  final List<String> tabs;
  final int chosen;

  /// A tab tapped (the one you're on, again: to its top) or slid to.
  final ValueChanged<int> onChoose;

  @override
  State<PhoneTabBar> createState() => _PhoneTabBarState();
}

class _PhoneTabBarState extends State<PhoneTabBar> {
  /// The finger's place along the bar while sliding.
  double? _finger;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final n = widget.tabs.length;
    return LayoutBuilder(
      builder: (context, box) {
        // As tall as a pod's long part; the chosen tab's face 48/64 of it.
        final w = box.maxWidth, h = phonePodPill(w), face = h * 48 / 64;
        final pad = (h - face) / 2;
        // Each tab's middle, the icons 64 wide spread edge to edge.
        double middle(int i) => pad + 32 + i * (w - 2 * pad - 64) / (n - 1);
        int nearest(double x) =>
            ((x - middle(0)) / (middle(1) - middle(0))).round().clamp(0, n - 1);
        final finger = _finger?.clamp(middle(0), middle(n - 1));
        final lit = finger == null ? widget.chosen : nearest(finger);
        void end() {
          final to = finger == null ? null : nearest(finger);
          setState(() => _finger = null);
          if (to != null && to != widget.chosen) widget.onChoose(to);
        }

        final t = widget.fold, shrink = widget.shrink;
        final small = max(t, shrink), folded = small > 0;
        final circle = w - h / 2;
        // The icons gather into the folded circle, all but the tab you're
        // on fading as they go.
        double at(int i) => lerpDouble(
          lerpDouble(middle(i), middle(widget.chosen), shrink),
          circle,
          widget.glide,
        )!;
        // The plastic fades where it is, into the pod, or grows back out
        // from round the tab you're on.
        final left = lerpDouble(0, at(widget.chosen) - h / 2, shrink)!;
        final body = lerpDouble(w, h, shrink)!;
        // In the pod: a face the size of its buttons (pod units, scaled).
        final folds = 62 * w / 660;
        final faceW = lerpDouble(64, folds, small)!;
        final faceH = lerpDouble(face, folds, small)!;
        final bar = Stack(
          clipBehavior: Clip.none, // the folded pod's shadow
          children: [
            Positioned(
              left: left,
              top: 0,
              child: Opacity(
                opacity: (1 - t * 2).clamp(0.0, 1.0),
                child: PhonePlastic(size: Size(body, h), pod: true),
              ),
            ),
            // The face: under the finger while sliding, else it glides to
            // the tab you're on.
            AnimatedPositioned(
              duration: finger == null && !folded
                  ? const Duration(milliseconds: 260)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              left: (finger ?? at(widget.chosen)) - faceW / 2,
              top: (h - faceH) / 2,
              child: PhoneFace(
                chosen: true,
                child: SizedBox(width: faceW, height: faceH),
              ),
            ),
            for (final (i, tab) in widget.tabs.indexed)
              Positioned(
                left: at(i) - 32,
                top: 0,
                child: Opacity(
                  opacity: i == widget.chosen
                      ? 1
                      : (1 - small * 2).clamp(0.0, 1.0),
                  child: PhoneTap(
                    look: PhoneLook.face,
                    label: tab,
                    selected: i == widget.chosen,
                    onTap: folded ? null : () => widget.onChoose(i),
                    child: SizedBox(
                      width: 64,
                      height: h,
                      child: PhoneTabFace(
                        size: Size(faceW, faceH),
                        builder: (over) => HonuIcon(
                          widget.icons[i],
                          size: 22,
                          color: over
                              ? c.focusOn
                              : i == lit
                              ? c.textPrimary
                              : c.textOnPlastic,
                          filled: i == lit,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
        return SizedBox(
          height: h,
          child: folded
              ? Semantics(
                  button: true,
                  label: 'Show tabs',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onUnfold,
                    child: ExcludeSemantics(child: bar),
                  ),
                )
              : GestureDetector(
                  onHorizontalDragStart: (d) =>
                      setState(() => _finger = d.localPosition.dx),
                  onHorizontalDragUpdate: (d) =>
                      setState(() => _finger = d.localPosition.dx),
                  onHorizontalDragEnd: (_) => end(),
                  onHorizontalDragCancel: end,
                  child: bar,
                ),
        );
      },
    );
  }
}
