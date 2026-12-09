// Controls from the Figma "Controls" section: Button, Icon button, Chip,
// Segmented control and Toggle. Sizes and paddings match the components.
// Glass fills are drawn without live blur: the PRD limits live blur to one
// layer on screen for the Vega 11 GPU.
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'focusable.dart';
import 'layout.dart';
import 'glass.dart';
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
    return HonuFocusable(
      onSelect: onPressed,
      autofocus: autofocus,
      focusNode: focusNode,
      builder: (context, focused) => _Pill(
        focused: focused || lit,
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

  /// The art behind's colour, on a page with art (see [HonuGlass]); null:
  /// frosted.
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HonuFocusable(
      onSelect: onPressed,
      autofocus: autofocus,
      focusNode: focusNode,
      semanticLabel: semanticLabel,
      // Plastic like the pod (Figma "Soft · Back buttons"): a body taking
      // the art's colour, its collar, and a dome face, cream when focused.
      builder: (context, focused) {
        final d = diameter ?? controlHeight;
        final face = d * 48 / 64;
        return ClipOval(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(
              sigmaX: HonuEffects.glassSigma,
              sigmaY: HonuEffects.glassSigma,
            ),
            child: PlasticDisc(
              diameter: d,
              base: plasticBase(context, tint),
              child: Center(
                child: PlasticFace(
                  focused: focused,
                  child: SizedBox.square(
                    dimension: face,
                    child: Center(
                      child: HonuIcon(
                        icon,
                        size: diameter == null ? 22 * podScale : 26,
                        color: focused ? c.focusOn : c.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Filter chip. Selected: solid focus fill. Focus shows as a ring so a
/// focused-but-unselected chip still reads as unselected.
class HonuChip extends StatelessWidget {
  const HonuChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.icon,
    this.focusNode,
  });

  final String label;
  final bool selected;
  final VoidCallback? onPressed;
  final HonuIcons? icon;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    // On the page (Explore, Sort): dark plastic like the nav, a cream dome
    // when focused, a raised one when chosen. Sheets keep their rows' look.
    if (sheetSurface(context) == null) return _plastic(context);
    return HonuFocusable(
      onSelect: onPressed,
      focusNode: focusNode,
      builder: (context, focused) => _Pill(
        focused: selected,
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
              color: selected || focused ? null : context.colors.textSecondary,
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
  // A back button stretched to a pill: the plastic, then a dome face (cream
  // focused, a cream rim chosen) with the icon and label.
  Widget _plastic(BuildContext context) {
    final c = context.colors;
    return HonuFocusable(
      onSelect: onPressed,
      focusNode: focusNode,
      builder: (context, focused) {
        final ink = focused ? c.focusOn : c.textPrimary;
        return PlasticPill(
          base: c.surfaceFloat,
          blur: false,
          child: Padding(
            padding: EdgeInsets.all(_controlInset),
            child: PlasticFace(
              focused: focused,
              chosen: selected,
              radius: HonuRadius.pill,
              child: SizedBox(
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
              ),
            ),
          ),
        );
      },
    );
  }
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
    // Too many segments for the space (a show with many seasons): they
    // scroll sideways inside the pill, following focus. A slim nav bar
    // (Figma "Soft · Page controls"), a back button tall: the chosen
    // segment rimmed in cream, the focused one cream. No blur: it sits on
    // the plain page.
    return PlasticPill(
      base: plasticBase(context, tint),
      blur: false,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.all(_controlInset),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            for (final (i, e) in options.entries.indexed)
              HonuFocusable(
                focusNode: focusNodes?.elementAtOrNull(i),
                onSelect: () => onChanged(e.key),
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
                            : c.textSecondary,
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
        ),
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
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 72,
          height: 40,
          padding: const EdgeInsets.all(4),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(
            color: track,
            borderRadius: BorderRadius.circular(HonuRadius.pill),
          ),
          foregroundDecoration: focusRing(context, focused),
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(shape: BoxShape.circle, color: knob),
          ),
        );
      },
    );
  }
}

/// Shared pill: glass + hairline by default, focus fill when [focused].
class _Pill extends StatelessWidget {
  const _Pill({
    required this.focused,
    required this.padding,
    required this.children,
    this.ring = false,
    this.gap = 12,
    this.muted = false,
    this.stretch = false,
  });

  final bool stretch;
  final bool focused;
  final bool ring;

  /// Grey text (an unchosen chip); focused or filled, it's full.
  final bool muted;
  final EdgeInsets padding;
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Pills are for the page; on a sheet, its corners (square on a panel).
    final corner = rowRadius(sheetSurface(context));
    final label = DefaultTextStyle.merge(
      style: TextStyle(
        color: focused
            ? c.focusOn
            : muted && !ring
            ? c.textSecondary
            : c.textPrimary,
      ),
      child: Row(
        mainAxisSize: stretch ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: gap,
        children: children,
      ),
    );
    // On a pod (or a plastic page): a plastic face like its round buttons.
    if (isInPod(context) || PlasticScope.on(context)) {
      return PlasticFace(
        focused: focused,
        radius: corner,
        child: Padding(padding: padding, child: label),
      );
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      padding: padding,
      decoration: BoxDecoration(
        // Floating glass, frosted (no blur: these sit on the page or the
        // hero, where the tint alone reads).
        color: focused ? c.focusFill : c.surfaceFloat,
        borderRadius: BorderRadius.circular(corner),
        // Same 1 px border in every state, so nothing moves on focus.
        border: Border.all(color: focused ? c.focusFill : c.borderHairline),
      ),
      foregroundDecoration: ring
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(corner),
              border: Border.all(color: c.focusFill, width: 3),
            )
          : null,
      child: label,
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
