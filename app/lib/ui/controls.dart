// Controls from the Figma "Controls" section: Button, Icon button, Chip,
// Segmented control and Toggle. Sizes and paddings match the components.
// Glass fills are drawn without live blur: Honu limits live blur to one
// layer on screen for the Vega 11 GPU.
import 'package:material_ui/material_ui.dart';

import 'focusable.dart';
import 'layout.dart';
import 'icons.dart';
import 'plastic.dart';
import 'pod.dart';
import 'sheet.dart';
import 'theme.dart';
import 'tokens.dart';

enum HonuButtonSize { large, small }

extension on Widget {
  /// Scrolls this into view in its own list whenever [active] turns on
  /// (the selected segment, also when changed by the bumpers).
  Widget withKeepInView(bool active) =>
      _KeepInView(active: active, child: this);
}

class _KeepInView extends StatefulWidget {
  const _KeepInView({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<_KeepInView> createState() => _KeepInViewState();
}

class _KeepInViewState extends State<_KeepInView> {
  @override
  void initState() {
    super.initState();
    if (widget.active) _reveal();
  }

  @override
  void didUpdateWidget(_KeepInView old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _reveal();
  }

  // Only the nearest list (the pill), never the page around it.
  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final box = context.findRenderObject();
    if (!mounted || box == null || !box.attached) return;
    Scrollable.maybeOf(context)?.position.ensureVisible(
      box,
      alignment: 0.5,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  });

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Default: glass fill + hairline. Focused: solid focus fill.
class HonuButton extends StatelessWidget {
  const HonuButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.size = HonuButtonSize.large,
    this.autofocus = false,
    this.focusNode,
    this.lit = false,
    this.stretch = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final HonuIcons? icon;
  final HonuButtonSize size;

  /// Fills the width it's given, its label centred (a sheet's buttons).
  final bool stretch;
  final bool autofocus;
  final FocusNode? focusNode;

  /// Drawn as focused whatever the focus or pointer (the one thing to
  /// press, like the video pod's Skip intro).
  final bool lit;

  @override
  Widget build(BuildContext context) {
    final large = size == HonuButtonSize.large;
    final ready = onPressed != null;
    final button = HonuFocusable(
      onSelect: onPressed,
      autofocus: autofocus,
      focusNode: focusNode,
      builder: (context, focused) => _Pill(
        focused: ready && (focused || lit),
        // Cream already: chosen, a ring stands off it.
        outerRing: ready && lit && focused,
        off: !ready,
        stretch: stretch,
        padding: EdgeInsets.symmetric(
          horizontal: stretch ? 16 : (large ? 36 : 26),
          vertical: large ? 20 : 14,
        ),
        children: [
          if (icon != null) HonuIcon(icon!, size: large ? 22 : 18),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: large ? HonuText.button : HonuText.tileTitle,
            ),
          ),
        ],
      ),
    );
    // Can't be pressed yet: dim and flat (Figma "Works for everyone", 3).
    final spoken = ready
        ? MergeSemantics(child: Semantics(button: true, child: button))
        : MergeSemantics(
            child: Semantics(button: true, enabled: false, child: button),
          );
    return stretch ? RowBleed(child: spoken) : spoken;
  }
}

/// Page controls (Figma "Soft · Page controls"): back buttons, tabs and
/// chips are one height, a back button's; their faces are a pod button's
/// (52, scaled like the pod), the plastic round them in proportion.
double get controlFace => 52 * podScale;
double get controlHeight => controlFace * 64 / 48;
double get _controlInset => (controlHeight - controlFace) / 2;

