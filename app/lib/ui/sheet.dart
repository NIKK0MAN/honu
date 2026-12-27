// The right-hand side sheet (sort and filter, context menu, settings menus)
// and its rows. Sheet: 596 wide, inside the TV-safe area, 40 px corners,
// glass-strong with the one live blur on screen. B / Esc closes it and focus
// returns to the control that opened it (Flutter restores route focus).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart'
    show BoxHitTestResult, OverflowBoxFit, RenderProxyBox;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../phone/phone_ui.dart' show PhoneArtPage, phoneRowsSide;
import 'controls.dart';
import 'focusable.dart';
import 'icons.dart';
import 'layout.dart';
import 'marquee.dart';
import 'motion.dart';
import 'plastic.dart';
import 'pod.dart';
import 'sheet_input.dart';
import 'theme.dart';
import 'tokens.dart';
import 'tv_canvas.dart';

/// Where a sheet's content sits: the side panel beside a detail page's
/// art, the frosted glass sheet, or the compact right-click menu. Rows and
/// headers style themselves by it.
enum SheetSurface {
  panel,
  glass,
  compact,

  /// Rows grouped on a page in a filled box (Settings, Figma C11).
  group,
}

class _Surface extends InheritedWidget {
  const _Surface(this.surface, {required super.child});
  final SheetSurface surface;

  @override
  bool updateShouldNotify(_Surface old) => old.surface != surface;
}

