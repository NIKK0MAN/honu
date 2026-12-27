// A pill of tabs, scrolling or sharing the page's width.
part of 'phone_details.dart';

const _tabInset = (phoneControl - phoneControlFace) / 2;

/// Figma M04: tabs (a series' seasons, the Downloads filter) in a plastic
/// pill, the chosen one raised.
class PhoneTabsPill extends StatelessWidget {
  const PhoneTabsPill({
    super.key,
    required this.tabs,
    required this.chosen,
    required this.onChoose,
    this.fill = false,
    this.margin = 24,
    this.room = 16,
    this.quiet,
  });
  final List<(String, String)> tabs; // id, label
  final String? chosen;
  final ValueChanged<String> onChoose;

  /// Across the page's margins, the tabs sharing it (Music's five), instead
  /// of as wide as its labels (scrolling past the edge when too wide); as
  /// the tab bar, a finger slid along it takes the face with it.
  final bool fill;

  /// The page's side margins; 0 where the content already has them.
  final double margin;

  /// Each side of a tab's name.
  final double room;

  /// The tabs not chosen; the plastic's text colour if null.
  final Color? quiet;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pill = Stack(
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) =>
                PhonePlastic(size: box.biggest, blur: false),
          ),
        ),
        Padding(
          // As tall as the search bar and tab bar (44), the chosen
          // tab inset as their faces are.
          padding: const EdgeInsets.symmetric(horizontal: _tabInset),
          child: Row(
            children: [for (final (id, name) in tabs) _tab(c, id, name)],
          ),
        ),
      ],
    );
    return PhoneFixedText(
      child: fill
          ? Padding(
              padding: EdgeInsets.symmetric(horizontal: margin),
              child: _SlidingTabs(
                tabs: tabs,
                chosen: chosen,
                onChoose: onChoose,
              ),
            )
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: margin),
              child: IntrinsicWidth(child: pill),
            ),
    );
  }

  Widget _tab(HonuColors c, String id, String name) {
    return PhoneTap(
      look: PhoneLook.face,
      label: name,
      selected: id == chosen,
      onTap: () => onChoose(id),
      // The pill's whole height takes the tap, the face inset in it.
      // (One stop for the Tab key, not two.)
      child: ExcludeFocus(
        child: PhonePress(
          onTap: () => onChoose(id),
          builder: (context, down) => Container(
            height: phoneControl,
            padding: const EdgeInsets.symmetric(vertical: _tabInset),
            child: () {
              final label = Container(
                alignment: Alignment.center,
                padding: EdgeInsets.symmetric(horizontal: room),
                child: Text(
                  maxLines: 1,
                  softWrap: false,
                  name,
                  style:
                      (id == chosen
                              ? HonuPhoneText.bodyMedium
                              : HonuPhoneText.body)
                          .copyWith(
                            fontSize: 13,
                            color: down
                                ? c.focusOn
                                : id == chosen
                                ? c.textPrimary
                                : quiet ?? c.textOnPlastic,
                          ),
                ),
              );
              return down || id == chosen
                  ? PhoneFace(lit: down, chosen: !down, child: label)
                  : label;
            }(),
          ),
        ),
      ),
    );
  }
}

/// [PhoneTabsPill] across the page: the tabs share it, and as the tab bar
/// (iOS's), a finger slid along it carries the face, the tab changing when
/// it lifts.
class _SlidingTabs extends StatefulWidget {
  const _SlidingTabs({
    required this.tabs,
    required this.chosen,
    required this.onChoose,
  });
  final List<(String, String)> tabs;
  final String? chosen;
  final ValueChanged<String> onChoose;

  @override
  State<_SlidingTabs> createState() => _SlidingTabsState();
}

class _SlidingTabsState extends State<_SlidingTabs> {
  /// The finger's place along the pill while sliding.
  double? _finger;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tabs = widget.tabs, n = tabs.length;
    const pad = (phoneControl - phoneControlFace) / 2;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, tab = (w - 2 * pad) / n;
        double middle(int i) => pad + (i + 0.5) * tab;
        int nearest(double x) => ((x - pad) / tab).floor().clamp(0, n - 1);
        final at = tabs.indexWhere((t) => t.$1 == widget.chosen);
        final finger = _finger?.clamp(middle(0), middle(n - 1));
        final lit = finger == null ? at : nearest(finger);
        void end() {
          final to = finger == null ? null : nearest(finger);
          setState(() => _finger = null);
          if (to != null && to != at) widget.onChoose(tabs[to].$1);
        }

        return GestureDetector(
          onHorizontalDragStart: (d) =>
              setState(() => _finger = d.localPosition.dx),
          onHorizontalDragUpdate: (d) =>
              setState(() => _finger = d.localPosition.dx),
          onHorizontalDragEnd: (_) => end(),
          onHorizontalDragCancel: end,
          child: SizedBox(
            height: phoneControl,
            child: Stack(
              children: [
                Positioned.fill(
                  child: PhonePlastic(size: Size(w, phoneControl), blur: false),
                ),
                if (at >= 0 || finger != null)
                  AnimatedPositioned(
                    duration: finger == null
                        ? const Duration(milliseconds: 260)
                        : Duration.zero,
                    curve: Curves.easeOutCubic,
                    left: (finger ?? middle(math.max(at, 0))) - tab / 2,
                    top: pad,
                    child: PhoneFace(
                      chosen: true,
                      child: SizedBox(width: tab, height: phoneControlFace),
                    ),
                  ),
                for (final (i, (id, name)) in tabs.indexed)
                  Positioned(
                    left: pad + i * tab,
                    top: 0,
                    width: tab,
                    height: phoneControl,
                    child: PhoneTap(
                      look: PhoneLook.face,
                      label: name,
                      selected: i == at,
                      onTap: () => widget.onChoose(id),
                      child: PhoneTabFace(
                        size: Size(tab, phoneControlFace),
                        builder: (lit_) => Text(
                          name,
                          maxLines: 1,
                          softWrap: false,
                          style:
                              (i == lit
                                      ? HonuPhoneText.bodyMedium
                                      : HonuPhoneText.body)
                                  .copyWith(
                                    fontSize: 13,
                                    color: lit_
                                        ? c.focusOn
                                        : i == lit
                                        ? c.textPrimary
                                        : c.textOnPlastic,
                                  ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
