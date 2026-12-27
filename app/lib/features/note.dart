// A short message, or a question before something can't be undone, in the
// sheet each layout uses.
import 'package:flutter/services.dart' show PlatformException;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../phone/phone_sort_sheet.dart';
import '../ui/icons.dart';
import '../ui/layout.dart';
import '../ui/message.dart';
import '../ui/sheet.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';

/// [eyebrow] (phones): what was being done, above [title].
Future<void> showNote(
  BuildContext context, {
  required String eyebrow,
  required String title,
  required String body,
  HonuIcons icon = HonuIcons.alert,
}) => phoneLayout
    ? showPhoneSheet<void>(
        context,
        (sheet) => PhoneSheet(
          eyebrow: eyebrow,
          title: title,
          children: [
            Text(
              body,
              style: HonuPhoneText.body.copyWith(
                color: sheet.colors.textSecondary,
              ),
            ),
          ],
        ),
      )
    : showHonuSheet<void>(
        context,
        HonuMessage(icon: icon, compact: true, title: title, body: body),
      );

/// Asks before something that can't be undone: true for [yes].
Future<bool> askFirst(
  BuildContext context, {
  required String eyebrow,
  required String title,
  required String body,
  required String yes,
}) async {
  final sure = phoneLayout
      ? await showPhoneSheet<bool>(
          context,
          (sheet) => PhoneSheet(
            eyebrow: eyebrow,
            title: title,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  body,
                  style: HonuPhoneText.body.copyWith(
                    color: sheet.colors.textSecondary,
                  ),
                ),
              ),
              PhoneMenuRow(
                icon: HonuIcons.del,
                label: yes,
                danger: true,
                onTap: () => Navigator.of(sheet).pop(true),
              ),
              PhoneMenuRow(
                icon: HonuIcons.back,
                label: 'Keep it',
                onTap: () => Navigator.of(sheet).pop(false),
              ),
            ],
          ),
        )
      : await showHonuSheet<bool>(
          context,
          Builder(
            builder: (sheet) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                HonuSheetHeader(eyebrow: eyebrow, title: title),
                Text(
                  body,
                  style: HonuText.bodySmall.copyWith(
                    color: sheet.colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                HonuSheetRow(
                  label: yes,
                  icon: HonuIcons.del,
                  danger: true,
                  onSelect: () => Navigator.of(sheet).pop(true),
                ),
                // A remote's first stop is the safe one.
                HonuSheetRow(
                  label: 'Keep it',
                  icon: HonuIcons.back,
                  autofocus: true,
                  onSelect: () => Navigator.of(sheet).pop(false),
                ),
              ],
            ),
          ),
        );
  return sure == true;
}

const privacyPage = 'privacy.md', helpPage = 'help.md';

/// A page of Honu's own ([privacyPage], [helpPage]), in the browser.
Future<void> openHonuPage(BuildContext context, String page) async {
  final url = 'https://github.com/NIKK0MAN/honu/blob/main/docs/$page';
  try {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      return;
    }
  } on PlatformException {
    // No browser: say where it is instead.
  }
  if (!context.mounted) return;
  await showNote(
    context,
    eyebrow: 'About',
    title: 'Couldn’t open the browser',
    body: 'The page is at $url',
  );
}
