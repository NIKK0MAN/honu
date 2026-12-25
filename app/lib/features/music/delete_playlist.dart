// Delete playlist (Figma M22h): only its owner, from the playlist's menu.
// Asks first, as it goes for everyone it's shared with; its songs stay.
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../phone/phone_sort_sheet.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/sheet.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';

/// Asks, then deletes [playlist]: true once it's gone.
Future<bool> confirmDeletePlaylist(
  BuildContext context,
  Jellyfin jf,
  MediaItem playlist,
) async {
  final why =
      '${playlist.name} goes for everyone it’s shared with. '
      'Its songs stay in your library.';
  final yes = phoneLayout
      ? await showPhoneSheet<bool>(
          context,
          (sheet) => PhoneSheet(
            eyebrow: 'Delete playlist',
            title: playlist.name,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  why,
                  style: HonuPhoneText.body.copyWith(
                    color: sheet.colors.textSecondary,
                  ),
                ),
              ),
              PhoneMenuRow(
                icon: HonuIcons.del,
                label: 'Delete playlist',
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
                HonuSheetHeader(
                  eyebrow: 'Delete playlist',
                  title: playlist.name,
                ),
                Text(
                  why,
                  style: HonuText.bodySmall.copyWith(
                    color: sheet.colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                HonuSheetRow(
                  label: 'Delete playlist',
                  icon: HonuIcons.del,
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
  if (yes != true) return false;
  try {
    await jf.deletePlaylist(playlist.id);
    return true;
  } on JellyfinException {
    return false;
  }
}
