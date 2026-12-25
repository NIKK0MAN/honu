// A short message that needs no answer, in the sheet each layout uses.
import 'package:material_ui/material_ui.dart';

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
