// The phone's sheet up from the bottom, and the rows sheets and menus use.
part of 'phone_sort_sheet.dart';

/// The art's colour of the page under it (an album's, a playlist's), for
/// the sheets that open over it.
class PhoneTint extends InheritedWidget {
  const PhoneTint({super.key, required this.tint, required super.child});
  final Color? tint;

  static Color? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhoneTint>()?.tint;

  @override
  bool updateShouldNotify(PhoneTint old) => old.tint != tint;
}

/// A [PhoneSheet] (from [builder]) up from the bottom, in the colour of the
/// page it opens over.
Future<T?> showPhoneSheet<T>(BuildContext context, WidgetBuilder builder) {
  final tint = PhoneTint.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierLabel: 'Close',
    barrierColor: context.colors.overlayDim,
    // An iPad: a tray in the middle, not the screen's width.
    // (Asked of the app's own page: the video player's is a scaled canvas.)
    constraints: phoneWide(Navigator.of(context).context)
        ? const BoxConstraints(maxWidth: 520)
        : null,
    builder: (sheet) => PhoneTint(
      tint: tint,
      child: Builder(builder: builder),
    ),
  );
}

/// What a tray that fills the bottom of the screen casts on the page.
const phoneTrayShadow = BoxShadow(
  color: Color(0x52000000),
  offset: Offset(0, -4),
  blurRadius: 25,
);

/// A tray's plastic (the hold menu's, the ☰ menu's): an opened pod's, at
/// half size, in the art's colour.
class PhoneTrayPlastic extends StatelessWidget {
  const PhoneTrayPlastic({super.key, required this.tint});
  final Color? tint;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => PhoneHalf(
      size: box.biggest,
      child: PlasticPill(
        base: plasticBase(context, tint),
        radius: 56,
        child: const SizedBox.expand(),
      ),
    ),
  );
}

/// The live sheet's plastic (an opened pod over a blur) at half size, as
/// wide as the screen less a hair at each side and running on past its
/// bottom: a pull pill, [eyebrow] and [title] over a line, then [children],
/// scrolling when tall.
class PhoneSheet extends StatefulWidget {
  const PhoneSheet({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.children,
    this.tint,
  });
  final String eyebrow;
  final String title;
  final List<Widget> children;

  /// The art's colour, for the plastic (null: the plain float).
  final Color? tint;

  @override
  State<PhoneSheet> createState() => _PhoneSheetState();
}

/// Pulled down from the top of its list, the sheet follows the finger;
/// let go far enough (or flicked), it closes, else it springs back.
class _PhoneSheetState extends State<PhoneSheet> {
  double _pull = 0;
  bool _dragging = false;

