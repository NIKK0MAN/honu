// One focus behaviour for every Honu component: controller/keyboard focus,
// A / Enter / Space to select, and mouse hover counts as focus (desktop).
import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'focus_section.dart';
import 'theme.dart';

/// Whether a mouse (or trackpad) is what's being used. Hover highlights show
/// only then: with a controller or keyboard, a pointer resting on the screen
/// (the Steam Deck always has one) would light up whatever slides under it.
/// A press turns this off; moving the pointer turns it on.
final pointerInUse = ValueNotifier<bool>(false);

/// Whether a finger is what's being used. A button then lights only while
/// it's pressed: focus still moves, but unseen, so nothing stays lit.
/// A key, a controller or the mouse turns this off.
final touchInUse = ValueNotifier<bool>(false);

/// Where the pointer right-clicked, while that click opens a menu: the
/// menu then opens there, compact (Figma D02b), instead of as the sheet.
Offset? menuAt;

/// [child] taking taps [reach] past its edges, nothing drawn or moved: a
/// finger needs 44 points, however small the button looks. Only as far as
/// what it's in reaches.
class TouchArea extends SingleChildRenderObjectWidget {
  const TouchArea({super.key, required this.reach, required super.child});
  final EdgeInsets reach;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTouchArea(reach);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderTouchArea).reach = reach;
}

class _RenderTouchArea extends RenderProxyBox {
  _RenderTouchArea(this.reach);
  EdgeInsets reach;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.contains(position)) {
      return super.hitTest(result, position: position);
    }
    if (!reach.inflateRect(Offset.zero & size).contains(position)) return false;
    // Beside it: as a tap on its middle.
    final middle = size.center(Offset.zero);
    return result.addWithRawTransform(
      transform: MatrixUtils.forceToPoint(middle),
      position: middle,
      hitTest: (result, at) => child?.hitTest(result, position: at) ?? false,
    );
  }
}

/// A bar's place in words ([at]), and what one step either way makes it.
typedef SpokenSlider = ({
  String at,
  String up,
  String down,
  VoidCallback more,
  VoidCallback less,
});

class HonuFocusable extends StatefulWidget {
  const HonuFocusable({
    super.key,
    required this.builder,
    this.onSelect,
    this.autofocus = false,
    this.focusNode,
    this.semanticLabel,
    this.labelled = true,
    this.selected,
    this.toggled,
    this.value,
    this.slider,
    this.tap = true,
    this.reveal = true,
    this.onFocusChange,
  });

  /// Builds the component for its current focus state.
  final Widget Function(BuildContext context, bool focused) builder;
  final VoidCallback? onSelect;
  final bool autofocus;
  final FocusNode? focusNode;

  /// Spoken name: read in place of what's drawn
  /// inside, so it says all of that which matters.
  final String? semanticLabel;

  /// False: what's inside is read too (a card with buttons of its own).
  final bool labelled;

  /// The one you're on, of several; or a switch, on or off. Null: neither.
  final bool? selected, toggled;

  /// Spoken after the name: what a field holds.
  final String? value;

  /// Off: a click is someone else's (stars, picked by where they're hit).
  final bool tap;

  /// A bar left and right move along: where it is, said out loud.
  final SpokenSlider? slider;

  /// Scroll its list to show it when focused (off: the list does that).
  final bool reveal;

  final ValueChanged<bool>? onFocusChange;

  @override
  State<HonuFocusable> createState() => _HonuFocusableState();
}

class _HonuFocusableState extends State<HonuFocusable> {
  // The highlight follows the node itself, not focus-change callbacks: when
  // a list swaps its rows, a node can pass between widgets and a callback
  // can be missed, which left a "ghost" highlight on a row.
  FocusNode? _own;
  FocusNode get _node => widget.focusNode ?? (_own ??= FocusNode());
  bool get _focused => _node.hasPrimaryFocus;
  late bool _shown = _focused;
  bool _hovered = false, _pressed = false;
  Timer? _release;

