// A details page's Settings on a phone, as the desktop's side panel: it
// rises from the bottom up to the art's edge, covering the page's text so
// only the art and the settings show (Figma M03b). In the page's ground
// (the art's colour), as the desktop's: "‹ RAN" back a level, the title,
// the levels under their group names; a level's rows with a chevron, a
// choice's with a radio at the end.
import 'package:material_ui/material_ui.dart';

import '../ui/icons.dart';
import '../ui/pod_menu.dart' show PodMenuRow;
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_sort_sheet.dart';
import '../ui/focusable.dart';
import 'phone_ui.dart';

class PhoneSettingsPanel extends StatelessWidget {
  const PhoneSettingsPanel({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.rows,
    required this.onBack,
    required this.onClose,
  });
  final String eyebrow, title;
  final List<PodMenuRow> rows;

  /// Back a level (at the top: closed).
  final VoidCallback onBack;

  /// Pulled down: closed from any level.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottom = MediaQuery.paddingOf(context).bottom;
    // A choice (one row checked, none leading on): every row gets a radio.
    final choice = rows.any((r) => r.checked);
    // On the page's ground (the art's colour), which the page lays under
    // it, so a level changing fades only the rows, never the page behind.
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: phoneRowsSide(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The pill and heading take a pull down to close.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragEnd: (e) {
              if ((e.primaryVelocity ?? 0) > 200) onClose();
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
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
                  // The desktop's heading: "‹ RAN", back a level.
                  TouchArea(
                    reach: const EdgeInsets.only(top: 2, bottom: 2),
                    child: PhoneTap(
                      label: 'Back',
                      onTap: onBack,
                      child: Padding(
                        // Up over the gap: 44 tall to a finger.
                        padding: const EdgeInsets.only(top: 20, bottom: 6),
                        child: Row(
                          spacing: 6,
                          children: [
                            Transform.translate(
                              // The stroke, not its box, at the margin.
                              offset: const Offset(-4, 0),
                              child: HonuIcon(
                                HonuIcons.back,
                                size: 16,
                                color: c.textOnPlastic,
                              ),
                            ),
                            Flexible(
                              child: Text(
                                HonuText.label(eyebrow),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: HonuPhoneText.label.copyWith(
                                  color: c.textOnPlastic,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HonuPhoneText.title.copyWith(
                      fontSize: 28,
                      color: c.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(24, 4, 24, 16 + bottom),
              children: [
                for (final r in rows) ...[
                  if (r.heading case final heading?) PhoneMenuSection(heading),
                  PhoneMenuRow(
                    label: r.label,
                    danger: r.danger,
                    value: r.value.isEmpty ? null : r.value,
                    onTap: r.onSelect,
                    chosen: choice ? r.checked : null,
                    on: r.on,
                    trailing: r.on != null
                        ? phoneSwitch(c, on: r.on!)
                        : r.more
                        ? HonuIcon(
                            HonuIcons.chev,
                            size: 16,
                            color: c.textOnPlastic,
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
    );
  }
}
