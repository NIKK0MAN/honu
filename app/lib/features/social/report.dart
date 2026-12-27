// Report or block someone (Figma M26): from their page, or from an open
// review. A report goes to whoever runs the server (Jellyfin's dashboard,
// Alerts); a blocked person and you no longer see each other.
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../phone/phone_sort_sheet.dart'
    show PhoneMenuRow, PhoneSheet, showPhoneSheet;
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/sheet.dart';
import '../note.dart';
import 'social.dart';

enum _Do { report, block, delete }

/// Asks what to do about [name] ([id]): their review of [item], or (null)
/// them. True when something changed, so the page can catch up.
Future<bool> reportOrBlock(
  BuildContext context,
  Social social, {
  required String id,
  required String name,
  MediaItem? item,
}) async {
  final jf = social.jellyfin;
  final what = await _ask<_Do>(context, name, 'Report or block', [
    // Reports come to an admin, who can delete it instead.
    if (item == null || !social.admin)
      (
        _Do.report,
        item == null ? 'Report $name' : 'Report this review',
        HonuIcons.alert,
        false,
      ),
    (_Do.block, 'Block $name', HonuIcons.del, true),
    if (item != null && social.admin)
      (_Do.delete, 'Delete this review', HonuIcons.del, true),
  ]);
  if (what == null || !context.mounted) return false;
  if (what == _Do.delete &&
      !(await askFirst(
        context,
        eyebrow: name,
        title: 'Delete this review?',
        body: 'It goes for everyone, and can’t be undone.',
        yes: 'Delete it',
      ))) {
    return false;
  }
  String? why;
  if (what == _Do.report && context.mounted) {
    why = await _ask<String>(context, 'Report $name', 'What’s wrong?', [
      for (final reason in const [
        'Bullying or threats',
        'Hateful',
        'Sexual or violent',
        'Spam or something else',
      ])
        (reason, reason, null, false),
    ]);
    if (why == null) return false;
  }
  try {
    await switch (what) {
      _Do.report => jf.report(id, why!, itemId: item?.id),
      _Do.block => social.block(id),
      _Do.delete => jf.deleteReview(item!.id, userId: id),
    };
  } on JellyfinException catch (e) {
    if (context.mounted) {
      await showNote(
        context,
        eyebrow: name,
        title: 'That didn’t work',
        body: e.tooMany
            ? 'You’ve sent a lot of reports today. Try again tomorrow, or '
                  'block them.'
            : 'The server didn’t answer. Try again in a moment.',
      );
    }
    return false;
  }
  if (context.mounted && what != _Do.delete) {
    await showNote(
      context,
      icon: HonuIcons.check,
      eyebrow: name,
      title: what == _Do.report ? 'Reported' : 'Blocked',
      body: what == _Do.report
          ? 'The person who runs your server can see your report'
                '${item == null ? '.' : ', and this review is hidden from you.'}'
          : 'You and $name no longer see each other in Honu. Undo it in '
                'Settings, under Profile.',
    );
  }
  return true;
}

/// A tray (phone) or sheet of choices; null when closed without one.
Future<T?> _ask<T>(
  BuildContext context,
  String eyebrow,
  String title,
  List<(T, String, HonuIcons?, bool danger)> choices,
) => phoneLayout
    ? showPhoneSheet<T>(
        context,
        (sheet) => PhoneSheet(
          eyebrow: eyebrow,
          title: title,
          children: [
            for (final (value, label, icon, danger) in choices)
              PhoneMenuRow(
                icon: icon,
                label: label,
                danger: danger,
                onTap: () => Navigator.of(sheet).pop(value),
              ),
          ],
        ),
      )
    : showHonuSheet<T>(
        context,
        Builder(
          builder: (sheet) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              HonuSheetHeader(eyebrow: eyebrow, title: title),
              const SizedBox(height: 8),
              for (final (i, (value, label, icon, danger)) in choices.indexed)
                HonuSheetRow(
                  label: label,
                  icon: icon,
                  danger: danger,
                  autofocus: i == 0,
                  onSelect: () => Navigator.of(sheet).pop(value),
                ),
            ],
          ),
        ),
      );
