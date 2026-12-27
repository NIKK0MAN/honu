// Typing on a sheet (Figma C02–C06). On the TV a field is a box you select:
// the on-screen keyboard slides up from the bottom of the sheet, over a
// blur of what's behind it, as low as it goes so the most shows above it.
// The sheet still scrolls to everything. Done or Back puts it away (Back
// then closes the sheet). On desktop the fields are typed into directly.
import 'controls.dart';

import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'field.dart';
import 'focusable.dart';
import 'icons.dart';
import 'layout.dart';
import 'nav.dart';
import 'sheet.dart' show RowBleed, RowReach, SheetSurface, sheetSurface;
import 'theme.dart';
import 'tokens.dart';

/// The sheet's keyboard: which field it types into, if any.
class SheetKeyboard extends ChangeNotifier {
  TextEditingController? target;
  FocusNode? _field;
  int? _max;
  ValueChanged<String>? _onDone;

  bool get open => target != null;

  static SheetKeyboard? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Scope>()?.notifier;

  void show(
    TextEditingController text,
    FocusNode field, {
    int? max,
    ValueChanged<String>? onDone,
  }) {
    target = text;
    _field = field;
    _max = max;
    _onDone = onDone;
    notifyListeners();
  }

  /// Puts it away; focus goes back to the field.
  void hide({bool done = false}) {
    final text = target, field = _field, onDone = _onDone;
    if (text == null) return;
    target = null;
    _field = null;
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (field?.context != null) field!.requestFocus();
    });
    if (done) onDone?.call(text.text);
  }

  void _type(String k) {
    final t = target;
    if (t == null || (_max != null && t.text.length >= _max!)) return;
    _set(t.text + k);
  }

  void _delete() {
    final t = target;
    if (t == null || t.text.isEmpty) return;
    _set(t.text.substring(0, t.text.length - 1));
  }

  void _set(String s) => target?.value = TextEditingValue(
    text: s,
    selection: TextSelection.collapsed(offset: s.length),
  );
}

class _Scope extends InheritedNotifier<SheetKeyboard> {
  const _Scope({required super.notifier, required super.child});
}

/// A sheet's scrolling content with its keyboard: the frames use it.
class KeyboardHost extends StatefulWidget {
  const KeyboardHost({super.key, required this.padding, required this.child});
  final EdgeInsets padding;
  final Widget child;

  @override
  State<KeyboardHost> createState() => _KeyboardHostState();
}

class _KeyboardHostState extends State<KeyboardHost> {
  final _keyboard = SheetKeyboard();
  final _scroll = ScrollController();
  final _sheet = GlobalKey();
  final _keys = FocusNode(skipTraversal: true, canRequestFocus: false);
  double _height = 0;

  @override
  void initState() {
    super.initState();
    _keyboard.addListener(_changed);
  }