  /// Under a finger. A quick tap stays lit long enough to be seen.
  void _press(bool down) {
    if (!touchInUse.value) return;
    _release?.cancel();
    if (down) {
      setState(() => _pressed = true);
    } else {
      _release = Timer(
        const Duration(milliseconds: 120),
        () => setState(() => _pressed = false),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    pointerInUse.addListener(_pointer);
    touchInUse.addListener(_pointer);
    _node.addListener(_nodeChanged);
  }

  @override
  void dispose() {
    _release?.cancel();
    pointerInUse.removeListener(_pointer);
    touchInUse.removeListener(_pointer);
    _node.removeListener(_nodeChanged);
    _own?.dispose();
    super.dispose();
  }

  void _nodeChanged() {
    if (mounted && _focused != _shown) setState(() => _shown = _focused);
  }

  void _pointer() {
    if ((_hovered || _focused) && mounted) setState(() {});
  }

  @override
  void didUpdateWidget(HonuFocusable old) {
    super.didUpdateWidget(old);
    // Handed another node: follow that one instead.
    if (old.focusNode != widget.focusNode) {
      (old.focusNode ?? _own)?.removeListener(_nodeChanged);
      _node.addListener(_nodeChanged);
      _shown = _focused;
    }
  }

  @override
  Widget build(BuildContext context) {
    // With the mouse, what's under the pointer lights up and the focus
    // highlight fades; keys or a controller bring it back.
    final active = touchInUse.value
        ? _pressed
        : pointerInUse.value
        ? _hovered
        : _focused;
    final slider = widget.slider;
    final press = widget.tap && widget.onSelect != null;
    return Semantics(
      container: true,
      button: widget.onSelect != null && slider == null,
      slider: slider != null,
      label: widget.semanticLabel,
      selected: widget.selected,
      toggled: widget.toggled,
      // iOS dims a switch that doesn't say it's on offer.
      enabled: widget.toggled == null ? null : widget.onSelect != null,
      value: slider?.at ?? widget.value,
      increasedValue: slider?.up,
      decreasedValue: slider?.down,
      onIncrease: slider?.more,
      onDecrease: slider?.less,
      focused: _focused,
      child: FocusableActionDetector(
        autofocus: widget.autofocus,
        focusNode: _node,
        enabled: widget.onSelect != null,
        onFocusChange: (v) {
          setState(() => _shown = v);
          widget.onFocusChange?.call(v);
          // Bring the focused item into view in its own scrolling list (a
          // row, a sheet). Only the nearest one: a page that holds several
          // rows decides for itself where a row sits (Home puts it at the
          // top). Wait a frame: autofocus fires before the first layout.
          if (v && widget.reveal) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              // Not if focus already moved on (a row redirecting it to the
              // item remembered there): that would scroll the row wrongly.
              if (!mounted || !_focused) return;
              final object = context.findRenderObject();
              if (object == null || !object.attached) return;
              final scrollable = Scrollable.maybeOf(context);
              if (scrollable == null ||
                  FocusSection.manages(context, scrollable)) {
                return;
              }
              final p = scrollable.position;
              if (p.axis == Axis.horizontal) {
                p.ensureVisible(
                  object,
                  alignment: 0.5,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                );
                return;
              }
              // Down a page or list: scroll only when the item would be cut
              // off (a page keeps its heading until it has to scroll), and
              // all the way back up once the item fits with the top showing.
              final viewport = RenderAbstractViewport.of(object);
              final topAt = viewport.getOffsetToReveal(object, 0).offset;
              final bottomAt = viewport.getOffsetToReveal(object, 1).offset;
              final page = p.viewportDimension > 1000;
              final head = page ? 180.0 : 64.0, foot = page ? 40.0 : 64.0;
              double? to;
              if (bottomAt + foot <= p.minScrollExtent) {
                to = p.minScrollExtent;
              } else if (p.pixels > topAt - head) {
                to = topAt - head;
              } else if (p.pixels < bottomAt + foot) {
                to = bottomAt + foot;
              }
              if (to == null || to == p.pixels) return;
              p.animateTo(
                to.clamp(p.minScrollExtent, p.maxScrollExtent),
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
              );
            });
          }
        },
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        mouseCursor: widget.onSelect != null
            ? SystemMouseCursors.click
            : MouseCursor.defer,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onSelect?.call(),
          ),
        },
        child: GestureDetector(
          onTap: press ? widget.onSelect : null,
          onTapDown: !press ? null : (_) => _press(true),
          onTapUp: !press ? null : (_) => _press(false),
          onTapCancel: !press ? null : () => _press(false),
          // Right-click: the same menu as X / M, at the pointer.
          // Focus stays put: moving it would scroll the page to the item.
          onSecondaryTapUp: (d) {
            menuAt = d.globalPosition;
            try {
              Actions.maybeInvoke(context, const MenuIntent());
            } finally {
              menuAt = null;
            }
          },
          child: ExcludeSemantics(
            excluding: widget.semanticLabel != null && widget.labelled,
            child: widget.builder(context, active),
          ),
        ),
      ),
    );
  }
}