/// Round icon-only button (a back button). Needs a spoken name.
class HonuIconButton extends StatelessWidget {
  const HonuIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.diameter,
    this.autofocus = false,
    this.tint,
    this.focusNode,
  });

  final HonuIcons icon;
  final String semanticLabel;
  final VoidCallback? onPressed;

  /// Null: its face the size of a pod's buttons, its collar in proportion.
  final double? diameter;
  final bool autofocus;
  final FocusNode? focusNode;

  /// The art behind's colour, on a page with art; null: frosted.
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HonuFocusable(
      onSelect: onPressed,
      autofocus: autofocus,
      focusNode: focusNode,
      semanticLabel: semanticLabel,
      // One soft layer taking the art's colour, a cream dome in it when
      // focused; on plastic, a faint face.
      builder: (context, focused) {
        final d = diameter ?? controlHeight;
        final glyph = Center(
          child: HonuIcon(
            icon,
            size: diameter == null ? 22 * podScale : 26,
            color: focused ? c.focusOn : c.textPrimary,
          ),
        );
        if (_onPlastic(context)) {
          return SizedBox.square(
            dimension: d,
            child: PlasticFace(focused: focused, child: glyph),
          );
        }
        return PlasticPill.soft(
          base: plasticBase(context, tint),
          child: SizedBox.square(
            dimension: d,
            child: focused
                ? Padding(
                    padding: EdgeInsets.all(d / 8),
                    child: PlasticFace(focused: true, child: glyph),
                  )
                : glyph,
          ),
        );
      },
    );
  }
}

/// Filter chip. Selected: a raised, lit-edged face, as the nav's tab and the
/// phone's chips (cream is only ever focus). Focus shows as a ring so a
/// focused-but-unselected chip still reads as unselected.
class HonuChip extends StatelessWidget {
  const HonuChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.icon,
    this.focusNode,
    this.semanticLabel,
  });

  final String label;

  /// Out loud, where it isn't just [label] ("Remove Drama").
  final String? semanticLabel;
  final bool selected;
  final VoidCallback? onPressed;
  final HonuIcons? icon;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    // On the page (Explore, Sort): soft plastic, a cream dome in it when
    // focused, a raised one when chosen. Sheets keep their rows' look.
    if (sheetSurface(context) == null) return _plastic(context);
    return HonuFocusable(
      onSelect: onPressed,
      focusNode: focusNode,
      semanticLabel: semanticLabel,
      selected: selected,
      builder: (context, focused) => _Pill(
        focused: false,
        chosen: selected,
        ring: focused,
        // Not chosen: grey, like the nav's other tabs and the segments.
        muted: !selected,
        gap: 10,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        children: [
          if (icon != null)
            HonuIcon(
              icon!,
              size: 20,
              color: selected || focused ? null : context.colors.textOnPlastic,
            ),
          // A long name (some genre tags list several) ends in "…" rather
          // than running past its sheet.
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: HonuText.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

extension on HonuChip {
  // As tall as a back button; in a [HonuChipGroup] the group's plastic
  // holds it.
  Widget _plastic(BuildContext context) {
    final c = context.colors;
    final chip = HonuFocusable(
      selected: selected,
      onSelect: onPressed,
      focusNode: focusNode,
      builder: (context, focused) {
        final ink = focused ? c.focusOn : c.textPrimary;
        final content = SizedBox(
          height: controlFace,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 10,
              children: [
                if (icon != null) HonuIcon(icon!, size: 20, color: ink),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HonuText.tileTitle.copyWith(color: ink),
                  ),
                ),
              ],
            ),
          ),
        );
        return focused || selected
            ? PlasticFace(
                focused: focused,
                chosen: selected,
                radius: HonuRadius.pill,
                child: content,
              )
            : content;
      },
    );
    return context.getInheritedWidgetOfExactType<_InGroup>() != null
        ? chip
        : _chipPlastic(context, chip);
  }
}

Widget _chipPlastic(BuildContext context, Widget child) => PlasticPill.soft(
  base: context.colors.surfaceFloat,
  blur: false,
  child: Padding(padding: EdgeInsets.all(_controlInset), child: child),
);

/// A page's [HonuChip]s (Sort, Explore) sharing one plastic pill, each its
/// own stop for the remote.
class HonuChipGroup extends StatelessWidget {
  const HonuChipGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _chipPlastic(
    context,
    _InGroup(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: children,
      ),
    ),
  );
}

class _InGroup extends InheritedWidget {
  const _InGroup({required super.child});

  @override
  bool updateShouldNotify(_InGroup old) => false;
}

