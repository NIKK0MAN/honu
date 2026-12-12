// Sort and filter on a phone (Figma M17): a sheet up from the bottom with
// the sort rows (the chosen one cream, a check on its left), then genre,
// decade and "show only" chips, Reset at the bottom. Changes apply as
// they're made, like the TV's side sheet.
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
      Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 10),
        child: Text(
          HonuText.label(label),
          style: HonuPhoneText.label.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
      ),
      Wrap(spacing: 8, runSpacing: 8, children: chips),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return PhoneSheet(
      eyebrow: widget.eyebrow,
      title: 'Sort and filter',
      children: [
        _chips('Sort by', const []),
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
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _set(widget.reset),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'Reset',
                style: HonuPhoneText.body.copyWith(color: c.textSecondary),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The live sheet's plastic (an opened pod over a blur) at half size,
/// floating clear of the screen's edges: a handle, [eyebrow] and [title],
/// then [children], scrolling when tall.
class PhoneSheet extends StatelessWidget {
  const PhoneSheet({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.children,
  });
  final String eyebrow;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      // The live sheet's plastic (an opened pod over a blur) at half size,
      // floating clear of the screen's edges.
      child: Padding(
        padding: EdgeInsets.fromLTRB(8, 0, 8, bottom > 0 ? bottom : 8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            boxShadow: const [
              BoxShadow(
                color: Color(0x52000000),
                offset: Offset(0, 13),
                blurRadius: 25,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(
              children: [
                Positioned.fill(
                  child: LayoutBuilder(
                    builder: (context, box) => PhoneHalf(
                      size: box.biggest,
                      child: PlasticPill(
                        base: plasticBase(context, null),
                        radius: 56,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
                ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(24, 10, 24, 16),
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: c.textTertiary,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      HonuText.label(eyebrow),
                      style: HonuPhoneText.label.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      style: HonuPhoneText.title.copyWith(
                        fontSize: 24,
                        color: c.textPrimary,
                      ),
                    ),
                    ...children,
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A sheet row: the chosen one is a cream face, its check on the left.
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
  Widget build(BuildContext context) {
    final c = context.colors;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        spacing: 10,
        children: [
          if (chosen) HonuIcon(HonuIcons.check, size: 18, color: c.focusOn),
          Text(
            label,
            style: HonuPhoneText.body.copyWith(
              color: chosen ? c.focusOn : c.textSecondary,
            ),
          ),
          if (value.isNotEmpty) ...[
            const Spacer(),
            Text(
              HonuText.label(value),
              style: HonuPhoneText.label.copyWith(
                color: chosen ? c.focusOn : c.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
    return Semantics(
      button: true,
      selected: chosen,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: 44,
          width: double.infinity,
          child: chosen
              ? PhoneFace(
                  lit: true,
                  child: Align(alignment: Alignment.centerLeft, child: row),
                )
              : Align(alignment: Alignment.centerLeft, child: row),
        ),
      ),
    );
  }
}