/// The controller focus ring used where a fill swap would hide the state
/// (selected chips, segments, toggles): 3 px in the focus colour. Use it as a
/// `foregroundDecoration` so it is drawn on top and never changes layout.
BoxDecoration? focusRing(BuildContext context, bool focused) => focused
    ? BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: context.colors.focusFill, width: 3),
      )
    : null;

/// Marks content that sits on the solid focus fill (a focused row or pill),
/// so nested controls switch to their "on focus" colours, like icons do via
/// Figma's Content "On focus" mode.
class OnFocusFill extends InheritedWidget {
  const OnFocusFill({super.key, required this.active, required super.child});

  final bool active;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OnFocusFill>()?.active ??
      false;

  @override
  bool updateShouldNotify(OnFocusFill old) => old.active != active;
}

/// App-wide focus movement. Flutter's default remembers recent moves (going
/// back the way you came jumps to where you were, skipping what's between)
/// and scrolls every list on each move. Honu's rows and pages place
/// themselves (HonuFocusable, FocusSection), so this keeps neither: each
/// press simply goes to the nearest item in that direction.
class HonuTraversalPolicy extends ReadingOrderTraversalPolicy {
  HonuTraversalPolicy()
    : super(
        requestFocusCallback: (
          node, {
          alignment,
          alignmentPolicy,
          curve,
          duration,
        }) => node.requestFocus(),
      );

  @override
  bool inDirection(FocusNode currentNode, TraversalDirection direction) {
    final scope = currentNode.nearestScope;
    if (scope != null) invalidateScopeData(scope);
    return super.inDirection(currentNode, direction);
  }
}

/// Bumpers (or Page Up / Page Down): the previous or next tab of whatever
/// tab bar the focused screen part belongs to: the nav bar on Home, the
/// season tabs while in Episodes. [step] is -1 or 1.
class TabIntent extends Intent {
  const TabIntent(this.step);
  final int step;
}

/// Handles [TabIntent] for everything inside [child].
class TabSwitcher extends StatelessWidget {
  const TabSwitcher({super.key, required this.onStep, required this.child});
  final ValueChanged<int> onStep;
  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      TabIntent: CallbackAction<TabIntent>(onInvoke: (i) => onStep(i.step)),
    },
    child: child,
  );
}

/// X on the controller (or M / the menu key on a keyboard): more options
/// for the focused item, e.g. a song's Play next / Add to queue.
class MenuIntent extends Intent {
  const MenuIntent();
}

/// / on a keyboard: go to Search.
class SearchIntent extends Intent {
  const SearchIntent();
}

/// Triangle / Y (or P on a keyboard): jump focus to the pod (the page's
/// own, else the mini player) and back.
class PodIntent extends Intent {
  const PodIntent();
}

/// Back on a controller where Back means "close this", not "leave the
/// page": the mini player (back to the page) and an open review card.
class LeavePodIntent extends Intent {
  const LeavePodIntent();
}
