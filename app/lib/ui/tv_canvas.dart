// TV layout is designed on a 1920-wide canvas (Figma). Steam's Gaming Mode
// often runs apps at 1280×800, and TVs may be 4K, so the whole app is laid
// out 1920 wide and scaled to the real window. Taller screens (16:10) get a
// taller canvas rather than black bars.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'layout.dart';

const designWidth = 1920.0;

/// Desktop: a window narrower than this stops shrinking what's on it (its
/// text would get too small to read) and shows fewer things instead.
const smallestWindow = 1280.0;

class TvCanvas extends StatelessWidget {
  const TvCanvas({super.key, required this.child, this.width});
  final Widget child;

  /// Lays [child] out this wide and scales it to fit, phones included (the
  /// phone's video player: the desktop one, in a smaller window).
  final double? width;

  @override
  Widget build(BuildContext context) {
    // Phones draw at their real size (their own Figma screens).
    // (In a computer's window they stay on a canvas, at its real size, so the
    // page under it isn't built anew as the window gets narrow.)
    if (onPhone && width == null) return child;
    return LayoutBuilder(
      builder: (context, box) {
        if (!box.hasBoundedWidth || box.maxWidth == 0) return child;
        final across =
            width ??
            (phoneLayout
                ? box.maxWidth
                : desktopLayout
                ? designWidth * math.min(1, box.maxWidth / smallestWindow)
                : designWidth);
        final scale = box.maxWidth / across;
        final canvas = Size(across, box.maxHeight / scale);
        final media = MediaQuery.of(context);
        return FittedBox(
          fit: BoxFit.contain,
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: canvas,
            child: MediaQuery(
              data: media.copyWith(
                size: canvas,
                padding: media.padding / scale,
                viewPadding: media.viewPadding / scale,
                // A phone's larger text, as far as a pod has room for.
                textScaler: phoneLayout
                    ? media.textScaler.clamp(maxScaleFactor: 1.3)
                    : null,
                devicePixelRatio: media.devicePixelRatio * scale,
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
