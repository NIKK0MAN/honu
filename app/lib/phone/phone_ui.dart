// The phone's building blocks (Figma "Visual — Mobile"): the same plastic
// as the TV and desktop, drawn at half a TV pod's size (phone pods are 342
// wide where the TV's are 660), with the phone's own type on top.
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/music.dart';
import '../features/music/album_page.dart' show MusicEqualiser;
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/plastic.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_mini_player.dart';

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
              final size = Size(
                width.isFinite ? width : box.maxWidth,
                phoneControl,
              );
              return lit
                  ? Stack(
                      alignment: Alignment.center,
                      children: [
                        PhoneHalf(
                          size: size,
                          child: PlasticFace(
                            focused: true,
                            radius: phoneControl,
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

/// Page controls (Figma "Soft · Page controls"): back and search
/// buttons, the search bar and the tab bar are one height; their faces (a
/// dome, or a groove) are 48/64 of it, as the TV's. Every button on the phone is
/// this tall: Apple's 44-point smallest comfortable tap.
const phoneControl = 44.0;
const phoneControlFace = phoneControl * 48 / 64;

/// The pod's long part, at [width] (the pod's own): the tab bar is this
/// tall, the same weight as a pod.
double phonePodPill(double width) => width * 104 / 660;

/// A round plastic icon button (back, search): a body [phoneControl]
/// across with a raised face in it, like the TV's back button.
class PhoneIconButton extends StatelessWidget {
  const PhoneIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.size = phoneControl,
    this.tint,
  });
  final HonuIcons icon;
  final String semanticLabel;
  final VoidCallback onPressed;
  final double size;

  /// The art's colour, as the page's pod takes it; Glass A if null.
  final Color? tint;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: semanticLabel,
    child: GestureDetector(
      onTap: onPressed,
      child: PhonePlastic(
        size: Size.square(size),
        base: tint == null ? null : plasticBase(context, tint),
        child: SizedBox.square(
          dimension: size * phoneControlFace / phoneControl,
          child: PhoneFace(
            child: Center(
              child: HonuIcon(
                icon,
                size: size < phoneControl ? 16 : 20,
                color: context.colors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The art tapped on any page: back (and Now Playing's song) hidden, to
/// see it whole, on every page until the art is tapped again.
final phoneArtBare = ValueNotifier(false);

/// A page's art, which hides or shows back (and the song) when tapped.
class PhoneArtTap extends StatelessWidget {
  const PhoneArtTap({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => phoneArtBare.value = !phoneArtBare.value,
    child: child,
  );
}

/// Back on a page's art (an album, film, show or book): small, in its top
/// left, as far in from the art's top as from the screen's side (the pod's
/// margin). A [Stack]'s child.
class PhoneBackButton extends StatelessWidget {
  const PhoneBackButton({super.key, this.tint, this.always = false});

  /// The page's art colour, as its pod.
  final Color? tint;

  /// Shown even while the art's tapped away (a page with no art to see).
  final bool always;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 24,
    top: MediaQuery.paddingOf(context).top + 24,
    child: ValueListenableBuilder(
      valueListenable: phoneArtBare,
      builder: (context, bare, child) {
        final hidden = bare && !always;
        return IgnorePointer(
          ignoring: hidden,
          child: AnimatedOpacity(
            opacity: hidden ? 0 : 1,
            duration: const Duration(milliseconds: 200),
            child: child,
          ),
        );
      },
      child: PhoneIconButton(
        icon: HonuIcons.back,
        semanticLabel: 'Back',
        tint: tint,
        onPressed: () => Navigator.of(context).maybePop(),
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
    this.control = false,
  });
  final String label;
  final VoidCallback onPressed;
  final bool lit;
  final HonuIcons? icon;

  /// A page control (Sort, Figma "Soft · Page controls"): as tall as the
  /// back button, the tab pills' plastic.
  final bool control;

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
          // A long genre ("Fiction / Fantasy / Epic, …") ends in an
          // ellipsis at the row's width instead of running off it.
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: HonuPhoneText.meta.copyWith(
                fontFamily: HonuPhoneText.body.fontFamily,
                color: color,
              ),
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
        child: control
            ? SizedBox(
                height: phoneControl,
                // The tab pills' plastic (the desktop's Explore and Sort
                // match its tabs); a face in it only when lit.
                child: _PlasticBehind(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: (phoneControl - phoneControlFace) / 2,
                    ),
                    child: SizedBox(
                      height: phoneControlFace,
                      child: lit
                          ? PhoneFace(
                              lit: true,
                              child: Center(widthFactor: 1, child: content),
                            )
                          : Center(widthFactor: 1, child: content),
                    ),
                  ),
                ),
              )
            : SizedBox(
                height: phoneControl,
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
  const PhoneHeading(this.text, {super.key, this.onTap});
  final String text;

  /// Tappable (a chevron after it): goes where the row comes from.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = HonuPhoneText.title.copyWith(
      fontSize: 19,
      color: c.textPrimary,
    );
    final heading = Padding(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 12),
      child: onTap == null
          ? Text(text, style: style)
          : Row(
              spacing: 6,
              children: [
                Flexible(child: Text(text, style: style)),
                HonuIcon(HonuIcons.chev, size: 16, color: c.textTertiary),
              ],
            ),
    );
    return onTap == null
        ? heading
        : Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: heading,
            ),
          );
  }
}

/// The TV's pod (a play circle joined to a pill), fitted to [width]: the
/// same plastic, tint and buttons, about half the TV's size.
class PhonePod extends StatelessWidget {
  const PhonePod({
    super.key,
    required this.width,
    required this.pod,
    this.nest = false,
  });
  final double width;
  final HonuPod pod;

  /// A page's own pod: with music playing, the mini player's disc sits on
  /// it (as on the desktop, Figma "A3 · Perch between"), flying here from
  /// the mini player and back.
  final bool nest;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: width * 150 / 660,
    child: FittedBox(
      child: SizedBox(
        width: 660,
        height: 150,
        child: nest
            ? ValueListenableBuilder(
                valueListenable: phoneMiniMusic,
                builder: (context, music, _) => music == null
                    ? pod
                    : ListenableBuilder(
                        listenable: music,
                        builder: (context, _) => _perched(music),
                      ),
              )
            : pod,
      ),
    ),
  );

  Widget _perched(MusicPlayer music) {
    final shown = music.current != null;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: HonuPod(
            circle: pod.circle,
            content: pod.content,
            menu: pod.menu,
            menuHeight: pod.menuHeight,
            onDismiss: pod.onDismiss,
            tint: pod.tint,
            nest: pod.nest,
            nestCount: pod.nestCount,
            nestChanges: pod.nestChanges,
            disc: shown,
          ),
        ),
        // On the perch: 80 in from the pod's right end, a third of it over
        // the pill's top edge (the desktop's nested disc).
        if (shown)
          Positioned(
            left: podPerchX - podPerchSize / 2,
            top: 13.667 - podPerchSize / 2,
            width: podPerchSize,
            height: podPerchSize,
            child: PhoneMiniDisc(music: music, nested: true),
          ),
      ],
    );
  }
}

/// Search in the desktop's style (Figma D01): a groove with the search
/// icon and "Search" sunk into a raised plastic bar. Closed, it's the
/// round search button; [open] grows it into the bar from [growFrom], over
/// [behind] (a page's title), which fades away.
class PhoneSearchBar extends StatefulWidget {
  const PhoneSearchBar({
    super.key,
    required this.controller,
    required this.open,
    required this.onOpen,
    required this.onClose,
    this.onChanged,
    this.onSubmitted,
    this.behind,
    this.growFrom = Alignment.centerRight,
    this.closable = true,
    this.autofocus = true,
    this.leading = 14,
    this.gap = 10,
  });

  /// Open: the icon this far into the groove, the words [gap] after it
  /// (the ☰ menu lines them up with its rows).
  final double leading, gap;

  /// Its ✕ (off where something else closes it, the ☰ menu).
  final bool closable;

  /// Open from the start, the keyboard comes up.
  final bool autofocus;

  final TextEditingController controller;
  final bool open;

  /// The end the button sits at, closed (the bar grows from there).
  final Alignment growFrom;
  final VoidCallback onOpen;
  final VoidCallback onClose;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? behind;

  /// Open or closed: it only grows sideways.
  static const height = phoneControl;

  @override
  State<PhoneSearchBar> createState() => _PhoneSearchBarState();
}

class _PhoneSearchBarState extends State<PhoneSearchBar>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: widget.open ? 1 : 0,
  );
  late final _t = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.open && widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => mounted ? _focus.requestFocus() : null,
      );
    }
  }

  @override
  void didUpdateWidget(PhoneSearchBar old) {
    super.didUpdateWidget(old);
    if (widget.open == old.open) return;
    if (widget.open) {
      // The keyboard comes up once the field has grown in.
      _c.forward().then((_) {
        if (mounted && widget.open) _focus.requestFocus();
      });
    } else {
      _focus.unfocus();
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _t.dispose();
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) => AnimatedBuilder(
        animation: _t,
        builder: (context, _) {
          final t = _t.value;
          final w = lerpDouble(phoneControl, box.maxWidth, t)!;
          const h = phoneControl;
          const inset = (phoneControl - phoneControlFace) / 2;
          final typing = t > 0.6; // room for the field
          final bar = SizedBox(
            width: w,
            height: h,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.open ? null : widget.onOpen,
              child: Semantics(
                button: !widget.open,
                label: widget.open ? null : 'Search',
                child: PhonePlastic(
                  size: Size(w, h),
                  child: Padding(
                    // The face: the button's dome, turning into the groove
                    // the bar's search is typed in.
                    padding: const EdgeInsets.all(inset),
                    child: Stack(
                      children: [
                        if (t < 1)
                          Positioned.fill(
                            child: Opacity(
                              opacity: 1 - t,
                              child: const PhoneFace(child: SizedBox.expand()),
                            ),
                          ),
                        Positioned.fill(
                          child: Opacity(
                            opacity: t,
                            child: CustomPaint(painter: _Groove(null)),
                          ),
                        ),
                        Positioned.fill(
                          child: ClipRect(
                            child: Row(
                              children: [
                                // Centred in the face; 14 into the groove.
                                SizedBox(
                                  width: lerpDouble(
                                    (phoneControlFace - 20) / 2,
                                    widget.leading,
                                    t,
                                  ),
                                ),
                                HonuIcon(
                                  HonuIcons.search,
                                  size: 20,
                                  color: Color.lerp(
                                    c.textPrimary,
                                    c.textSecondary,
                                    t,
                                  ),
                                ),
                                if (typing) ...[
                                  SizedBox(width: widget.gap),
                                  Expanded(
                                    child: Opacity(
                                      opacity: (t - 0.6) / 0.4,
                                      child: TextField(
                                        controller: widget.controller,
                                        focusNode: _focus,
                                        autocorrect: false,
                                        keyboardAppearance: Brightness.dark,
                                        textInputAction: TextInputAction.search,
                                        onChanged: widget.onChanged,
                                        onSubmitted: widget.onSubmitted,
                                        cursorColor: c.accentSage,
                                        style: HonuPhoneText.button.copyWith(
                                          color: c.textPrimary,
                                        ),
                                        decoration: InputDecoration.collapsed(
                                          hintText: 'Search',
                                          hintStyle: HonuPhoneText.button
                                              .copyWith(color: c.textSecondary),
                                        ),
                                      ),
                                    ),
                                  ),
                                  // Close: back to the button (a plus, turned).
                                  if (widget.closable)
                                    Semantics(
                                      button: true,
                                      label: 'Close search',
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: widget.onClose,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                          ),
                                          child: Opacity(
                                            opacity: (t - 0.6) / 0.4,
                                            child: Transform.rotate(
                                              angle: 0.785398,
                                              child: HonuIcon(
                                                HonuIcons.plus,
                                                size: 20,
                                                color: c.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          // As wide as the row: the button sits at its right end.
          return SizedBox(
            width: box.maxWidth,
            height: PhoneSearchBar.height,
            child: Stack(
              alignment: widget.growFrom,
              children: [
                if (widget.behind case final behind? when t < 1)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: 1 - t,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: behind,
                        ),
                      ),
                    ),
                  ),
                bar,
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A poster with its title and one line under it.
class PhonePoster extends StatelessWidget {
  const PhonePoster({
    super.key,
    required this.jellyfin,
    required this.item,
    this.under,
  });
  final Jellyfin jellyfin;
  final MediaItem item;
  final String? under;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      width: 110,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          SizedBox(
            height: 165,
            child: PhoneArt(
              jellyfin: jellyfin,
              item: item,
              image: item.poster,
              width: 110,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: HonuPhoneText.body.copyWith(
              fontSize: 13,
              color: c.textPrimary,
            ),
          ),
          if (under != null)
            Text(
              under!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: HonuPhoneText.label.copyWith(
                letterSpacing: 0,
                color: c.textTertiary,
              ),
            ),
        ],
      ),
    );
  }
}

/// Honu's loading mark: the green equaliser, beating while [moving].
class PhoneLoading extends StatelessWidget {
  const PhoneLoading({super.key, this.size = 44, this.moving = true});
  final double size;
  final bool moving;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: SizedBox.square(
      dimension: size,
      child: MusicEqualiser(moving: moving, color: context.colors.accentSage),
    ),
  );
}

/// Pull down to refresh, with the equaliser in place of the spinner:
/// still while pulling, beating once let go until [onRefresh] is done.
class PhoneRefresh extends StatefulWidget {
  const PhoneRefresh({super.key, required this.onRefresh, required this.child});
  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  State<PhoneRefresh> createState() => _PhoneRefreshState();
}

class _PhoneRefreshState extends State<PhoneRefresh> {
  RefreshIndicatorStatus? _status;

  @override
  Widget build(BuildContext context) {
    final s = _status;
    final shown =
        s != null &&
        s != RefreshIndicatorStatus.done &&
        s != RefreshIndicatorStatus.canceled;
    return Stack(
      children: [
        RefreshIndicator.noSpinner(
          onRefresh: widget.onRefresh,
          onStatusChange: (s) => setState(() => _status = s),
          child: widget.child,
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + 8,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: shown ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: Center(
                child: PhoneLoading(moving: s != RefreshIndicatorStatus.drag),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