  bool _onScroll(ScrollNotification n) {
    if (n is OverscrollNotification && n.dragDetails != null) {
      // Down past the top, or back up while pulled (a list too short to
      // scroll says so as overscroll): the sheet follows the finger.
      if (n.overscroll < 0 || _pull > 0) {
        setState(() {
          _dragging = true;
          _pull = math.max(0, _pull - n.overscroll);
        });
      }
    } else if (n is ScrollUpdateNotification &&
        n.dragDetails != null &&
        _pull > 0) {
      // Back up: the sheet first, then the list.
      setState(() => _pull = math.max(0, _pull - (n.scrollDelta ?? 0)));
    } else if (n is ScrollEndNotification && _dragging) {
      final flick = (n.dragDetails?.velocity.pixelsPerSecond.dy ?? 0) > 700;
      final route = ModalRoute.of(context);
      if ((_pull > 80 || (flick && _pull > 0)) && (route?.isCurrent ?? false)) {
        Navigator.of(context).pop();
      } else {
        setState(() {
          _dragging = false;
          _pull = 0;
        });
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final eyebrow = widget.eyebrow, title = widget.title;
    final bottom = MediaQuery.paddingOf(context).bottom;
    const top = BorderRadius.vertical(top: Radius.circular(28));
    return AnimatedContainer(
      duration: _dragging ? Duration.zero : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      transform: Matrix4.translationValues(0, _pull, 0),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: QuickFade(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              borderRadius: top,
              boxShadow: [phoneTrayShadow],
            ),
            child: ClipRRect(
              borderRadius: top,
              child: Stack(
                children: [
                  // Taller than the sheet: its bottom edge is off the screen.
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    bottom: -56,
                    child: PhoneTrayPlastic(
                      tint: widget.tint ?? PhoneTint.of(context),
                    ),
                  ),
                  PlasticScope(
                    child: NotificationListener<ScrollNotification>(
                      onNotification: _onScroll,
                      child: ListView(
                        shrinkWrap: true,
                        // Always takes a drag, so a pull down at the top is felt.
                        physics: const AlwaysScrollableScrollPhysics(
                          parent: ClampingScrollPhysics(),
                        ),
                        padding: EdgeInsets.fromLTRB(24, 10, 24, 12 + bottom),
                        children: [
                          Center(
                            child: Container(
                              width: 36,
                              height: 5,
                              decoration: BoxDecoration(
                                color: c.textOnPlastic,
                                borderRadius: BorderRadius.circular(2.5),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            HonuText.label(eyebrow),
                            style: HonuPhoneText.label.copyWith(
                              color: c.textOnPlastic,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: HonuPhoneText.title.copyWith(
                              fontSize: 24,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const PhoneMenuDivider(),
                          ...widget.children,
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
  }
}

/// A menu row (Figma M19): its icon, label and, at the end, a [value] in
/// the label face and an optional [trailing] (a radio). Every label starts
/// at the same place; a row without an icon starts at the sheet's margin.
/// Held down, a cream face lights behind it, as a focused desktop row.
class PhoneMenuRow extends StatefulWidget {
  const PhoneMenuRow({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.value,
    this.danger = false,
    this.trailing,
    this.leading,
    this.gap = 14,
    this.chosen,
    this.on,
  });
  final String label;

  /// Out loud: the one chosen of several; a switch, on or off (its
  /// [trailing] shows it).
  final bool? chosen, on;

  /// Null: only to read.
  final VoidCallback? onTap;
  final HonuIcons? icon;

  /// From the icon to the label.
  final double gap;
  final String? value;

  /// Deletes something (in the error colour).
  final bool danger;
  final Widget? trailing;

  /// In the icon's place (a playlist's cover).
  final Widget? leading;

  @override
  State<PhoneMenuRow> createState() => _PhoneMenuRowState();
}

class _PhoneMenuRowState extends State<PhoneMenuRow> {
  bool _down = false;

  void _press(bool down) => setState(() => _down = down);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Large text needs the room to finish.
    final lines = MediaQuery.textScalerOf(context).scale(10) > 14 ? 2 : 1;
    final ink = _down
        ? c.focusOn
        : widget.danger
        ? c.error
        : c.textPrimary;
    return Semantics(
      container: true,
      button: widget.onTap != null,
      label: widget.label,
      value: widget.value,
      selected: widget.chosen,
      toggled: widget.on,
      // iOS dims a switch that doesn't say it's on offer.
      enabled: widget.on == null ? null : widget.onTap != null,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: PhoneKeys(
        onTap: widget.onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: widget.onTap == null ? null : (_) => _press(true),
          onTapUp: (_) => _press(false),
          onTapCancel: () => _press(false),
          onTap: widget.onTap,
          child: SizedBox(
            height: math.max(52, textRoom(context, 30.0 * lines)),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (_down)
                  const Positioned(
                    left: -12,
                    right: -12,
                    top: 4,
                    bottom: 4,
                    child: PhoneFace(lit: true, child: SizedBox.expand()),
                  ),
                Positioned.fill(
                  child: Row(
                    spacing: widget.gap,
                    children: [
                      if (widget.leading case final leading?)
                        leading
                      else if (widget.icon case final icon?)
                        HonuIcon(icon, size: 20, color: ink),
                      Expanded(
                        child: Text(
                          widget.label,
                          maxLines: lines,
                          overflow: TextOverflow.ellipsis,
                          style: HonuPhoneText.body.copyWith(color: ink),
                        ),
                      ),
                      if (widget.value case final value?)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 140),
                          child: Text(
                            HonuText.label(value),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: HonuPhoneText.label.copyWith(
                              color: _down || widget.danger
                                  ? ink
                                  : c.textOnPlastic,
                            ),
                          ),
                        ),
                      ?widget.trailing,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A hairline between a menu's groups.
class PhoneMenuDivider extends StatelessWidget {
  const PhoneMenuDivider({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Container(height: 1, color: context.colors.borderHairline),
  );
}

/// A group's name in a sheet (Sort by, Genre), in the label face.
class PhoneMenuSection extends StatelessWidget {
  const PhoneMenuSection(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 4),
    child: Semantics(
      header: true,
      child: Text(
        HonuText.label(label),
        style: HonuPhoneText.label.copyWith(
          color: context.colors.textOnPlastic,
        ),
      ),
    ),
  );
}

/// A choice row: the label, a [value] and a radio at the end (sage, filled,
/// when [chosen]), so the labels never move to make room for a mark.
class PhoneSheetRow extends StatelessWidget {
  const PhoneSheetRow({
    super.key,
    required this.label,
    required this.chosen,
    required this.onTap,
    this.value = '',
  });
  final String label;
  final bool chosen;
  final VoidCallback onTap;

  /// Shown at the row's end (Playing, Host, 2 people).
  final String value;

  @override
  Widget build(BuildContext context) => PhoneMenuRow(
    label: label,
    value: value.isEmpty ? null : value,
    onTap: onTap,
    chosen: chosen,
    trailing: PhoneRadio(chosen),
  );
}

class PhoneRadio extends StatelessWidget {
  const PhoneRadio(this.on, {super.key});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = on ? c.accentSage : c.textOnPlastic;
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

/// On or off at a row's end.
Widget phoneSwitch(HonuColors c, {required bool on}) => PlasticSwitch(
  value: on,
  size: const Size(46, 26),
  track: on ? c.accentSage : c.surfaceGlassStrong,
  knob: c.focusFill,
);
