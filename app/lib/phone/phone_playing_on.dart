// Playing on, on a phone (PRD MU-7, MU-8): the TV's menu of where the music
// plays (this phone and your other devices, a check where it is; picking
// one moves it there; Start a jam, or the jam's people) in a phone sheet.
import 'package:material_ui/material_ui.dart';

import '../core/playback/devices.dart';
import '../core/playback/jams.dart';
import '../core/playback/music.dart';
import '../features/music/playing_on.dart';
import '../ui/theme.dart';
import 'phone_sort_sheet.dart';

/// [music]: this phone's music (not another device's).
Future<void> showPhonePlayingOn(BuildContext context, MusicPlayer music) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: context.colors.overlayDim,
      builder: (sheet) => ListenableBuilder(
        // Devices come and go, and the music moves, while it's open.
        listenable: Listenable.merge([devices, jams, music]),
        builder: (_, _) => PhoneSheet(
          eyebrow: 'Music',
          title: playingOnTitle(),
          children: [
            for (final row in playingOnRows(
              // Sheets it opens (the jam's) open over the page, not this.
              context,
              music: music,
              onClose: () => Navigator.of(sheet).pop(),
            ))
              PhoneSheetRow(
                label: row.label,
                value: row.value,
                chosen: row.checked,
                onTap: row.onSelect,
              ),
          ],
        ),
      ),
    );

/// A phone sheet of plain rows ([label], what it does); a row closes it.
Future<void> showPhoneRows(
  BuildContext context, {
  required String eyebrow,
  required String title,
  required List<(String, VoidCallback)> rows,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  barrierColor: context.colors.overlayDim,
  builder: (sheet) => PhoneSheet(
    eyebrow: eyebrow,
    title: title,
    children: [
      for (final (label, onTap) in rows)
        PhoneSheetRow(
          label: label,
          chosen: false,
          onTap: () {
            Navigator.of(sheet).pop();
            onTap();
          },
        ),
    ],
  ),
);
