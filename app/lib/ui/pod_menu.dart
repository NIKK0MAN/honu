// A menu that grows out of a pod's pill (PRD PL-0, Figma 09b): a title and
// rows; the player's settings (video) and Now Playing's (music) use it.
import 'package:material_ui/material_ui.dart';

import '../core/playback/volume.dart';
import 'focusable.dart';
import 'icons.dart';
import 'marquee.dart';
import 'plastic.dart';
import 'sheet.dart';
import 'theme.dart';
import 'tokens.dart';

/// The pod menu's content (Figma 09b): a small title, then rows. Each
/// level is its own panel (keyed by title) with its own focus for the
/// start row, so no highlight carries over between levels.
class PodMenuPanel extends StatefulWidget {
  const PodMenuPanel({
    super.key,
    required this.title,
    required this.rows,
    required this.onDownFromLast,
    this.eyebrow,
    this.onBack,
  });

  /// On a side panel: the small line above [title] (the item's name).
  final String? eyebrow;

  /// On a side panel: the heading goes back a level (or closes the menu).
  final VoidCallback? onBack;

  final String title;

  final List<PodMenuRow> rows;

  /// Down from the last row leaves the menu (to the settings button).
  final VoidCallback onDownFromLast;

  /// At most this many rows show; longer lists (chapters) scroll.
  static const maxRows = 8;

  /// Room the panel needs above the pill for [rows] rows.
  static double heightFor(int rows, {bool note = false, int headings = 0}) =>
      38 + // the side inset, on top too
      24 +
      12 +
      (note ? 30 : 0) +
      (rows > maxRows ? maxRows : rows) * 68 +
      (rows > maxRows ? 0 : headings * PodMenuRow.headingHeight) +
      4;

  /// The start row's focus node (for [start] rows), from the panel.
  static FocusNode? startOf(BuildContext context, bool start) => start
      ? context.findAncestorStateOfType<PodMenuPanelState>()?._start
      : null;

  @override
  State<PodMenuPanel> createState() => PodMenuPanelState();
}

class PodMenuPanelState extends State<PodMenuPanel> {
  final _start = FocusNode();
  final _area = FocusNode(skipTraversal: true, canRequestFocus: false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // No row marked to start on (Library alone): the first; no rows at all
      // (a text to read): the back heading, so focus stays on this level.
      _start.context != null
          ? _start.requestFocus()
          : (firstItem(_area) ?? _area.traversalDescendants.firstOrNull)
                ?.requestFocus();
    });
  }

  @override
  void dispose() {
    _start.dispose();
    _area.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: _area, child: _build(context));

  Widget _build(BuildContext context) {
    if (sheetSurface(context) == SheetSurface.panel) {
      // On a side panel (Figma C01): a heading, then every row.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PanelHeading(
            eyebrow: widget.eyebrow,
            title: widget.title,
            onBack: widget.onBack ?? () {},
          ),
          const SizedBox(height: 24),
          ...widget.rows,
        ],
      );
    }
    return _pod(context);
  }

  Widget _pod(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(26, 38, 20, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 24, bottom: 8),
          child: Text(
            HonuText.label(widget.title),
            style: HonuText.labelStyle.copyWith(
              color: context.colors.textTertiary,
            ),
          ),
        ),
        if (widget.rows.length > PodMenuPanel.maxRows)
          SizedBox(
            height: PodMenuPanel.maxRows * 68.0,
            child: SingleChildScrollView(
              child: Column(spacing: 4, children: _rows()),
            ),
          )
        else
          ..._rows(),
      ],
    ),
  );

  List<Widget> _rows() => [
    for (final (i, row) in widget.rows.indexed)
      if (i == widget.rows.length - 1)
        Actions(
          actions: {
            DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
              onInvoke: (d) => d.direction == TraversalDirection.down
                  ? widget.onDownFromLast()
                  : FocusManager.instance.primaryFocus?.focusInDirection(
                      d.direction,
                    ),
            ),
          },
          child: row,
        )
      else
        row,
  ];
}

/// A pod menu row: name, a value on the right (scrolls when long and
/// focused), a tick when chosen, a chevron when it opens a level.
class PodMenuRow extends StatelessWidget {
  const PodMenuRow({
    super.key,
    required this.label,
    required this.onSelect,
    this.value = '',
    this.checked = false,
    this.more = false,
    this.start = false,
    this.heading,
    this.focusNode,
  });

  /// Its own focus (a page's panel returning to the row that opened a
  /// level); otherwise the panel's start node when [start].
  final FocusNode? focusNode;

  /// Starts a group (a line, then this name above the row): Library.
  final String? heading;

  /// Room a [heading] takes.
  static const headingHeight = 52.0;

  final String label;
  final String value;
  final bool checked;
  final bool more;

