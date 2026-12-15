// Sort and filter on a phone (Figma M17): a sheet up from the bottom with
// the sort rows (a radio at the end of each, the chosen one filled), then
// genre, decade and "show only" chips, Reset at the bottom; lines between. Changes apply as
// they're made, like the TV's side sheet.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../ui/icons.dart';
import '../ui/plastic.dart';
import '../ui/pod.dart' show plasticBase;
import '../ui/sort_sheet.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_ui.dart';

Future<void> showPhoneSortSheet<S>(
  BuildContext context, {
  required String eyebrow,
  required Map<S, String> sorts,
  required SortChoice<S> choice,
  required SortChoice<S> reset,
  required ValueChanged<SortChoice<S>> onChanged,
  List<String> toggles = const [],
  List<String> genres = const [],
  List<int> decades = const [],
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  barrierColor: context.colors.overlayDim,
  builder: (_) => _Sheet<S>(
    eyebrow: eyebrow,
    sorts: sorts,
    choice: choice,
    reset: reset,
    onChanged: onChanged,
    toggles: toggles,
    genres: genres,
    decades: decades,
  ),
);

class _Sheet<S> extends StatefulWidget {
  const _Sheet({
    required this.eyebrow,
    required this.sorts,
    required this.choice,
    required this.reset,
    required this.onChanged,
    required this.toggles,
    required this.genres,
    required this.decades,
  });
  final String eyebrow;
  final Map<S, String> sorts;
  final SortChoice<S> choice;
  final SortChoice<S> reset;
  final ValueChanged<SortChoice<S>> onChanged;
  final List<String> toggles;
  final List<String> genres;
  final List<int> decades;

  @override
  State<_Sheet<S>> createState() => _SheetState<S>();
}

class _SheetState<S> extends State<_Sheet<S>> {
  late SortChoice<S> _c = widget.choice;

  void _set(SortChoice<S> c) {
    setState(() => _c = c);
    widget.onChanged(c);
  }

  Widget _chips(String label, List<Widget> chips) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const PhoneMenuDivider(),
      PhoneMenuSection(label),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: chips),
      const SizedBox(height: 12),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return PhoneSheet(
      eyebrow: widget.eyebrow,
      title: 'Sort and filter',
      children: [
        const PhoneMenuSection('Sort by'),
        for (final MapEntry(key: s, value: label) in widget.sorts.entries)
          PhoneSheetRow(
            label: label,
            chosen: s == _c.sort,
            onTap: () => _set((
              sort: s,
              only: _c.only,
              genre: _c.genre,
              decade: _c.decade,
            )),
          ),
        if (widget.genres.isNotEmpty)
          _chips('Genre', [
            for (final g in widget.genres)
              PhoneChip(
                label: g,
                lit: g == _c.genre,
                onPressed: () => _set((
                  sort: _c.sort,
                  only: _c.only,
                  genre: g == _c.genre ? null : g,
                  decade: _c.decade,
                )),
              ),
          ]),
        if (widget.decades.isNotEmpty)
          _chips('Decade', [
            for (final d in widget.decades)
              PhoneChip(
                label: '${d}s',
                lit: d == _c.decade,
                onPressed: () => _set((
                  sort: _c.sort,
                  only: _c.only,
                  genre: _c.genre,
                  decade: d == _c.decade ? null : d,
                )),
              ),
          ]),
        if (widget.toggles.isNotEmpty)
          _chips('Show', [
            for (final t in widget.toggles)
              PhoneChip(
                label: t,
                lit: _c.only.contains(t),
                onPressed: () => _set((
                  sort: _c.sort,
                  only: _c.only.contains(t)
                      ? ({..._c.only}..remove(t))
                      : {..._c.only, t},
                  genre: _c.genre,
                  decade: _c.decade,
                )),
              ),
          ]),
        const PhoneMenuDivider(),
        PhoneMenuRow(label: 'Reset', onTap: () => _set(widget.reset)),
      ],
    );
  }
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
      if (n.overscroll < 0) {
        setState(() {
          _dragging = true;
          _pull -= n.overscroll;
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
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            borderRadius: top,
            boxShadow: [
              BoxShadow(
                color: Color(0x52000000),
                offset: Offset(0, -4),
                blurRadius: 25,
              ),
            ],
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
                  child: LayoutBuilder(
                    builder: (context, box) => PhoneHalf(
                      size: box.biggest,
                      child: PlasticPill(
                        base: plasticBase(context, widget.tint),
                        radius: 56,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
                NotificationListener<ScrollNotification>(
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
                            color: c.textTertiary,
                            borderRadius: BorderRadius.circular(2.5),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        HonuText.label(eyebrow),
                        style: HonuPhoneText.label.copyWith(
                          color: c.textTertiary,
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
              ],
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
    this.gap = 14,
  });
  final String label;
  final VoidCallback onTap;
  final HonuIcons? icon;

  /// From the icon to the label.
  final double gap;
  final String? value;

  /// Deletes something (in the error colour).
  final bool danger;
  final Widget? trailing;

  @override
  State<PhoneMenuRow> createState() => _PhoneMenuRowState();
}

class _PhoneMenuRowState extends State<PhoneMenuRow> {
  bool _down = false;

  void _press(bool down) => setState(() => _down = down);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = _down
        ? c.focusOn
        : widget.danger
        ? c.error
        : c.textPrimary;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        onTap: widget.onTap,
        child: SizedBox(
          height: 52,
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
                    if (widget.icon case final icon?)
                      HonuIcon(icon, size: 20, color: ink),
                    Expanded(
                      child: Text(
                        widget.label,
                        maxLines: 1,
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
                                : c.textTertiary,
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
    child: Text(
      HonuText.label(label),
      style: HonuPhoneText.label.copyWith(color: context.colors.textTertiary),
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
  Widget build(BuildContext context) => Semantics(
    selected: chosen,
    child: PhoneMenuRow(
      label: label,
      value: value.isEmpty ? null : value,
      onTap: onTap,
      trailing: PhoneRadio(chosen),
    ),
  );
}

class PhoneRadio extends StatelessWidget {
  const PhoneRadio(this.on, {super.key});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = on ? c.accentSage : c.textTertiary;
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