/// The surface [context] is on (null: not in a sheet).
SheetSurface? sheetSurface(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<_Surface>()?.surface;

/// Puts [child] on [surface] (rows inside style themselves by it).
Widget onSurface(SheetSurface surface, Widget child) =>
    _Surface(surface, child: child);

/// A detail page with its art on the left: sheets opened from it are side
/// panels beside the art (Figma C01). [covered]: its own panel is open
/// already, so the page colour is in place and only the content fades in.
class PanelHost extends InheritedWidget {
  const PanelHost({
    super.key,
    required this.covered,
    required super.child,
    this.top,
    this.ground,
  });
  final bool covered;

  /// On a phone: the panel's colour, the page's own (null: the ground).
  final Color? ground;

  /// On a phone: where the art ends, the panel rising from the bottom up to
  /// it (null: beside the art, as on the TV and desktop).
  final double? top;

  static PanelHost? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PanelHost>();

  @override
  bool updateShouldNotify(PanelHost old) => false;
}

/// Opens [child] as a sheet: a side panel on a detail page, the frosted
/// glass sheet elsewhere, a compact menu at the pointer after a right-click.
/// The sheet keeps the opener's theme, since it lives on its own route.
/// The menu and the floating sheet are plastic in [tint] (the art's
/// colour), else the nav's.
Future<T?> showHonuSheet<T>(
  BuildContext context,
  Widget child, {
  bool glass = false,
  Color? tint,
}) {
  final navigator = Navigator.of(context);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  // Opened by a right-click: a compact menu at the pointer instead.
  if (menuAt case final at?) {
    final box = navigator.overlay!.context.findRenderObject()! as RenderBox;
    final local = box.globalToLocal(at);
    return navigator.push<T>(
      PageRouteBuilder<T>(
        opaque: false,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: const Color(0x00000000),
        transitionDuration: const Duration(milliseconds: 120),
        reverseTransitionDuration: const Duration(milliseconds: 100),
        pageBuilder: (context, _, _) => themes.wrap(
          _Surface(
            SheetSurface.compact,
            child: _MenuFrame(at: local, tint: tint, child: child),
          ),
        ),
        transitionsBuilder: (context, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }
  if (PanelHost.of(context) case final host? when !glass) {
    // An iPad's page beside its art: the panel is in the page's column.
    final left = PhoneArtPage.beside(context) ?? 0;
    return navigator.push<T>(
      PageRouteBuilder<T>(
        opaque: false,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: const Color(0x00000000),
        transitionDuration: SidePanel.duration(slide: !host.covered),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (context, anim, _) => themes.wrap(
          Padding(
            padding: EdgeInsets.only(left: left),
            child: PhoneArtPage.column(
              context,
              left,
              _Keys(
                child: SidePanel(
                  animation: anim,
                  slide: !host.covered,
                  top: host.top,
                  ground: host.ground,
                  onDismiss: () => Navigator.of(context).maybePop(),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
  return navigator.push<T>(
    PageRouteBuilder<T>(
      opaque: false,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: context.colors.overlayDim,
      transitionDuration: const Duration(milliseconds: 200),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (context, _, _) => themes.wrap(
        _Keys(
          child: _SheetFrame(tint: tint, child: child),
        ),
      ),
      transitionsBuilder: (context, anim, _, child) => SlideTransition(
        position: Tween(
          begin: const Offset(0.08, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: FadeTransition(opacity: anim, child: child),
      ),
    ),
  );
}

/// Esc closes; the sheet takes focus, on its first item (past the back
/// heading) once there is one: a sheet may still be loading. A transparent
/// surface gives the sheet's text its proper styles (without it Flutter
/// shows yellow "missing Material" underlines).
class _Keys extends StatefulWidget {
  const _Keys({required this.child});
  final Widget child;

  @override
  State<_Keys> createState() => _KeysState();
}

class _KeysState extends State<_Keys> {
  final _scope = FocusScopeNode();
  Timer? _try;

  @override
  void initState() {
    super.initState();
    // TV: no highlight would leave Up landing at the bottom. Desktop: a
    // field focused unasked would take typing (and select its text).
    if (!desktopLayout) _first(0);
  }

  /// Tries for a second or so; not once something in it has focus.
  void _first(int tries) => _try = Timer(const Duration(milliseconds: 100), () {
    if (!mounted) return;
    final now = FocusManager.instance.primaryFocus;
    if (now != _scope && _scope.hasFocus) return;
    final first = now == _scope ? firstItem(_scope) : null;
    if (first != null) {
      first.requestFocus();
    } else if (tries < 12) {
      _first(tries + 1);
    }
  });

  @override
  void dispose() {
    _try?.cancel();
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.of(context).maybePop(),
    },
    child: FocusScope(
      node: _scope,
      autofocus: true,
      child: QuickFade(
        child: Material(type: MaterialType.transparency, child: widget.child),
      ),
    ),
  );
}

/// The first item in [area] to focus: not the back heading above it.
FocusNode? firstItem(FocusNode area) =>
    area.traversalDescendants.where((n) => n is! _BackNode).firstOrNull;

class _BackNode extends FocusNode {}

/// A side panel's heading (Figma C01): the item's name over the level's
/// title, with the app's back chevron before the name. Arrow, name or title (a
/// click, or select on the TV, up from the first row) go back a level.
class PanelHeading extends StatefulWidget {
  const PanelHeading({
    super.key,
    required this.title,
    required this.onBack,
    this.eyebrow,
  });

  final String title;
  final String? eyebrow;
  final VoidCallback onBack;

  @override
  State<PanelHeading> createState() => _PanelHeadingState();
}

class _PanelHeadingState extends State<PanelHeading> {
  final _node = _BackNode();

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HonuFocusable(
      focusNode: _node,
      onSelect: widget.onBack,
      semanticLabel: 'Back',
      builder: (context, lit) {
        final tone = lit ? c.focusFill : c.textTertiary;
        // The chevron's stroke (not its icon box) lines up with the title
        // below: the icon sits ~9.6 px into its 28 px box. It leans back
        // when lit.
        final arrow = SizedBox(
          width: 22,
          height: 28,
          child: OverflowBox(
            alignment: Alignment.centerLeft,
            maxWidth: 28,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: lit ? -4 : 0),
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              builder: (context, lean, icon) => Transform.translate(
                offset: Offset(lean - 9.6, 0),
                child: icon,
              ),
              child: HonuIcon(HonuIcons.back, size: 28, color: tone),
            ),
          ),
        );
        final title = Text(
          widget.title,
          style: HonuText.heading.copyWith(
            color: lit ? c.focusFill : c.textPrimary,
          ),
        );
        final eyebrow = widget.eyebrow;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            if (eyebrow == null)
              Row(
                children: [
                  arrow,
                  Flexible(child: title),
                ],
              )
            else ...[
              Row(
                children: [
                  arrow,
                  Flexible(
                    child: Text(
                      HonuText.label(eyebrow),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HonuText.labelStyle.copyWith(color: tone),
                    ),
                  ),
                ],
              ),
              title,
            ],
          ],
        );
      },
    );
  }
}

/// The side panel (Figma C01): the page colour slides in from the right
/// edge to the art's edge, covering the details but not the art, then the
/// content fades in, rising a little. A click on the art closes it.
class SidePanel extends StatelessWidget {
  const SidePanel({
    super.key,
    required this.animation,
    required this.child,
    required this.onDismiss,
    this.slide = true,
    this.top,
    this.ground,
  });

  /// On a phone: its colour (null: the ground).
  final Color? ground;

  /// On a phone: up from the bottom to here (the art's edge), its content
  /// drawn at [phoneScale] of the TV's size.
  final double? top;

  /// The TV canvas's type at a phone's size (a 44 heading reads as 29).
  static const phoneScale = 0.65;

  /// 0 → 1 as it opens.
  final Animation<double> animation;

  /// The page colour slides in (false: it's there already, from a panel
  /// open underneath; only the content fades).
  final bool slide;

  final VoidCallback onDismiss;
  final Widget child;

  static Duration duration({bool slide = true}) =>
      Duration(milliseconds: slide ? 460 : 180);

  /// The panel's padding: the content column, with rows bleeding into the
  /// side padding by their own padding (Figma: 72 on the TV).
  static EdgeInsets padding(BuildContext context) => desktopLayout
      ? const EdgeInsets.fromLTRB(56, 80, 56, 48)
      : const EdgeInsets.fromLTRB(72, 96, 72, 48);

  @override
  Widget build(BuildContext context) {
    if (top case final top?) return _phone(context, top);
    final c = context.colors;
    final left = artSide(context);
    // Closing, it always slides away.
    final ground = CurvedAnimation(
      parent: animation,
      curve: slide
          ? const Interval(0, 0.6, curve: Curves.easeOutCubic)
          : const Threshold(0),
      reverseCurve: Curves.easeInCubic,
    );
    final content = CurvedAnimation(
      parent: animation,
      curve: Interval(slide ? 0.6 : 0, 1, curve: Curves.easeOut),
    );
    return Stack(
      children: [
        // The art stays; a click on it closes the panel.
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: left,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDismiss,
          ),
        ),
        Positioned(
          left: left,
          top: 0,
          bottom: 0,
          right: 0,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(1, 0),
              end: Offset.zero,
            ).animate(ground),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.ground,
                boxShadow: const [
                  BoxShadow(color: Color(0x40000000), blurRadius: 48),
                ],
              ),
              child: FadeTransition(
                opacity: content,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, 12 / 1080),
                    end: Offset.zero,
                  ).animate(content),
                  child: _Surface(
                    SheetSurface.panel,
                    child: KeyboardHost(
                      padding: padding(context),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

extension on SidePanel {
  /// The phone's panel: the page's ground from [top] down, sliding up (or
  /// there already over a panel underneath: only the content fades); the
  /// TV's content scaled to a phone, its rows to the margins.
  Widget _phone(BuildContext context, double top) {
    final c = context.colors;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final ground = CurvedAnimation(
      parent: animation,
      curve: slide
          ? const Interval(0, 0.6, curve: Curves.easeOutCubic)
          : const Threshold(0),
      reverseCurve: Curves.easeInCubic,
    );
    final content = CurvedAnimation(
      parent: animation,
      curve: Interval(slide ? 0.6 : 0, 1, curve: Curves.easeOut),
    );
    const k = SidePanel.phoneScale;
    // The phone's keyboard up: the panel slides to the top of the page,
    // over the art, and ends at the keyboard; back down as it goes.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final safeTop = MediaQuery.paddingOf(context).top;
    final colour = this.ground ?? c.ground;
    return Stack(
      children: [
        // The art stays; a tap on it closes the panel.
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: top,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDismiss,
          ),
        ),
        TweenAnimationBuilder<double>(
          tween: Tween(end: keyboard > 0 ? 0 : 1),
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          // 0: at the top of the page; 1: at the art's edge.
          builder: (context, at, panel) => Positioned(
            left: 0,
            right: 0,
            top: top * at,
            bottom: keyboard,
            // Under the clock while it's up there, in its colour.
            // (The same widgets throughout, so the form keeps its state.)
            child: ColoredBox(
              color: at < 1 ? colour : const Color(0x00000000),
              child: Padding(
                padding: EdgeInsets.only(top: safeTop * (1 - at)),
                child: panel,
              ),
            ),
          ),
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(ground),
            child: ColoredBox(
              color: colour,
              child: FadeTransition(
                opacity: content,
                child: LayoutBuilder(
                  builder: (context, box) {
                    // Laid out on a canvas 1/k as big, then scaled down.
                    final w = box.maxWidth / k, h = box.maxHeight / k;
                    final side = 24 + phoneRowsSide(context);
                    final pad = EdgeInsets.fromLTRB(
                      side / k,
                      28 / k,
                      side / k,
                      (16 + bottom) / k,
                    );
                    return ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        minWidth: w,
                        maxWidth: w,
                        minHeight: h,
                        maxHeight: h,
                        child: Transform.scale(
                          scale: k,
                          alignment: Alignment.topLeft,
                          child: MediaQuery.removePadding(
                            context: context,
                            removeBottom: true,
                            // A picker opened from here (Find subtitles'
                            // language) opens as a panel over this one.
                            child: PanelHost(
                              covered: true,
                              top: top,
                              child: _Surface(
                                SheetSurface.panel,
                                child: KeyboardHost(padding: pad, child: child),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The floating sheet (the TV's context menu): plastic as an opened pod,
/// top right, as tall as its content; beside the art's width on the TV,
/// 596 wide on desktop.
class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.child, this.tint});
  final Widget child;
  final Color? tint;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topRight,
    child: Padding(
      // As far from the edge as from the top and bottom.
      padding: const EdgeInsets.all(54),
      child: _PlasticCard(
        tint: tint,
        radius: HonuRadius.sheet,
        child: SizedBox(
          width: desktopLayout ? 596 : designWidth - artSide(context) - 54 * 2,
          child: _Surface(
            SheetSurface.glass,
            child: KeyboardHost(
              padding: const EdgeInsets.fromLTRB(48, 56, 48, 40),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
}

/// A menu's plastic: one soft layer in [tint] over a blur, its shadow
/// below.
class _PlasticCard extends StatelessWidget {
  const _PlasticCard({
    required this.tint,
    required this.radius,
    required this.child,
  });
  final Color? tint;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Denser than a pill: its text sits over whole posters.
    final base = plasticBase(context, tint);
    return DecoratedBox(
      // Pod shadow: 0, 26 offset, 50 blur (Figma soft pod).
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [
          BoxShadow(
            color: Color(0x52000000),
            offset: Offset(0, 26),
            blurRadius: 50,
          ),
        ],
      ),
      child: PlasticPill.soft(
        base: base.withValues(alpha: math.min(1, base.a + 0.3)),
        radius: radius,
        child: PlasticScope(child: child),
      ),
    );
  }
}

/// Anything filled on a panel or glass sheet (a row's highlight, a field, a
/// button across, chips): reaches [by] past the sheet's text on both sides. So every
/// fill shares one edge, and the text in them the headings'. Several side by
/// side go in one of these; those inside it then stay where they are.
class RowBleed extends StatelessWidget {
  const RowBleed({super.key, this.onPage = false, required this.child});

  /// Not on a sheet, but a page's own list (Settings').
  final bool onPage;
  final Widget child;

  static const by = 24.0;

  /// Whether [context] is inside one: a label there lines up with the text in
  /// the fill below it.
  static bool around(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_Bled>() != null;

  @override
  Widget build(BuildContext context) =>
      !around(context) &&
          (onPage ||
              sheetSurface(context) == SheetSurface.panel ||
              sheetSurface(context) == SheetSurface.glass)
      ? _Bled(child: _bleed())
      : child;

  Widget _bleed() => LayoutBuilder(
    builder: (context, box) => box.hasBoundedWidth
        ? OverflowBox(
            fit: OverflowBoxFit.deferToChild,
            minWidth: box.maxWidth + by * 2,
            maxWidth: box.maxWidth + by * 2,
            child: child,
          )
        : child,
  );
}

/// Round a sheet's content: what [RowBleed] draws outside it takes clicks and
/// taps too (Flutter looks for none outside the content's own box).
class RowReach extends SingleChildRenderObjectWidget {
  const RowReach({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRowReach();
}

class _RenderRowReach extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final x = position.dx;
    if (size.contains(position) ||
        x < -RowBleed.by ||
        x > size.width + RowBleed.by) {
      return super.hitTest(result, position: position);
    }
    // Beside it: as a tap on its edge.
    final edge = x < 0 ? 0.0 : size.width - 1;
    return result.addWithPaintOffset(
      offset: Offset(x - edge, 0),
      position: position,
      hitTest: (result, at) => super.hitTest(result, position: at),
    );
  }
}

class _Bled extends InheritedWidget {
  const _Bled({required super.child});

  @override
  bool updateShouldNotify(_Bled old) => false;
}

/// The corner of a focus fill on [surface]: a pill, but in a group's box.
double rowRadius(SheetSurface? surface) => switch (surface) {
  SheetSurface.group => 20,
  _ => HonuRadius.pill,
};

/// Whether this sheet content is in the compact right-click menu: menus
/// leave out their header there (Figma D02b).
bool isCompactSheet(BuildContext context) =>
    sheetSurface(context) == SheetSurface.compact;

/// The compact menu: a small glass card at the pointer, kept on screen.
class _MenuFrame extends StatelessWidget {
  const _MenuFrame({required this.at, required this.child, this.tint});
  final Offset at;
  final Widget child;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: FocusScope(
        autofocus: true,
        child: Material(
          type: MaterialType.transparency,
          child: CustomSingleChildLayout(
            delegate: _AtPointer(at),
            child: _PlasticCard(
              tint: tint,
              radius: 28,
              child: Container(
                width: 320,
                // No top padding: the rows' own spacing (8) gives it.
                padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
                child: SingleChildScrollView(child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AtPointer extends SingleChildLayoutDelegate {
  const _AtPointer(this.at);
  final Offset at;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().deflate(const EdgeInsets.all(16));

  @override
  Offset getPositionForChild(Size size, Size child) {
    // Below-right of the pointer; flipped where it would leave the screen.
    final x = at.dx + child.width + 16 > size.width
        ? at.dx - child.width
        : at.dx + 8;
    final y = at.dy + child.height + 16 > size.height
        ? at.dy - child.height
        : at.dy + 8;
    return Offset(
      x.clamp(16, size.width - child.width - 16),
      y.clamp(16, size.height - child.height - 16),
    );
  }

  @override
  bool shouldRelayout(_AtPointer old) => old.at != at;
}

/// Sheet title: a small label line above a heading.
class HonuSheetHeader extends StatelessWidget {
  const HonuSheetHeader({super.key, required this.title, this.eyebrow});
  final String title;
  final String? eyebrow;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final surface = sheetSurface(context);
    if (surface == SheetSurface.compact) return const SizedBox.shrink();
    if (surface == SheetSurface.panel) {
      return PanelHeading(
        eyebrow: eyebrow,
        title: title,
        onBack: () => Navigator.of(context).maybePop(),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        if (eyebrow != null)
          Text(
            HonuText.label(eyebrow!),
            style: HonuText.labelStyle.copyWith(color: c.textOnPlastic),
          ),
        Text(title, style: HonuText.heading.copyWith(color: c.textPrimary)),
      ],
    );
  }
}

/// A row in a sheet: optional icon, label, optional value on the right.
/// 500×64 pill; focused = solid focus fill.
class HonuSheetRow extends StatelessWidget {
  const HonuSheetRow({
    super.key,
    required this.label,
    required this.onSelect,
    this.icon,
    this.picture,
    this.value,
    this.autofocus = false,
    this.trailing,
    this.chosen,
    this.danger = false,
  });

  final String label;
  final VoidCallback onSelect;
  final HonuIcons? icon;

  /// Deletes something (in the error colour).
  final bool danger;

  /// On the right: a tick, a radio ([SheetRadio]).
  final Widget? trailing;

  /// A round picture before the label (a person's), instead of [icon].
  final Widget? picture;
  final String? value;
  final bool autofocus;

  /// Whether it's the one chosen, out loud (its tick or radio shows it).
  final bool? chosen;

  @override
  Widget build(BuildContext context) => _Row(
    height: 64,
    padding: 24,
    label: label,
    labelStyle: HonuText.button,
    leading: icon,
    picture: picture,
    value: value,
    onSelect: onSelect,
    autofocus: autofocus,
    raised: false,
    trailing: trailing,
    chosen: chosen,
    danger: danger,
  );
}

/// One of several: a ring at the row's end, sage and filled when chosen, so
/// the names never move to make room for a mark. Every menu and sheet uses
/// it, on every screen; [PickMark] where more than one can be.
class SheetRadio extends StatelessWidget {
  const SheetRadio(this.on, {super.key});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = OnFocusFill.of(context)
        ? c.focusOn
        : on
        ? c.accentSage
        : c.textOnPlastic;
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ink, width: 2),
      ),
      child: on
          ? Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(shape: BoxShape.circle, color: ink),
            )
          : null,
    );
  }
}

/// Any number of several (episodes to download, friends to invite): a disc
/// with a tick once it is picked, an empty ring before.
class PickMark extends StatelessWidget {
  const PickMark(this.on, {super.key, this.size = 26});
  final bool on;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lit = OnFocusFill.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: !on
            ? null
            : lit
            ? c.focusOn
            : c.focusFill,
        border: on
            ? null
            : Border.all(color: lit ? c.focusOn : c.textSecondary, width: 1.5),
      ),
      child: on
          ? HonuIcon(
              HonuIcons.check,
              size: size * 0.62,
              color: lit ? c.focusFill : c.focusOn,
            )
          : null,
    );
  }
}

/// A settings row: 76 tall on a control's plastic, label on
/// the left, value and chevron on the right.
class HonuSettingsRow extends StatelessWidget {
  const HonuSettingsRow({
    super.key,
    required this.label,
    required this.onSelect,
    this.value,
    this.trailing,
    this.on,
    this.autofocus = false,
  });

  /// The row is a switch, on or off: its [trailing] shows it.
  final bool? on;

  final String label;
  final VoidCallback onSelect;
  final String? value;

  /// Replaces the chevron (e.g. a [HonuToggle]).
  final Widget? trailing;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final grouped = sheetSurface(context) == SheetSurface.group;
    return _Row(
      height: grouped ? 72 : 76,
      padding: 24,
      label: label,
      labelStyle: HonuText.body,
      value: value,
      trailing: trailing ?? const HonuIcon(HonuIcons.chev, size: 18),
      onSelect: onSelect,
      autofocus: autofocus,
      on: on,
      // In a group, the group has the fill.
      raised: !grouped,
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.height,
    required this.padding,
    required this.label,
    required this.labelStyle,
    required this.onSelect,
    required this.autofocus,
    required this.raised,
    this.leading,
    this.picture,
    this.value,
    this.trailing,
    this.chosen,
    this.on,
    this.danger = false,
  });

  final bool danger;
  final bool? chosen, on;
  final double height;
  final double padding;
  final String label;
  final TextStyle labelStyle;
  final VoidCallback onSelect;
  final bool autofocus;

  /// On its own surface at rest (a setting), not bare (a menu's row).
  final bool raised;
  final HonuIcons? leading;
  final Widget? picture;
  final String? value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final surface = sheetSurface(context);
    final compact = surface == SheetSurface.compact;
    final value = compact ? null : this.value;
    final labelStyle = compact
        ? this.labelStyle.copyWith(fontSize: 20)
        : this.labelStyle;
    // The focus is a cream dome, as in a pod's menu.
    final plastic = surface != null && surface != SheetSurface.group;
    final row = HonuFocusable(
      onSelect: onSelect,
      autofocus: autofocus,
      selected: chosen,
      toggled: on,
      builder: (context, focused) {
        final content = Container(
          // On a phone, drawn smaller: 68 is a thumb's 44.
          height: compact ? 48 : math.max(height, phoneLayout ? 68 : 0),
          padding: EdgeInsets.symmetric(horizontal: compact ? 16 : padding),
          decoration: BoxDecoration(
            color: focused && !plastic && !raised ? c.focusFill : null,
            borderRadius: BorderRadius.circular(rowRadius(surface)),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(
              color: focused
                  ? c.focusOn
                  : danger
                  ? c.error
                  : c.textPrimary,
            ),
            child: OnFocusFill(
              active: focused,
              child: LayoutBuilder(
                builder: (context, box) => Row(
                  spacing: 14,
                  children: [
                    if (picture != null)
                      SizedBox.square(
                        dimension: compact ? 28 : 40,
                        child: ClipOval(child: picture),
                      )
                    else if (leading != null)
                      HonuIcon(leading!, size: compact ? 18 : 20),
                    // The name keeps its full width (only an extreme one is cut
                    // short, leaving the value some room); the value takes the
                    // rest, and a long one scrolls while the row is focused.
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth:
                            box.maxWidth -
                            (compact
                                ? 64
                                : value == null && trailing == null
                                ? 72
                                : 140),
                      ),
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle,
                      ),
                    ),
                    Expanded(
                      child: value == null
                          ? const SizedBox()
                          : HonuMarquee(
                              HonuText.label(value),
                              active: focused,
                              style: HonuText.labelStyle.copyWith(
                                color: focused ? c.focusOn : c.textOnPlastic,
                              ),
                            ),
                    ),
                    // The row says a switch's state itself.
                    if (trailing case final end?)
                      ExcludeSemantics(excluding: on != null, child: end),
                  ],
                ),
              ),
            ),
          ),
        );
        return raised
            ? PlasticControl(
                focused: focused,
                radius: rowRadius(surface),
                child: content,
              )
            : _Lit(on: plastic && focused, child: content);
      },
    );
    // The text lines up with the heading above it; the fill reaches out.
    return RowBleed(child: row);
  }
}

/// [child] on a cream plastic dome when [on] (a focused menu row).
class _Lit extends StatelessWidget {
  const _Lit({required this.on, required this.child});
  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: on ? PlasticFace.painter(context, radius: HonuRadius.pill) : null,
    child: child,
  );
}

/// A page's own side panel (its settings menu): [child] slides in when set
/// and out when null; a new level (a new key) fades in place.
class PagePanel extends StatefulWidget {
  const PagePanel({super.key, required this.child, required this.onDismiss});
  final Widget? child;
  final VoidCallback onDismiss;

  @override
  State<PagePanel> createState() => _PagePanelState();
}

class _PagePanelState extends State<PagePanel>
    with SingleTickerProviderStateMixin {
  late final _open = AnimationController(
    vsync: this,
    duration: SidePanel.duration(),
    reverseDuration: const Duration(milliseconds: 200),
    value: widget.child == null ? 0 : 1,
  );
  Widget? _shown;

  @override
  void initState() {
    super.initState();
    _shown = widget.child;
    _open.addStatusListener((s) {
      if (s == AnimationStatus.dismissed && mounted) {
        setState(() => _shown = null);
      }
    });
  }

  @override
  void didUpdateWidget(PagePanel old) {
    super.didUpdateWidget(old);
    if (widget.child != null) {
      _shown = widget.child;
      if (old.child == null) _open.forward();
    } else if (old.child != null) {
      _open.reverse();
    }
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    if (shown == null) return const SizedBox.shrink();
    return SidePanel(
      animation: _open,
      onDismiss: widget.onDismiss,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topLeft,
          children: [...previous, ?current],
        ),
        child: shown,
      ),
    );
  }
}
