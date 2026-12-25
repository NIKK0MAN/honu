// The on-screen keyboard, for a controller.
part of 'nav.dart';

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
          semanticLabel: 'Shift',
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
      toggled: semanticLabel == 'Shift' ? selected : null,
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
