// Figma M01: Home's top right — online friends' avatars in small plastic
// beads, then yours, bigger. Yours opens your status (M01b): the four
// statuses, and Downloads.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../features/social/social.dart';
import '../ui/nav.dart';
import '../ui/theme.dart';
import '../ui/user_face.dart';
import 'phone_downloads.dart';
import 'phone_sort_sheet.dart';
import 'phone_ui.dart';

class PhoneAvatars extends StatelessWidget {
  const PhoneAvatars({super.key, required this.jellyfin});
  final Jellyfin jellyfin;

  static const _friend = 40.0; // its bead
  static const _shown = 3; // more would crowd the search button

  Widget _face(String id, String name, HonuStatus? status, double size) =>
      HonuAvatar(
        name: name,
        status: status,
        diameter: size,
        image: UserFace(
          url: jellyfin.userImageUrl(id, maxWidth: 160),
          headers: jellyfin.headers,
          name: name,
        ),
      );

  void _status(BuildContext context, Social? social) {
    final mine = social?.mine;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: context.colors.overlayDim,
      builder: (sheet) => PhoneSheet(
        eyebrow: jellyfin.userName ?? 'You',
        title: 'Your status',
        children: [
          if (social != null && social.available)
            for (final (s, label) in [
              (HonuStatus.online, 'Online'),
              (HonuStatus.away, 'Away'),
              (HonuStatus.doNotDisturb, 'Do not disturb'),
              (HonuStatus.invisible, 'Invisible'),
            ])
              PhoneSheetRow(
                label: label,
                chosen: s == mine,
                onTap: () {
                  Navigator.of(sheet).pop();
                  social.setStatus(s);
                },
              ),
          PhoneSheetRow(
            label: 'Downloads',
            chosen: false,
            onTap: () {
              Navigator.of(sheet).pop();
              openPhoneDownloads(context, jellyfin);
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final social = Social.current;
    return ListenableBuilder(
      listenable: social ?? const AlwaysStoppedAnimation(0),
      builder: (context, _) {
        final friends = (social?.available ?? false)
            ? social!.online.take(_shown).toList()
            : const <Friend>[];
        final me = jellyfin.userId ?? '';
        return Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 2,
          children: [
            for (final f in friends)
              PhonePlastic(
                size: const Size.square(_friend),
                child: _face(f.id, f.name, f.status, _friend * 3 / 4),
              ),
            Semantics(
              button: true,
              label: 'Your status and downloads',
              child: GestureDetector(
                onTap: () => _status(context, social),
                child: PhonePlastic(
                  size: const Size.square(phoneControl),
                  child: _face(
                    me,
                    jellyfin.userName ?? '',
                    social?.available ?? false ? social!.mine : null,
                    phoneControlFace,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
