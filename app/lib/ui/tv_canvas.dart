// TV layout is designed on a 1920-wide canvas (Figma). Steam's Gaming Mode
// often runs apps at 1280×800, and TVs may be 4K, so the whole app is laid
// out 1920 wide and scaled to the real window. Taller screens (16:10) get a
// taller canvas rather than black bars.
import 'package:material_ui/material_ui.dart';

import 'layout.dart';

const designWidth = 1920.0;

class TvCanvas extends StatelessWidget {
  const TvCanvas({super.key, required this.child, this.width});
  final Widget child;

  /// Lays [child] out this wide and scales it to fit, phones included (the
  /// phone's video player: the desktop one, as on a 1500 px window).
  final double? width;

  @override
  Widget build(BuildContext context) {
    // Phones draw at their real size (their own Figma screens).
    if (phoneLayout && width == null) return child;
    return LayoutBuilder(
      builder: (context, box) {
        if (!box.hasBoundedWidth || box.maxWidth == 0) return child;
        final scale = box.maxWidth / (width ?? designWidth);
        final canvas = Size(width ?? designWidth, box.maxHeight / scale);
        final media = MediaQuery.of(context);
        return FittedBox(
          fit: BoxFit.contain,
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: canvas,
            child: MediaQuery(
              data: media.copyWith(
                size: canvas,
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