  /// Where focus starts when this level opens (the current choice, or
  /// the row Back returned to).
  final bool start;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final panel = sheetSurface(context) == SheetSurface.panel;
    final row = panel ? _panelRow(context, c) : _row(context, c);
    final heading = this.heading;
    if (heading == null) return row;
    if (panel) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 28, bottom: 10),
            child: Text(
              HonuText.label(heading),
              style: HonuText.labelStyle.copyWith(color: c.textTertiary),
            ),
          ),
          row,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: headingHeight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 18, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                Container(height: 1, color: c.borderHairline),
                Text(
                  HonuText.label(heading),
                  style: HonuText.labelStyle.copyWith(color: c.textTertiary),
                ),
              ],
            ),
          ),
        ),
        row,
      ],
    );
  }

  /// On a side panel: square, the mark (tick, chevron) on the right so the
  /// names stay in line, the text level with the heading above.
  Widget _panelRow(BuildContext context, HonuColors c) => RowBleed(
    by: 24,
    child: HonuFocusable(
      onSelect: onSelect,
      focusNode: focusNode ?? PodMenuPanel.startOf(context, start),
      builder: (context, focused) {
        final ink = focused ? c.focusOn : c.textPrimary;
        return Container(
          height: 72,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          color: focused ? c.focusFill : null,
          child: Row(
            spacing: 16,
            children: [
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: HonuText.body.copyWith(color: ink),
              ),
              Expanded(
                child: HonuMarquee(
                  HonuText.label(value),
                  active: focused,
                  style: HonuText.labelStyle.copyWith(
                    color: focused ? c.focusOn : c.textSecondary,
                  ),
                ),
              ),
              if (checked) HonuIcon(HonuIcons.check, size: 20, color: ink),
              if (more) HonuIcon(HonuIcons.chev, size: 18, color: ink),
            ],
          ),
        );
      },
    ),
  );

  Widget _row(BuildContext context, HonuColors c) {
    return HonuFocusable(
      onSelect: onSelect,
      focusNode: focusNode ?? PodMenuPanel.startOf(context, start),
      builder: (context, focused) {
        final ink = focused ? c.focusOn : c.textPrimary;
        final row = Container(
          height: 64,
          padding: const EdgeInsets.fromLTRB(24, 0, 18, 0),
          child: Row(
            spacing: 12,
            children: [
              if (checked) HonuIcon(HonuIcons.check, size: 18, color: ink),
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: HonuText.button.copyWith(color: ink),
              ),
              Expanded(
                child: HonuMarquee(
                  HonuText.label(value),
                  active: focused,
                  style: HonuText.labelStyle.copyWith(
                    color: focused ? c.focusOn : c.textSecondary,
                  ),
                ),
              ),
              if (more) HonuIcon(HonuIcons.chev, size: 18, color: ink),
            ],
          ),
        );
        return focused
            ? PlasticFace(focused: true, radius: HonuRadius.pill, child: row)
            : row;
      },
    );
  }
}

/// The pod's Volume menu (desktop, PRD PL-14, Figma D04b): a title, then a
/// slider with the level. Left and right step it by 5; the pointer drags it.
class PodVolumePanel extends StatelessWidget {
  const PodVolumePanel({super.key, required this.onDown, this.level});

  /// Down from the slider leaves the menu (to the volume button).
  final VoidCallback onDown;

  /// What it sets (0–1): Honu's own volume unless given another device's.
  final ValueNotifier<double>? level;

  /// Room the panel needs above the pill.
  static const height = 38 + 24 + 12 + 64 + 4.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final level = this.level ?? appVolume;
    void set(double v) => level.value = (v * 100).round().clamp(0, 100) / 100;
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 38, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 24, bottom: 8),
            child: Text(
              HonuText.label('Volume'),
              style: HonuText.labelStyle.copyWith(color: c.textTertiary),
            ),
          ),
          Actions(
            actions: {
              DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
                onInvoke: (d) => switch (d.direction) {
                  TraversalDirection.left => set(level.value - 0.05),
                  TraversalDirection.right => set(level.value + 0.05),
                  TraversalDirection.down => onDown(),
                  TraversalDirection.up => null,
                },
              ),
            },
            child: HonuFocusable(
              autofocus: true,
              semanticLabel: 'Volume',
              onSelect: () {},
              builder: (context, focused) => SizedBox(
                height: 64,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 18, 0),
                  child: ValueListenableBuilder(
                    valueListenable: level,
                    builder: (context, v, _) => Row(
                      spacing: 20,
                      children: [
                        HonuIcon(
                          HonuIcons.volume,
                          size: 22,
                          color: c.textSecondary,
                        ),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, box) {
                              void at(Offset p) => set(p.dx / box.maxWidth);
                              return GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapDown: (d) => at(d.localPosition),
                                onHorizontalDragUpdate: (d) =>
                                    at(d.localPosition),
                                child: SizedBox(
                                  height: 40,
                                  child: Stack(
                                    alignment: Alignment.centerLeft,
                                    clipBehavior: Clip.none,
                                    children: [
                                      Container(
                                        height: 4,
                                        decoration: BoxDecoration(
                                          color: c.borderHairline,
                                          borderRadius: BorderRadius.circular(
                                            2,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        width: box.maxWidth * v,
                                        height: 4,
                                        decoration: BoxDecoration(
                                          color: c.textPrimary,
                                          borderRadius: BorderRadius.circular(
                                            2,
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        left: box.maxWidth * v - 12,
                                        child: Container(
                                          width: 24,
                                          height: 24,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: c.textPrimary,
                                            border: focused
                                                ? Border.all(
                                                    color: c.focusFill,
                                                    width: 3,
                                                  )
                                                : null,
                                            boxShadow: focused
                                                ? [
                                                    BoxShadow(
                                                      color: c.focusFill,
                                                      blurRadius: 0,
                                                      spreadRadius: 4,
                                                    ),
                                                  ]
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        SizedBox(
                          width: 48,
                          child: Text(
                            '${(v * 100).round()}',
                            textAlign: TextAlign.right,
                            style: HonuText.labelStyle.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
