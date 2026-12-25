// Sort and filter (Figma 05b): one side sheet for a library page's sorting
// and every filter, so the page itself only shows Sort and Explore.
// Changes apply as they're made; B closes it; Reset is always at the bottom.
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'icons.dart';
import 'sheet.dart';
import 'theme.dart';
import 'tokens.dart';

/// What the sheet sets: the sort, which "show only" toggles are on, and an
/// optional genre and decade (its first year, e.g. 1970).
typedef SortChoice<S> = ({
  S sort,
  Set<String> only,
  String? genre,
  int? decade,
});

/// How many filters [c] has on (for the page's Sort chip).
int filtersOn<S>(SortChoice<S> c) =>
    c.only.length + (c.genre == null ? 0 : 1) + (c.decade == null ? 0 : 1);

/// The page's Sort chip label: "Sort · Date added · 2 filters".
String sortLabel(String sort, int filters) => [
  'Sort · $sort',
  if (filters > 0) '$filters filter${filters == 1 ? '' : 's'}',
].join(' · ');

/// Decades from this one back to the 1920s.
List<int> get decades {
  final now = DateTime.now().year;
  return [for (var d = now ~/ 10 * 10; d >= 1920; d -= 10) d];
}

class SortSheet<S> extends StatefulWidget {
  const SortSheet({
    super.key,
    required this.eyebrow,
    required this.sorts,
    required this.choice,
    required this.reset,
    required this.onChanged,
    this.toggles = const [],
    this.genres = const [],
    this.decades = const [],
  });

  final String eyebrow;

  /// Sort options and their names, in order.
  final Map<S, String> sorts;
  final SortChoice<S> choice;

  /// What Reset goes back to.
  final SortChoice<S> reset;
  final ValueChanged<SortChoice<S>> onChanged;

  /// "Show only" toggles (Unwatched, Favourites).
  final List<String> toggles;

  /// Genre and decade chips; none shown when empty.
  final List<String> genres;
  final List<int> decades;

  @override
  State<SortSheet<S>> createState() => _SortSheetState<S>();
}

class _SortSheetState<S> extends State<SortSheet<S>> {
  late SortChoice<S> _c = widget.choice;

  void _set(SortChoice<S> next) {
    setState(() => _c = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final c = _c;
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Text(
        HonuText.label(text),
        style: HonuText.labelStyle.copyWith(color: colors.textOnPlastic),
      ),
    );
    Widget chips(List<Widget> children) =>
        Wrap(spacing: 12, runSpacing: 12, children: children);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        HonuSheetHeader(eyebrow: widget.eyebrow, title: 'Sort and filter'),
        label('Sort by'),
        for (final e in widget.sorts.entries)
          HonuSheetRow(
            label: e.value,
            icon: e.key == c.sort ? HonuIcons.check : null,
            chosen: e.key == c.sort,
            autofocus: e.key == widget.choice.sort,
            onSelect: () => _set((
              sort: e.key,
              only: c.only,
              genre: c.genre,
              decade: c.decade,
            )),
          ),
        if (widget.toggles.isNotEmpty) ...[
          label('Show only'),
          chips([
            for (final t in widget.toggles)
              HonuChip(
                label: t,
                selected: c.only.contains(t),
                onPressed: () => _set((
                  sort: c.sort,
                  only: c.only.contains(t)
                      ? ({...c.only}..remove(t))
                      : {...c.only, t},
                  genre: c.genre,
                  decade: c.decade,
                )),
              ),
          ]),
        ],
        if (widget.genres.isNotEmpty) ...[
          label('Genre'),
          chips([
            for (final g in widget.genres)
              HonuChip(
                label: g,
                selected: c.genre == g,
                onPressed: () => _set((
                  sort: c.sort,
                  only: c.only,
                  genre: c.genre == g ? null : g,
                  decade: c.decade,
                )),
              ),
          ]),
        ],
        if (widget.decades.isNotEmpty) ...[
          label('Decade'),
          chips([
            for (final d in widget.decades)
              HonuChip(
                label: '${d}s',
                selected: c.decade == d,
                onPressed: () => _set((
                  sort: c.sort,
                  only: c.only,
                  genre: c.genre,
                  decade: c.decade == d ? null : d,
                )),
              ),
          ]),
        ],
        // Always there (as in Figma), so focus never lands on a row that
        // just disappeared.
        const SizedBox(height: 16),
        HonuSheetRow(label: 'Reset', onSelect: () => _set(widget.reset)),
      ],
    );
  }
}