/// Segmented control: for in-page views (Album / Queue / Lyrics, seasons,
/// appearance). The selected segment is filled.
class HonuSegmented<T> extends StatelessWidget {
  const HonuSegmented({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.focusNodes,
    this.tint,
  });

  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onChanged;

  /// Nodes for the segments, in order, when the page moves focus between
  /// them itself (bumpers).
  final List<FocusNode>? focusNodes;

  /// The art's colour, as the pods on the same page take it.
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        for (final (i, e) in options.entries.indexed)
          HonuFocusable(
            focusNode: focusNodes?.elementAtOrNull(i),
            onSelect: () => onChanged(e.key),
            selected: e.key == selected,
            builder: (context, focused) {
              final on = e.key == selected;
              final label = Container(
                height: controlFace,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: DefaultTextStyle.merge(
                  style: HonuText.tileTitle.copyWith(
                    color: focused
                        ? c.focusOn
                        : on
                        ? c.textPrimary
                        : c.textOnPlastic,
                  ),
                  child: Text(e.value),
                ),
              );
              return focused || on
                  ? PlasticFace(
                      focused: focused,
                      chosen: on,
                      radius: HonuRadius.pill,
                      child: label,
                    )
                  : label;
            },
          ).withKeepInView(e.key == selected),
      ],
    );
    // Too many segments for the space (a show with many seasons): they
    // scroll sideways inside the pill, following focus. As tall and as soft
    // as the chips beside it: the chosen
    // segment rimmed in cream, the focused one cream. No blur: it sits on
    // the plain page.
    return PlasticPill.soft(
      base: plasticBase(context, tint),
      blur: false,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.all(_controlInset),
        child: row,
      ),
    );
  }
}

/// On/off switch, 72×40. On: sage track.
class HonuToggle extends StatelessWidget {
  const HonuToggle({
    super.key,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HonuFocusable(
      onSelect: () => onChanged(!value),
      toggled: value,
      semanticLabel: semanticLabel,
      builder: (context, focused) {
        // Inside a focused row the background is the focus fill, so the off
        // track and knob switch to the "on focus" colour to stay visible.
        final onFill = OnFocusFill.of(context);
        final track = value
            ? c.accentSage
            : onFill
            ? c.focusOn.withValues(alpha: 0.25)
            : c.surfaceGlassStrong;
        final knob = !value && onFill ? c.focusOn : c.focusFill;
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: focusRing(context, focused) ?? const BoxDecoration(),
          child: PlasticSwitch(
            value: value,
            size: const Size(72, 40),
            track: track,
            knob: knob,
          ),
        );
      },
    );
  }
}

/// A switch's looks (Figma "One style", change 2): a soft groove in [track]
/// and a plastic [knob].
class PlasticSwitch extends StatelessWidget {
  const PlasticSwitch({
    super.key,
    required this.value,
    required this.size,
    required this.track,
    required this.knob,
  });

  final bool value;
  final Size size;
  final Color track;
  final Color knob;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: value ? 1 : 0),
    duration: const Duration(milliseconds: 150),
    builder: (context, at, _) =>
        CustomPaint(size: size, painter: _SwitchPainter(at, track, knob)),
  );
}

class _SwitchPainter extends CustomPainter {
  _SwitchPainter(this.at, this.track, this.knob);

  /// The knob's place: 0 off, 1 on.
  final double at;
  final Color track;
  final Color knob;

  @override
  void paint(Canvas canvas, Size size) {
    const black = Color(0xFF000000);
    final h = size.height;
    final groove = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(h / 2)),
      );
    canvas.drawPath(groove, Paint()..color = track);
    paintInnerShadow(
      canvas,
      groove,
      black.withValues(alpha: 0.35),
      Offset(0, h * 0.06),
      h * 0.15,
    );
    final dome = Rect.fromCircle(
      center: Offset(h / 2 + (size.width - h) * at, h / 2),
      radius: h * 0.4,
    );
    canvas.drawOval(
      dome.shift(Offset(0, h * 0.05)),
      Paint()
        ..color = black.withValues(alpha: 0.3)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, h * 0.05),
    );
    canvas.drawOval(
      dome,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [knob, Color.lerp(knob, black, 0.2)!],
        ).createShader(dome),
    );
  }

  @override
  bool shouldRepaint(_SwitchPainter old) =>
      old.at != at || old.track != track || old.knob != knob;
}

