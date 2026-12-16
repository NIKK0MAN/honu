// Top navigation bar, avatars and the on-screen keyboard.

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'field.dart';
import 'focusable.dart';
import 'icons.dart';
import 'plastic.dart';
import 'pod.dart';
import 'theme.dart';
import 'tokens.dart';

/// Nav bar: a plastic pill with tabs and a search button. This is the screen's
/// one live blur when no sheet is open.
class HonuNavBar extends StatelessWidget {
  const HonuNavBar({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelect,
    required this.onSearch,
    this.tabNodes,
    this.searchField,
  });

  final List<String> tabs;

  /// Desktop: a typed search field in place of the search button.
  final Widget? searchField;

  /// One per tab, plus one for search last, so the page can move focus to
  /// a tab (bumpers). [selected] equal to tabs.length means search.
  final List<FocusNode>? tabNodes;
  final int selected;
  final ValueChanged<int> onSelect;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Dark plastic (Figma "Soft · Nav bars"): no art to take a colour
    // from. The chosen tab is a raised dome, the focused one cream.
    return PlasticPill(
      base: c.surfaceFloat,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            for (var i = 0; i < tabs.length; i++)
              HonuFocusable(
                focusNode: tabNodes?[i],
                onSelect: () => onSelect(i),
                builder: (context, focused) {
                  final on = i == selected;
                  final tab = Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 14,
                    ),
                    child: Text(
                      tabs[i],
                      style: HonuText.button.copyWith(
                        color: focused
                            ? c.focusOn
                            : on
                            ? c.textPrimary
                            : c.textSecondary,
                      ),
                    ),
                  );
                  return focused || on
                      ? PlasticFace(
                          focused: focused,
                          chosen: on,
                          radius: HonuRadius.pill,
                          child: tab,
                        )
                      : tab;
                },
              ),
            if (searchField case final field?)
              Padding(padding: const EdgeInsets.only(left: 6), child: field)
            else
              HonuFocusable(
                onSelect: onSearch,
                focusNode: (tabNodes?.length ?? 0) > tabs.length
                    ? tabNodes![tabs.length]
                    : null,
                semanticLabel: 'Search',
                builder: (context, focused) {
                  final icon = SizedBox.square(
                    dimension: 56,
                    child: Center(
                      child: HonuIcon(
                        HonuIcons.search,
                        color: focused ? c.focusOn : c.textPrimary,
                      ),
                    ),
                  );
                  return focused || selected == tabs.length
                      ? PlasticFace(
                          focused: focused,
                          chosen: selected == tabs.length,
                          child: icon,
                        )
                      : icon;
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// The desktop nav's search field (Figma D01, D07): typed with the
/// keyboard. A groove sunk into the nav's plastic, outlined while it has
/// focus.
class HonuSearchField extends StatelessWidget {
  const HonuSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Shortcuts(
      shortcuts: typingShortcuts,
      child: ListenableBuilder(
        listenable: Listenable.merge([focusNode, controller]),
        builder: (context, _) {
          final focused = focusNode.hasFocus;
          final ink = focused ? c.focusOn : c.textPrimary;
          final hint = focused ? c.focusOn : c.textSecondary;
          final field = Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              spacing: 12,
              children: [
                HonuIcon(HonuIcons.search, size: 22, color: hint),
                Expanded(
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      if (controller.text.isEmpty)
                        Text(
                          'Search',
                          style: HonuText.button.copyWith(color: hint),
                        ),
                      Semantics(
                        label: 'Search',
                        textField: true,
                        child: MouseSelection(
                          builder: (key) => EditableText(
                            key: key,
                            rendererIgnoresPointer: true,
                            controller: controller,
                            focusNode: focusNode,
                            style: HonuText.button.copyWith(color: ink),
                            cursorColor: ink,
                            backgroundCursorColor: c.textTertiary,
                            selectionColor: c.accentSage.withValues(alpha: 0.4),
                            maxLines: 1,
                            onSubmitted: onSubmitted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
          return GestureDetector(
            onTap: focusNode.requestFocus,
            child: MouseRegion(
              cursor: SystemMouseCursors.text,
              child: SizedBox(
                width: 236,
                // As tall as the tabs beside it.
                height: 58,
                // Sunk into the bar; focused, a cream face like the tabs.
                // The field stays put (a new parent would drop its focus);
                // only what's behind it changes.
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: focused
                          ? const PlasticFace(
                              focused: true,
                              radius: HonuRadius.pill,
                              child: SizedBox.expand(),
                            )
                          : const PlasticGroove(),
                    ),
                    Positioned.fill(child: field),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

enum HonuStatus { online, away, doNotDisturb, invisible }

/// Round avatar with a 3 px status ring. Away and Do not disturb can also
/// show a shape badge (status is never colour alone, PRD accessibility).
class HonuAvatar extends StatelessWidget {
  const HonuAvatar({
    super.key,
    required this.image,
    required this.name,
    this.status,
    this.diameter = 52,
    this.showBadge = false,
  });

  final Widget image;
  final String name;
  final HonuStatus? status;
  final double diameter;

  /// Off in the top bar (decided in Figma), on elsewhere.
  final bool showBadge;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ring = switch (status) {
      HonuStatus.online => c.statusOnline,
      HonuStatus.away => c.statusAway,
      HonuStatus.doNotDisturb => c.statusDnd,
      _ => null,
    };
    final badge =
        showBadge &&
        (status == HonuStatus.away || status == HonuStatus.doNotDisturb);
    final statusName = switch (status) {
      HonuStatus.online => 'online',
      HonuStatus.away => 'away',
      HonuStatus.doNotDisturb => 'do not disturb',
      HonuStatus.invisible || null => null,
    };
    return Semantics(
      label: statusName == null ? name : '$name, $statusName',
      child: SizedBox(
        width: diameter,
        height: diameter,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: Container(
                foregroundDecoration: ring == null
                    ? null
                    : BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: ring, width: 3),
                      ),
                child: ClipOval(child: image),
              ),
            ),
            if (badge)
              Positioned(
                right: -2,
                bottom: -2,
                width: diameter * 0.38,
                height: diameter * 0.38,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.ground,
                  ),
                  child: CustomPaint(painter: _StatusGlyph(status!, ring!)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Warm placeholder portrait picked from the name, until profile pictures
/// load (shared by Who's watching and the Home avatar).
class ProfileTone extends StatelessWidget {
  const ProfileTone({super.key, required this.name});
  final String name;

  // Figma 00E: Sage, Sand, Clay, Moss, Dusk, Tide.
  static const _tones = [
    [Color(0xFFB5C499), Color(0xFF4E6040)],
    [Color(0xFFDEC79E), Color(0xFF7A6038)],
    [Color(0xFFD98C73), Color(0xFF7A3F2E)],
    [Color(0xFF8FA597), Color(0xFF2F4236)],
    [Color(0xFFB2A3C4), Color(0xFF4F4466)],
    [Color(0xFF9DB8B4), Color(0xFF34504D)],
  ];

  static List<Color> colors(String name) =>
      _tones[name.hashCode.abs() % _tones.length];

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _ToneStripes(colors(name)),
    child: const SizedBox.expand(),
  );
}

/// The tone's fade, top to bottom, painted as thin solid stripes: the box's
/// GPU drew larger gradient fills as two flat blocks (Figma 00E).
class _ToneStripes extends CustomPainter {
  _ToneStripes(this.colors);
  final List<Color> colors;

  static const _stripes = 96;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height / _stripes;
    final paint = Paint()..isAntiAlias = false;
    for (var i = 0; i < _stripes; i++) {
      paint.color = Color.lerp(colors[0], colors[1], i / (_stripes - 1))!;
      // A pixel of overlap so no seam shows between stripes.
      canvas.drawRect(Rect.fromLTWH(0, i * h, size.width, h + 1), paint);
    }
  }

  @override
  bool shouldRepaint(_ToneStripes old) => old.colors != colors;
}

/// Overlapping avatars (presence bar, avatars nested on a pod). The first
/// avatar sits on top, so each status badge (bottom-right) lands on top of
/// its neighbour and stays visible.
class HonuAvatarStack extends StatefulWidget {
  const HonuAvatarStack({
    super.key,
    required this.avatars,
    this.diameter = 52,
    this.overlap = 14,
    this.onOpen,
    this.beads = false,
  });

  final List<HonuAvatar> avatars;
  final double diameter;
  final double overlap;

  /// Sit each avatar in a plastic bead, as Home's row does (give a
  /// negative [overlap] so the beads have room).
  final bool beads;

  /// A click on avatar i (with the mouse): usually their profile. The
  /// avatar under the pointer comes forward with a cream ring (no grow), so it's
  /// clear which one a click opens.
  final ValueChanged<int>? onOpen;

  @override
  State<HonuAvatarStack> createState() => _HonuAvatarStackState();
}

class _HonuAvatarStackState extends State<HonuAvatarStack> {
  int? _hovered;

  @override
  Widget build(BuildContext context) {
    final HonuAvatarStack(:avatars, :diameter, :overlap, :onOpen) = widget;
    final step = diameter - overlap;
    final stack = _stack(context, step);
    if (!widget.beads) return stack;
    final rim = diameter / 6; // 64 beads round 48 avatars, as on Home
    return CustomPaint(
      painter: _StackBeads([
        for (var i = 0; i < avatars.length; i++)
          (
            Offset(rim + diameter / 2 + step * i, rim + diameter / 2),
            diameter / 2 + rim,
          ),
      ], context.colors.surfaceFloat),
      child: Padding(padding: EdgeInsets.all(rim), child: stack),
    );
  }

  Widget _stack(BuildContext context, double step) {
    final HonuAvatarStack(:avatars, :diameter, :onOpen) = widget;
    final cream = context.colors.focusFill;
    // Painted last-to-first so the first avatar ends up on top; the
    // hovered one on top of all.
    final order = [
      for (var i = avatars.length - 1; i >= 0; i--)
        if (i != _hovered) i,
      ?_hovered,
    ];
    return SizedBox(
      width: avatars.isEmpty ? 0 : step * (avatars.length - 1) + diameter,
      height: diameter,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final i in order)
            Positioned(
              key: ValueKey(i),
              left: step * i,
              top: 0,
              child: onOpen == null
                  ? avatars[i]
                  : MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onEnter: (_) => setState(() => _hovered = i),
                      onExit: (_) => setState(
                        () => _hovered = _hovered == i ? null : _hovered,
                      ),
                      child: GestureDetector(
                        onTap: () => onOpen(i),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          foregroundDecoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _hovered == i
                                  ? cream
                                  : cream.withValues(alpha: 0),
                              width: HonuEffects.ringWidth,
                              strokeAlign: BorderSide.strokeAlignOutside,
                            ),
                          ),
                          child: avatars[i],
                        ),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}

class _StackBeads extends CustomPainter {
  _StackBeads(this.beads, this.base);
  final List<(Offset, double)> beads;
  final Color base;

  @override
  void paint(Canvas canvas, Size size) => paintBeads(canvas, beads, base);

  @override
  bool shouldRepaint(_StackBeads old) =>
      old.base != base || old.beads.length != beads.length;
}

/// Crescent for Away, minus for Do not disturb (same shapes as Figma).
/// A status as a shape (never colour alone): a dot for Online, a moon for
/// Away, a bar for Do not disturb, a ring for Invisible.
class HonuStatusGlyph extends StatelessWidget {
  const HonuStatusGlyph(
    this.status, {
    super.key,
    this.size = 16,
    this.color,
    this.onFocus = false,
  });
  final HonuStatus status;
  final double size;

  /// On a focused (cream) button: darker sage, sand and clay made for
  /// cream, and Invisible in the focus ink. The usual colours were hard to
  /// see there.
  final bool onFocus;

  /// Overrides the status colour (on a focused, light button).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _StatusGlyph(
          status,
          color ??
              switch (status) {
                HonuStatus.invisible when onFocus => c.focusOn,
                HonuStatus.online when onFocus => const Color(0xFF5A6F4A),
                HonuStatus.away when onFocus => const Color(0xFF8C7244),
                HonuStatus.doNotDisturb when onFocus => const Color(0xFF954F39),
                HonuStatus.online => c.statusOnline,
                HonuStatus.away => c.statusAway,
                HonuStatus.doNotDisturb => c.statusDnd,
                HonuStatus.invisible => c.textSecondary,
              },
        ),
      ),
    );
  }
}

class _StatusGlyph extends CustomPainter {
  _StatusGlyph(this.status, this.color);
  final HonuStatus status;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final d = size.width;
    final disc = Path()..addOval(Offset.zero & size);
    final paint = Paint()..color = color;
    if (status == HonuStatus.online) return canvas.drawPath(disc, paint);
    if (status == HonuStatus.invisible) {
      return canvas.drawCircle(
        Offset(d / 2, d / 2),
        d * 0.38,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = d * 0.16,
      );
    }
    final Path cut;
    if (status == HonuStatus.away) {
      cut = Path()
        ..addOval(Rect.fromLTWH(d * 0.38, -d * 0.14, d * 0.78, d * 0.78));
    } else {
      final h = d * 0.18 < 2 ? 2.0 : d * 0.18;
      cut = Path()..addRect(Rect.fromLTWH(d * 0.21, (d - h) / 2, d * 0.58, h));
    }
    canvas.drawPath(Path.combine(PathOperation.difference, disc, cut), paint);
  }

  @override
  bool shouldRepaint(_StatusGlyph old) =>
      old.status != status || old.color != color;
}

/// On-screen keyboard (search, server address, username, password), in
/// the TV style: a 7-wide grid of plain keys (the focused one lit), a
/// column on the right (Delete, &123 / ABC, Shift or #+=) and a bottom row
/// of Space, Clear and the screen's action (Search, Continue…).
/// Letters type as shown: Shift toggles capitals. &123 has digits and the
/// common symbols; #+= the rest, so any password can be typed.
class HonuKeyboard extends StatefulWidget {
  const HonuKeyboard({
    super.key,
    required this.onKey,
    required this.onDelete,
    required this.onClear,
    this.symbols = false,
    this.autofocus = false,
    this.action,
    this.onAction,
    this.width = 566,
    this.field,
    this.fieldWidth = 380,
    this.fieldShape,
    this.fieldHeight = 64,
    this.base,
    this.grow = 1,
    this.firstKey,
  });

  /// The first letter's focus, to move focus onto the keys from outside.
  final FocusNode? firstKey;

  /// With a [field]: how far the keys have grown out from under it, 0 (a
  /// slab just past the field's width, no keys) to 1 (all of them).
  final double grow;

  /// The plastic's colour (default the frosted float).
  final Color? base;

  /// The keys' width (the slab reaches 24 past it).
  final double width;

  /// What's typed, in a pill grown out of the top of the keyboard (Figma
  /// "Soft · TV keyboard" C).
  final Widget? field;

  /// The typing pill's width.
  final double fieldWidth;

  /// Instead of the pill, [field] in its own plastic outline this tall (a
  /// review card): drawn as given, with no padding.
  final PlasticOutline? fieldShape;
  final double fieldHeight;

  final ValueChanged<String> onKey;
  final VoidCallback onDelete;
  final VoidCallback onClear;

  /// Addresses and usernames: the letters' last two keys are `.` and `@`
  /// (instead of `-` and `'`).
  final bool symbols;
  final bool autofocus;

  /// The bottom row's last key ("Search", "Continue"); left out when null.
  final String? action;
  final VoidCallback? onAction;

  static const _letters = 'abcdefghijklmnopqrstuvwxyz';

  /// Digits and the common symbols (Figma: Android TV's &123 page).
  static const numbers = [
    '1', '2', '3', '&', '#', '(', ')', //
    '4', '5', '6', '@', '!', '?', ':', //
    '7', '8', '9', '.', '-', '_', '"', //
    '0', '/', r'$', '%', '+', '[', ']', //
  ];

  /// Everything else a password might hold.
  static const more = [
    '^', '*', '=', '~', '`', '{', '}', //
    '<', '>', '|', '\\', ';', ',', "'", //
    '€', '£', '¥', '§', '°', '•', '¿', //
    '¡', '«', '»', '¢', '©', '®', '…', //
  ];

  @override
  State<HonuKeyboard> createState() => _HonuKeyboardState();
}

enum _Page { letters, numbers, more }

class _HonuKeyboardState extends State<HonuKeyboard> {
  bool _shift = false;
  _Page _page = _Page.letters;

  // Round keys like the pods' buttons, 8 across [HonuKeyboard.width].
  static const _key = 62.0;
  static const _tabHeight = 64.0;

  final _typing = FocusNode(skipTraversal: true);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_firstKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_firstKey);
    _typing.dispose();
    super.dispose();
  }

  bool get _ours => mounted && (ModalRoute.of(context)?.isCurrent ?? true);

  static bool _printable(KeyEvent e) {
    final ch = e.character;
    final k = HardwareKeyboard.instance;
    return ch != null &&
        ch.isNotEmpty &&
        ch.codeUnitAt(0) >= 32 &&
        ch.codeUnitAt(0) != 127 &&
        !k.isMetaPressed &&
        !k.isControlPressed;
  }

  /// A character typed while focus is still on the on-screen keys: type
  /// it and move to [_typing], which takes the rest.
  bool _firstKey(KeyEvent e) {
    if (e is KeyUpEvent || !_ours || _typing.hasPrimaryFocus) return false;
    if (!_printable(e) || e.character == ' ') return false;
    _typing.requestFocus();
    widget.onKey(e.character!);
    return true;
  }

  KeyEventResult _typed(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.backspace) {
      widget.onDelete();
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      widget.onAction?.call();
    } else if (_printable(e)) {
      widget.onKey(e.character!);
    } else {
      return KeyEventResult.ignored; // arrows, Esc: as usual
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final keys = switch (_page) {
      _Page.letters => [
        for (final k in HonuKeyboard._letters.split(''))
          _shift ? k.toUpperCase() : k,
        ...widget.symbols ? ['.', '@'] : ['-', "'"],
      ],
      _Page.numbers => HonuKeyboard.numbers,
      _Page.more => HonuKeyboard.more,
    };
    final gap = (widget.width - 8 * _key) / 7;
    // The right-hand column, a row at a time.
    final side = <Widget?>[
      _Key(
        width: _key,
        icon: HonuIcons.del,
        semanticLabel: 'Delete',
        filled: true,
        onSelect: widget.onDelete,
      ),
      _Key(
        width: _key,
        label: _page == _Page.letters ? '&123' : 'ABC',
        semanticLabel: _page == _Page.letters
            ? 'Numbers and symbols'
            : 'Letters',
        filled: true,
        onSelect: () => setState(
          () => _page = _page == _Page.letters ? _Page.numbers : _Page.letters,
        ),
      ),
      if (_page == _Page.letters)
        _Key(
          width: _key,
          label: '⇧',
          semanticLabel: _shift ? 'Shift on' : 'Shift',
          selected: _shift,
          filled: true,
          onSelect: () => setState(() => _shift = !_shift),
        )
      else
        _Key(
          width: _key,
          label: _page == _Page.more ? '123' : '#+=',
          semanticLabel: _page == _Page.more ? 'Numbers' : 'More symbols',
          filled: true,
          onSelect: () => setState(
            () => _page = _page == _Page.more ? _Page.numbers : _Page.more,
          ),
        ),
      null,
    ];
    final bottom = [
      ('Space', () => widget.onKey(' ')),
      ('Clear', widget.onClear),
      if (widget.action case final a?) (a, widget.onAction ?? () {}),
    ];
    const bottomGap = 16.0;
    final bottomWidth =
        (widget.width - bottomGap * (bottom.length - 1)) / bottom.length;
    final grid = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 14,
      children: [
        for (var r = 0; r < 4; r++)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: gap,
            children: [
              for (var k = 0; k < 7; k++)
                _Key(
                  width: _key,
                  label: keys[r * 7 + k],
                  autofocus: widget.autofocus && r == 0 && k == 0,
                  focusNode: r == 0 && k == 0 ? widget.firstKey : null,
                  onSelect: () => widget.onKey(keys[r * 7 + k]),
                ),
              side[r] ?? const SizedBox(width: _key),
            ],
          ),
        const SizedBox(height: 6),
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: bottomGap,
          children: [
            for (final (label, onSelect) in bottom)
              _Key(
                width: bottomWidth,
                height: 56,
                label: HonuText.label(label),
                filled: true,
                small: true,
                onSelect: onSelect,
              ),
          ],
        ),
      ],
    );
    // The real keyboard's typing goes here (desktop): a hidden stop the
    // first typed character moves to, so Space and Return type rather than
    // press the highlighted key.
    final keyboard = Stack(
      children: [
        grid,
        Focus(focusNode: _typing, onKeyEvent: _typed, child: const SizedBox()),
      ],
    );
    // The keys sit on plastic in the nav's colour, the typing pill (if
    // any) grown out of its top. Room below (and above,
    // without a pill) for the slab's edge, 24 past the keys.
    final field = widget.field, shape = widget.fieldShape;
    final tabHeight = shape == null ? _tabHeight : widget.fieldHeight;
    // Growing: the keys' area widens from just past the field and drops
    // open, the keys fading in over the second half. (80 past it: the
    // slab's round corners clear the fillets either side of the field.)
    // (Wrapped the same way when grown, so the keys and their focus stay.)
    final grown = field == null
        ? keyboard
        : ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              widthFactor: lerpDouble(
                math.min((widget.fieldWidth + 80) / widget.width, 1.0),
                1,
                widget.grow,
              ),
              heightFactor: widget.grow,
              child: Opacity(
                opacity: const Interval(0.5, 1).transform(widget.grow),
                child: keyboard,
              ),
            ),
          );
    // A card's square bottom runs 24 into the slab: the keys start under it.
    final overlap = shape == null ? 6.0 : 24.0;
    return Padding(
      padding: EdgeInsets.only(top: field == null ? 24 : 0, bottom: 24),
      child: PlasticSlab(
        base: widget.base ?? context.colors.surfaceFloat,
        tab: field == null ? null : Size(widget.fieldWidth, tabHeight),
        tabShape: shape,
        tabOverlap: overlap,
        child: field == null
            ? keyboard
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: widget.fieldWidth,
                    height: tabHeight,
                    child: shape != null
                        ? field
                        : Padding(
                            padding: const EdgeInsets.all(9),
                            child: field,
                          ),
                  ),
                  // The slab's top is [overlap] up the tab; keys 24 below.
                  SizedBox(height: 24 - overlap),
                  grown,
                ],
              ),
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.width,
    required this.onSelect,
    this.height = 62,
    this.label,
    this.icon,
    this.semanticLabel,
    this.autofocus = false,
    this.selected = false,
    this.filled = false,
    this.small = false,
    this.focusNode,
  });

  final FocusNode? focusNode;

  final double width;
  final double height;
  final VoidCallback onSelect;
  final String? label;
  final HonuIcons? icon;
  final String? semanticLabel;
  final bool autofocus;

  /// A latched key (Shift on): a cream rim so it reads as "on".
  final bool selected;

  /// A soft fill when not focused (the bottom row, &123): plain letters
  /// have none.
  final bool filled;

  /// A button label (SPACE, &123) rather than a character.
  final bool small;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final round = width == height;
    return HonuFocusable(
      focusNode: focusNode,
      onSelect: onSelect,
      autofocus: autofocus,
      semanticLabel: semanticLabel ?? label,
      builder: (context, focused) {
        final ink = focused ? c.focusOn : c.textPrimary;
        final face = icon != null
            ? HonuIcon(icon!, color: ink)
            : Text(
                label!,
                style:
                    (small || label!.length > 2
                            ? HonuText.button
                            : HonuText.body.copyWith(fontSize: 30))
                        .copyWith(color: ink),
              );
        // Plastic keys as the pods' buttons: a cream dome when focused, a
        // faint one for the wide keys, a cream rim for Shift.
        return SizedBox(
          width: width,
          height: height,
          child: focused || filled || selected
              ? PlasticFace(
                  focused: focused,
                  chosen: selected,
                  radius: round ? null : HonuRadius.pill,
                  child: Center(child: face),
                )
              : Center(child: face),
        );
      },
    );
  }
}
