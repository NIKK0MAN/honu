// The phone's building blocks (Figma "Visual — Mobile"): the same plastic
// as the TV and desktop, drawn at half a TV pod's size (phone pods are 342
// wide where the TV's are 660), with the phone's own type on top.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/plastic.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';

/// TV plastic at half size: [child] laid out at twice [size], scaled down,
/// so its ridges, shadows and blurs keep the TV's proportions.
class PhoneHalf extends StatelessWidget {
  const PhoneHalf({super.key, required this.size, required this.child});
  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: size,
    child: FittedBox(
      child: SizedBox.fromSize(size: size * 2, child: child),
    ),
  );
}

/// A plastic pill (or circle, when square) in Glass A's frosted base,
/// [child] on top at phone size.
class PhonePlastic extends StatelessWidget {
  const PhonePlastic({
    super.key,
    required this.size,
    this.child,
    this.blur = true,
    this.base,
  });
  final Size size;
  final Widget? child;
  final bool blur;

  /// The plastic's colour; Glass A's frosted base if null.
  final Color? base;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      PhoneHalf(
        size: size,
        child: PlasticPill(
          base: base ?? context.colors.surfaceFloat,
          blur: blur,
          child: const SizedBox.expand(),
        ),
      ),
      ?child,
    ],
  );
}

/// A full-width button (Figma M15): [lit] is the cream face (the one thing
/// to press), otherwise plastic.
class PhoneButton extends StatelessWidget {
  const PhoneButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.lit = false,
    this.width = double.infinity,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool lit;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Text(
      label,
      style: (lit ? HonuPhoneText.button : HonuPhoneText.body).copyWith(
        color: lit ? c.focusOn : c.textPrimary,
      ),
    );
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Opacity(
          opacity: onPressed == null ? 0.5 : 1,
          child: LayoutBuilder(
            builder: (context, box) {
              final size = Size(width.isFinite ? width : box.maxWidth, 52);
              return lit
                  ? Stack(
                      alignment: Alignment.center,
                      children: [
                        PhoneHalf(
                          size: size,
                          child: PlasticFace(
                            focused: true,
                            radius: 52,
                            child: const SizedBox.expand(),
                          ),
                        ),
                        text,
                      ],
                    )
                  : PhonePlastic(size: size, child: text);
            },
          ),
        ),
      ),
    );
  }
}

/// A round plastic icon button (back, search): 40 across.
class PhoneIconButton extends StatelessWidget {
  const PhoneIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
  });
  final HonuIcons icon;
  final String semanticLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: semanticLabel,
    child: GestureDetector(
      onTap: onPressed,
      child: PhonePlastic(
        size: const Size.square(40),
        child: HonuIcon(icon, size: 20, color: context.colors.textPrimary),
      ),
    ),
  );
}

/// A small capital label over a field (SERVER, USERNAME).
class PhoneLabel extends StatelessWidget {
  const PhoneLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 6),
    child: Text(
      HonuText.label(text),
      style: HonuPhoneText.label.copyWith(color: context.colors.textSecondary),
    ),
  );
}

/// A text field in a groove (Figma M15): the phone's own keyboard types
/// into it.
class PhoneField extends StatelessWidget {
  const PhoneField({
    super.key,
    required this.controller,
    required this.semanticLabel,
    this.focusNode,
    this.obscure = false,
    this.error = false,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.leading,
    this.trailing,
  });