/// Whether [context] is on plastic already: a pod, a menu, a phone sheet.
bool _onPlastic(BuildContext context) =>
    isInPod(context) || PlasticScope.on(context);

/// What a button, field or row is drawn on (Figma "Explore · One style" B):
/// one soft layer on a page, a faint face on plastic, cream when [focused].
/// Behind [child], so a field or a toggle in it keeps its state as the
/// focus moves.
class PlasticControl extends StatelessWidget {
  const PlasticControl({
    super.key,
    required this.child,
    this.focused = false,
    this.radius,
    this.tint,
  });

  final Widget child;
  final bool focused;

  /// Corner radius; null: round.
  final double? radius;

  /// The art's colour, on a page with art; null: frosted.
  final Color? tint;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      Positioned.fill(
        child: focused || _onPlastic(context)
            ? PlasticFace(
                focused: focused,
                radius: radius,
                child: const SizedBox.expand(),
              )
            : PlasticPill.soft(
                base: plasticBase(context, tint),
                radius: radius,
                blur: false, // on the plain page
                child: const SizedBox.expand(),
              ),
      ),
      child,
    ],
  );
}

/// Shared pill: [PlasticControl]'s surface, cream when [focused].
class _Pill extends StatelessWidget {
  const _Pill({
    required this.focused,
    required this.padding,
    required this.children,
    this.ring = false,
    this.chosen = false,
    this.outerRing = false,
    this.off = false,
    this.gap = 12,
    this.muted = false,
    this.stretch = false,
  });

  final bool stretch;
  final bool focused;
  final bool ring;

  /// The one chosen, at rest: raised, its edge lit.
  final bool chosen;

  /// A ring round it with a gap between, over a cream face.
  final bool outerRing;

  /// Can't be pressed: flat, its text grey.
  final bool off;

  /// Grey text (an unchosen chip); focused or filled, it's full.
  final bool muted;
  final EdgeInsets padding;
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final corner = rowRadius(sheetSurface(context));
    final label = DefaultTextStyle.merge(
      style: TextStyle(
        color: focused
            ? c.focusOn
            : off
            ? c.textTertiary
            : muted && !ring
            ? c.textOnPlastic
            : c.textPrimary,
      ),
      child: Row(
        mainAxisSize: stretch ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: gap,
        children: children,
      ),
    );
    if (off) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: c.surfaceGlass,
          borderRadius: BorderRadius.circular(corner),
          border: Border.all(color: c.borderHairline),
        ),
        child: Padding(padding: padding, child: label),
      );
    }
    final pill = Container(
      foregroundDecoration: ring
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(corner),
              border: Border.all(color: c.focusFill, width: 3),
            )
          : null,
      child: chosen
          ? PlasticFace(
              focused: false,
              chosen: true,
              radius: corner,
              child: Padding(padding: padding, child: label),
            )
          : PlasticControl(
              focused: focused,
              radius: corner,
              child: Padding(padding: padding, child: label),
            ),
    );
    if (!outerRing) return pill;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        pill,
        Positioned.fill(
          left: -8,
          top: -8,
          right: -8,
          bottom: -8,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(corner + 8),
                border: Border.all(color: c.focusFill, width: 3),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Desktop: [child] (a page's back button) shows only while [shown] (the
/// pointer over the page's art, or the art scrolled away), or while it's
/// under the pointer or focused; as the music seek bar does. TV: always.
class HoverReveal extends StatefulWidget {
  const HoverReveal({super.key, required this.shown, required this.child});
  final bool shown;
  final Widget child;

  @override
  State<HoverReveal> createState() => _HoverRevealState();
}

class _HoverRevealState extends State<HoverReveal> {
  bool _hovered = false, _focused = false;

  @override
  Widget build(BuildContext context) {
    if (!desktopLayout) return widget.child;
    final on = widget.shown || _hovered || _focused;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (f) => setState(() => _focused = f),
        child: AnimatedOpacity(
          opacity: on ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: widget.child,
        ),
      ),
    );
  }
}