  void _changed() {
    setState(() {});
    if (!_keyboard.open) return;
    // Room for it under the content, then the field into view above it;
    // focus onto the keys (the field holds it, so autofocus can't).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_keys.hasFocus) {
        _keys.traversalDescendants.firstOrNull?.requestFocus();
      }
      final h = _sheet.currentContext?.size?.height ?? 0;
      if (mounted && h != _height) setState(() => _height = h);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final field = _keyboard._field?.context;
        if (mounted && field != null && field.mounted) {
          Scrollable.ensureVisible(
            field,
            alignment: 0.1,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          );
        }
      });
    });
  }

  @override
  void dispose() {
    _keyboard.dispose();
    _scroll.dispose();
    _keys.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final open = _keyboard.open;
    return PopScope(
      canPop: !open,
      // Back with the keyboard up puts it away; the sheet stays.
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _keyboard.hide();
      },
      child: _Scope(
        notifier: _keyboard,
        child: Stack(
          children: [
            // Not positioned: a glass sheet hugs its content.
            FadeEnd(
              // A page's panel runs to the screen's edge; a floating one ends
              // inside it, and cut its last row in half.
              on: sheetSurface(context) == SheetSurface.glass,
              child: SingleChildScrollView(
                controller: _scroll,
                padding: widget.padding.copyWith(
                  bottom: widget.padding.bottom + (open ? _height : 0),
                ),
                // While the keyboard is up, focus stays on its keys.
                child: ExcludeFocus(
                  excluding: open,
                  child: RowReach(child: RowStart(child: widget.child)),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => SlideTransition(
                  position: Tween(
                    begin: const Offset(0, 1),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
                child: open
                    ? ClipRect(
                        key: _sheet,
                        child: BackdropFilter(
                          filter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                          child: Container(
                            width: double.infinity,
                            color: c.ground.withValues(alpha: 0.72),
                            // The keyboard's slab brings its own 24.
                            padding: const EdgeInsets.fromLTRB(0, 8, 0, 20),
                            alignment: Alignment.center,
                            child: Focus(
                              focusNode: _keys,
                              child: HonuKeyboard(
                                symbols: true,
                                autofocus: true,
                                onKey: _keyboard._type,
                                onDelete: _keyboard._delete,
                                onClear: () => _keyboard._set(''),
                                action: 'Done',
                                onAction: () => _keyboard.hide(done: true),
                              ),
                            ),
                          ),
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A text field on a sheet: one line, or a box of [lines] that scrolls.
/// TV: selecting it brings up the sheet's keyboard. [onDone]: the keyboard's
/// Done (or Return on desktop).
class SheetField extends StatefulWidget {
  const SheetField({
    super.key,
    required this.label,
    required this.controller,
    this.lines = 1,
    this.max,
    this.onDone,
    this.focusNode,
    this.width = double.infinity,
  });

  /// Its spoken name, and shown while it's empty.
  final String label;
  final TextEditingController controller;
  final int lines;

  /// At most this many characters (counted under a box).
  final int? max;
  final ValueChanged<String>? onDone;
  final FocusNode? focusNode;
  final double width;

  @override
  State<SheetField> createState() => _SheetFieldState();
}

class _SheetFieldState extends State<SheetField> {
  FocusNode? _own;
  FocusNode get _node => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  double get _height => widget.lines == 1 ? 72 : 32.0 * widget.lines + 72;

  @override
  Widget build(BuildContext context) {
    final keyboard = desktopLayout ? null : SheetKeyboard.of(context);
    final field = keyboard == null
        ? _typed(context)
        : _onScreen(context, keyboard);
    return widget.width == double.infinity ? RowBleed(child: field) : field;
  }

  Widget _frame(
    BuildContext context, {
    required bool lit,
    required bool focused,
    required Widget child,
  }) {
    final c = context.colors;
    final multi = widget.lines > 1;
    final corner = multi ? HonuRadius.card : HonuRadius.pill;
    return Container(
      width: widget.width,
      height: _height,
      // The one being typed into: outlined. Always a decoration: adding one
      // would rebuild the field and drop what's being typed.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(corner),
        border: lit ? Border.all(color: c.textPrimary, width: 2) : null,
      ),
      child: PlasticControl(
        focused: focused,
        radius: corner,
        child: Container(
          padding: EdgeInsets.fromLTRB(24, multi ? 18 : 0, 24, multi ? 14 : 0),
          alignment: multi ? Alignment.topLeft : Alignment.centerLeft,
          child: child,
        ),
      ),
    );
  }

  Widget _count(BuildContext context, Color colour) =>
      widget.max == null || widget.lines == 1
      ? const SizedBox.shrink()
      : Text(
          HonuText.label('${widget.controller.text.length} / ${widget.max}'),
          style: HonuText.labelStyle.copyWith(color: colour),
        );

  /// TV: a box to select; the keyboard types into it.
  Widget _onScreen(BuildContext context, SheetKeyboard keyboard) {
    final c = context.colors;
    final multi = widget.lines > 1;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => HonuFocusable(
        focusNode: _node,
        semanticLabel: widget.label,
        value: widget.controller.text,
        onSelect: () => keyboard.show(
          widget.controller,
          _node,
          max: widget.max,
          onDone: widget.onDone,
        ),
        builder: (context, focused) => ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final active = keyboard.target == widget.controller;
            final ink = focused ? c.focusOn : c.textPrimary;
            final text = widget.controller.text;
            final style = (multi ? HonuText.body : HonuText.button).copyWith(
              color: text.isEmpty
                  ? (focused ? c.focusOn : c.textOnPlastic)
                  : ink,
            );
            final words = Text.rich(
              TextSpan(
                text: text.isEmpty && !active ? widget.label : text,
                children: [
                  if (active)
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Container(
                        margin: const EdgeInsets.only(left: 2),
                        width: 2,
                        height: 26,
                        color: c.accentSage,
                      ),
                    ),
                ],
              ),
              maxLines: multi ? null : 1,
              overflow: multi ? null : TextOverflow.ellipsis,
              style: style,
            );
            return _frame(
              context,
              lit: active,
              focused: focused,
              child: multi
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // From the top; the end shows while typing (once long).
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, box) => SingleChildScrollView(
                              reverse: true,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: box.maxHeight,
                                ),
                                child: Align(
                                  alignment: Alignment.topLeft,
                                  child: words,
                                ),
                              ),
                            ),
                          ),
                        ),
                        _count(context, focused ? c.focusOn : c.textOnPlastic),
                      ],
                    )
                  : words,
            );
          },
        ),
      ),
    );
  }

  /// Desktop: typed into directly.
  Widget _typed(BuildContext context) {
    final c = context.colors;
    final multi = widget.lines > 1;
    return Shortcuts(
      shortcuts: typingShortcuts,
      child: ListenableBuilder(
        listenable: Listenable.merge([_node, widget.controller]),
        builder: (context, _) => GestureDetector(
          onTap: _node.requestFocus,
          child: MouseRegion(
            cursor: SystemMouseCursors.text,
            child: _frame(
              context,
              lit: _node.hasFocus,
              focused: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: multi ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  Flexible(
                    fit: multi ? FlexFit.tight : FlexFit.loose,
                    child: Stack(
                      children: [
                        if (widget.controller.text.isEmpty)
                          Text(
                            widget.label,
                            style: (multi ? HonuText.body : HonuText.button)
                                .copyWith(color: c.textOnPlastic),
                          ),
                        Semantics(
                          label: widget.label,
                          textField: true,
                          child: EditableText(
                            controller: widget.controller,
                            focusNode: _node,
                            style: (multi ? HonuText.body : HonuText.button)
                                .copyWith(color: c.textPrimary),
                            cursorColor: c.textPrimary,
                            backgroundCursorColor: c.textTertiary,
                            selectionColor: c.accentSage.withValues(alpha: 0.4),
                            maxLines: multi ? null : 1,
                            inputFormatters: [
                              if (widget.max case final m?)
                                LengthLimitingTextInputFormatter(m),
                            ],
                            textInputAction: TextInputAction.done,
                            onSubmitted: widget.onDone,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_node.hasFocus) _count(context, c.textOnPlastic),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A field that picks from a list (Rating): its value and a chevron.
class SheetPicker extends StatelessWidget {
  const SheetPicker({
    super.key,
    required this.label,
    required this.value,
    required this.onSelect,
  });

  final String label;
  final String value;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HonuFocusable(
      onSelect: onSelect,
      semanticLabel: '$label, $value',
      builder: (context, focused) {
        final ink = focused ? c.focusOn : c.textPrimary;
        return PlasticControl(
          focused: focused,
          radius: HonuRadius.pill,
          child: Container(
            height: 72,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HonuText.button.copyWith(color: ink),
                  ),
                ),
                HonuIcon(HonuIcons.chev, size: 18, color: ink),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A small label over a field.
class SheetLabel extends StatelessWidget {
  const SheetLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: RowBleed.around(context) ? RowBleed.by : 0,
      bottom: 10,
    ),
    child: Text(
      HonuText.label(text),
      style: HonuText.labelStyle.copyWith(color: context.colors.textOnPlastic),
    ),
  );
}

/// Up and down on a sheet go to the start of the next row (a row of fields
/// starts at its first, not whichever sits under the one you left).
class RowStart extends StatefulWidget {
  const RowStart({super.key, required this.child});
  final Widget child;

  /// Inside [child] (a grid of pictures) up and down keep their column.
  static Widget keepColumn(Widget child) => Actions(
    actions: {
      DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
        onInvoke: (d) =>
            FocusManager.instance.primaryFocus?.focusInDirection(d.direction),
      ),
    },
    child: child,
  );

  @override
  State<RowStart> createState() => _RowStartState();
}

class _RowStartState extends State<RowStart> {
  final _area = FocusNode(skipTraversal: true, canRequestFocus: false);

  @override
  void dispose() {
    _area.dispose();
    super.dispose();
  }

  void _move(TraversalDirection d) {
    final now = FocusManager.instance.primaryFocus;
    if (now == null) return;
    final vertical = d == TraversalDirection.up || d == TraversalDirection.down;
    if (vertical) {
      final from = now.rect, down = d == TraversalDirection.down;
      final ahead = [
        for (final n in _area.traversalDescendants)
          if (n != now &&
              (down
                  ? n.rect.top >= from.bottom - 1
                  : n.rect.bottom <= from.top + 1))
            n,
      ];
      if (ahead.isNotEmpty) {
        // The nearest row, then its first item.
        final near = ahead
            .reduce(
              (a, b) =>
                  (down
                      ? a.rect.top <= b.rect.top
                      : a.rect.bottom >= b.rect.bottom)
                  ? a
                  : b,
            )
            .rect;
        ahead
            .where((n) => n.rect.top < near.bottom && n.rect.bottom > near.top)
            .reduce((a, b) => a.rect.left <= b.rect.left ? a : b)
            .requestFocus();
        return;
      }
    }
    now.focusInDirection(d);
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _area,
    child: Actions(
      actions: {
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (i) => _move(i.direction),
        ),
      },
      child: widget.child,
    ),
  );
}

/// Fades [child]'s last rows out while there's more below them.
class FadeEnd extends StatefulWidget {
  const FadeEnd({super.key, required this.child, this.on = true});
  final bool on;
  final Widget child;

  @override
  State<FadeEnd> createState() => _FadeEndState();
}

class _FadeEndState extends State<FadeEnd> {
  static const _height = 56.0;
  bool _more = false;

  bool _moved(ScrollMetrics m) {
    final more = m.axis == Axis.vertical ? m.extentAfter > 1 : _more;
    if (more != _more) setState(() => _more = more);
    return false;
  }

  @override
  Widget build(BuildContext context) => !widget.on
      ? widget.child
      : NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => _moved(n.metrics),
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (n) => _moved(n.metrics),
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (box) =>
                  LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      const Color(0xFF000000),
                      Color(_more ? 0x00000000 : 0xFF000000),
                    ],
                  ).createShader(
                    Rect.fromLTWH(0, box.height - _height, box.width, _height),
                  ),
              child: widget.child,
            ),
          ),
        );
}