  final TextEditingController controller;
  final String semanticLabel;
  final FocusNode? focusNode;
  final bool obscure;
  final bool error;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return CustomPaint(
      painter: _Groove(error ? c.error : null),
      child: SizedBox(
        height: 48,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            spacing: 10,
            children: [
              ?leading,
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  autofocus: autofocus,
                  obscureText: obscure,
                  autocorrect: false,
                  enableSuggestions: !obscure,
                  keyboardType: keyboardType,
                  keyboardAppearance: Brightness.dark,
                  textInputAction: textInputAction,
                  autofillHints: autofillHints,
                  onChanged: onChanged,
                  onSubmitted: onSubmitted,
                  cursorColor: c.accentSage,
                  style: HonuPhoneText.body.copyWith(color: c.textPrimary),
                  decoration: InputDecoration.collapsed(
                    hintText: semanticLabel,
                    hintStyle: HonuPhoneText.body.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// The groove: a dark inset with its shade inside the top edge and a faint
/// light on the lip below; [error] outlines it.
class _Groove extends CustomPainter {
  _Groove(this.error);
  final Color? error;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    canvas.drawRRect(
      box.shift(const Offset(0, 0.5)),
      Paint()..color = const Color(0x14FFFFFF),
    );
    canvas.drawRRect(box, Paint()..color = const Color(0x3D000000));
    paintInnerShadow(
      canvas,
      Path()..addRRect(box),
      const Color(0x66000000),
      const Offset(0, 1.5),
      3,
    );
    if (error case final e?) {
      canvas.drawRRect(
        box,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = e,
      );
    }
  }

  @override
  bool shouldRepaint(_Groove old) => old.error != error;
}

/// A resting plastic face behind [child] (the tab you're on), at half the
/// TV's size; [lit] is the cream face.
class PhoneFace extends StatelessWidget {
  const PhoneFace({super.key, required this.child, this.lit = false});
  final Widget child;
  final bool lit;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, box) => PhoneHalf(
            size: box.biggest,
            child: PlasticFace(
              focused: lit,
              radius: box.maxHeight,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
      child,
    ],
  );
}

/// A plastic chip (Figma M02 "Sort · Recently added", M17 genres): 36
/// tall, cream when [lit].
class PhoneChip extends StatelessWidget {
  const PhoneChip({
    super.key,
    required this.label,
    required this.onPressed,
    this.lit = false,
    this.icon,
  });
  final String label;
  final VoidCallback onPressed;
  final bool lit;
  final HonuIcons? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = lit ? c.focusOn : c.textPrimary;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (icon != null) HonuIcon(icon!, size: 16, color: color),
          Text(
            label,
            style: HonuPhoneText.meta.copyWith(
              fontFamily: HonuPhoneText.body.fontFamily,
              color: color,
            ),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      selected: lit,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: SizedBox(
          height: 36,
          child: lit
              ? PhoneFace(
                  lit: true,
                  child: Center(widthFactor: 1, child: content),
                )
              : _PlasticBehind(child: content),
        ),
      ),
    );
  }
}

/// Glass A plastic sized to [child] (chips, whose width comes from text).
class _PlasticBehind extends StatelessWidget {
  const _PlasticBehind({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, box) =>
              PhonePlastic(size: box.biggest, blur: false),
        ),
      ),
      child,
    ],
  );
}

/// An item's art, or a quiet block while there's none (Figma tiles).
class PhoneArt extends StatelessWidget {
  const PhoneArt({
    super.key,
    required this.jellyfin,
    required this.item,
    required this.image,
    required this.width,
  });
  final Jellyfin jellyfin;
  final MediaItem item;
  final (String, String, String)? image;

  /// Laid-out width; decoded at 3× for sharp phone screens.
  final double width;

  @override
  // Square corners, as the live build's art.
  Widget build(BuildContext context) => ClipRect(
    child: image == null
        ? ColoredBox(color: context.colors.surfaceGlass)
        : HonuImage(
            url: jellyfin.imageUrl(image!, maxWidth: (width * 3).round()),
            headers: jellyfin.headers,
            width: (width * 3).round(),
            blurHash: item.blurHash(image),
          ),
  );
}

/// A row heading (Figma "Continue watching").
class PhoneHeading extends StatelessWidget {
  const PhoneHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 28, 24, 12),
    child: Text(
      text,
      style: HonuPhoneText.title.copyWith(
        fontSize: 19,
        color: context.colors.textPrimary,
      ),
    ),
  );
}

/// The TV's pod (a play circle joined to a pill), fitted to [width]: the
/// same plastic, tint and buttons, about half the TV's size.
class PhonePod extends StatelessWidget {
  const PhonePod({super.key, required this.width, required this.pod});
  final double width;
  final HonuPod pod;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: width * 150 / 660,
    child: FittedBox(child: SizedBox(width: 660, height: 150, child: pod)),
  );
}
