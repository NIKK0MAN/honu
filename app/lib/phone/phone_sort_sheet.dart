// Sort and filter on a phone (Figma M17): a sheet up from the bottom with
// the sort rows (a radio at the end of each, the chosen one filled), then
// "show only", genre and decade chips, Reset at the bottom; lines between. Changes apply as
// they're made, like the TV's side sheet.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../ui/controls.dart' show PlasticSwitch;
import '../ui/icons.dart';
import '../ui/motion.dart';
import '../ui/plastic.dart';
import '../ui/pod.dart' show plasticBase;
import '../ui/sheet.dart' show PickMark, SheetRadio;
import '../ui/sort_sheet.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_ui.dart';

part 'phone_sheet.dart';

Future<void> showPhoneSortSheet<S>(
  BuildContext context, {
  required String eyebrow,
  required Map<S, String> sorts,
  required SortChoice<S> choice,
  required SortChoice<S> reset,
  required ValueChanged<SortChoice<S>> onChanged,
  List<String> toggles = const [],

  /// Shown once the sheet is up (asking the server mustn't hold it back).
  Future<List<String>>? genres,
  List<int> decades = const [],
}) => showPhoneSheet<void>(
  context,
  (_) => _Sheet<S>(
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
  final Future<List<String>>? genres;
  final List<int> decades;

  @override
  State<_Sheet<S>> createState() => _SheetState<S>();
}

class _SheetState<S> extends State<_Sheet<S>> {
  late SortChoice<S> _c = widget.choice;
  List<String> _genres = const [];
  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    _loadGenres(ModalRoute.of(context)?.animation);
  }

  /// The genres once the sheet has slid up: a long list of plastic chips
  /// laid out mid-slide made it stutter.
  Future<void> _loadGenres(Animation<double>? slide) async {
    final ask = widget.genres;
    if (ask == null) return;
    if (slide != null && !slide.isCompleted) {
      final up = Completer<void>();
      void done(AnimationStatus s) {
        if (s != AnimationStatus.forward && !up.isCompleted) up.complete();
      }

      slide.addStatusListener(done);
      await up.future;
      slide.removeStatusListener(done);
    }
    try {
      final genres = await ask;
      if (mounted) setState(() => _genres = genres);
    } on Exception {
      // No genres: the sheet sorts without them.
    }
  }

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
        if (widget.toggles.isNotEmpty)
          _chips('Show only', [
            for (final t in widget.toggles)
              PhoneChip(
                flat: true,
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
        // Grows in once they come, rather than jumping.
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _genres.isEmpty
              ? const SizedBox(width: double.infinity)
              : _chips('Genre', [
                  for (final g in _genres)
                    PhoneChip(
                      flat: true,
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
        ),
        if (widget.decades.isNotEmpty)
          _chips('Decade', [
            for (final d in widget.decades)
              PhoneChip(
                flat: true,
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
        const PhoneMenuDivider(),
        PhoneMenuRow(label: 'Reset', onTap: () => _set(widget.reset)),
      ],
    );
  }
}
