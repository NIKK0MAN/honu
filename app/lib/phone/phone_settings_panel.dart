// A details page's Settings on a phone, as the desktop's side panel: it
// rises from the bottom up to the art's edge, covering the page's text so
// only the art and the settings show. The same levels and rows as the
// desktop's ([PodMenuRow]s), drawn as the phone's menu rows (Figma M19):
// the desktop's back chevron above the eyebrow and title; a level's rows
// with a chevron, a choice's with a radio at the end.
import 'package:material_ui/material_ui.dart';

import '../ui/icons.dart';
import '../ui/pod.dart' show plasticBase;
import '../ui/pod_menu.dart' show PodMenuRow;
import '../ui/plastic.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_sort_sheet.dart';
import 'phone_ui.dart';

class PhoneSettingsPanel extends StatelessWidget {
  const PhoneSettingsPanel({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.rows,
    required this.onBack,
    required this.onClose,
    this.tint,
  });
  final String eyebrow, title;
  final List<PodMenuRow> rows;

  /// Back a level (at the top: closed).
  final VoidCallback onBack;

  /// Pulled down: closed from any level.
  final VoidCallback onClose;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottom = MediaQuery.paddingOf(context).bottom;
    // A choice (one row checked, none leading on): every row gets a radio.
    final choice = rows.any((r) => r.checked);
    const top = BorderRadius.vertical(top: Radius.circular(28));
    return ClipRRect(
      borderRadius: top,
      child: Stack(
        children: [
          Positioned.fill(
            bottom: -56, // the plastic runs on past the screen's bottom
            child: LayoutBuilder(
              builder: (context, box) => PhoneHalf(
                size: box.biggest,
                child: PlasticPill(
                  base: Color.alphaBlend(plasticBase(context, tint), c.ground),
                  radius: 56,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The pill and heading take a pull down to close.
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragEnd: (e) {
                  if ((e.primaryVelocity ?? 0) > 200) onClose();
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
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
                      const SizedBox(height: 8),
                      // The desktop's back chevron, over the title.
                      Semantics(
                        button: true,
                        label: 'Back',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onBack,
                          child: SizedBox(
                            width: 44,
                            height: 36,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Transform.translate(
                                // The stroke, not its box, at the margin.
                                offset: const Offset(-8, 0),
                                child: HonuIcon(
                                  HonuIcons.back,
                                  size: 24,
                                  color: c.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Text(
                        HonuText.label(eyebrow),
                        style: HonuPhoneText.label.copyWith(
                          color: c.textTertiary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: HonuPhoneText.title.copyWith(
                          fontSize: 24,
                          color: c.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const PhoneMenuDivider(),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(24, 0, 24, 16 + bottom),
                  children: [
                    for (final r in rows) ...[
                      if (r.heading case final heading?) ...[
                        const PhoneMenuDivider(),
                        PhoneMenuSection(heading),
                      ],
                      PhoneMenuRow(
                        label: r.label,
                        value: r.value.isEmpty ? null : r.value,
                        onTap: r.onSelect,
                        trailing: r.more
                            ? HonuIcon(
                                HonuIcons.chev,
                                size: 18,
                                color: c.textTertiary,
                              )
                            : choice
                            ? PhoneRadio(r.checked)
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
