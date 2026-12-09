// A jam's people, sitting on a pod (PRD MU-8, Figma 11j, 11m): the host
// first, then guests; nothing outside a jam.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/playback/devices.dart';
import '../../core/playback/jams.dart';
import '../../ui/nav.dart';
import '../../ui/user_face.dart';
import '../social/friend_page.dart';

class JamFaces extends StatelessWidget {
  const JamFaces({super.key, this.navigator});

  /// Where profiles open, for faces outside the pages (the mini player
  /// sits over the navigator, so it isn't found from here).
  final GlobalKey<NavigatorState>? navigator;

  /// How many faces show (the pod grows a perch for each).
  static int get count {
    final jam = jams.current;
    return jam == null || devices.jellyfin == null
        ? 0
        : math.min(4, 1 + jam.members.length);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: jams,
    builder: (context, _) {
      final jam = jams.current, jf = devices.jellyfin;
      if (jam == null || jf == null) return const SizedBox.shrink();
      final people = [(id: jam.hostId, name: jam.hostName), ...jam.members];
      return HonuAvatarStack(
        diameter: 56,
        overlap: -4,
        onOpen: (k) =>
            openProfile(navigator?.currentContext ?? context, jf, people[k].id),
        avatars: [
          for (final p in people.take(4))
            HonuAvatar(
              name: p.name,
              diameter: 56,
              image: UserFace(
                url: jf.userImageUrl(p.id, maxWidth: 120),
                headers: jf.headers,
                name: p.name,
              ),
            ),
        ],
      );
    },
  );
}
