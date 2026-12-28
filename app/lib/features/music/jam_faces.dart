// A jam's people, sitting on a pod (Figma 11j, 11m): the host
// first, then guests; nothing outside a jam.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/devices.dart';
import '../../core/playback/jams.dart';
import '../../core/playback/parties.dart';
import '../../ui/nav.dart';
import '../../ui/pod.dart' show podPerchSize, podPerchStep;
import '../../ui/user_face.dart';
import '../social/friend_page.dart';

/// [faces] on a pod the phone's tab bar folds into ([fold], 0 to 1): there's
/// no room for them there, so they go first.
Widget foldedFaces(double fold, Widget faces) => IgnorePointer(
  ignoring: fold > 0,
  child: ExcludeSemantics(
    excluding: fold > 0,
    child: Opacity(opacity: (1 - fold * 5).clamp(0.0, 1.0), child: faces),
  ),
);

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
        diameter: podPerchSize,
        overlap: podPerchSize - podPerchStep,
        onOpen: (k) =>
            openProfile(navigator?.currentContext ?? context, jf, people[k].id),
        avatars: [
          for (final p in people.take(4))
            HonuAvatar(
              name: p.name,
              diameter: podPerchSize,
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

/// A watch party's people on its pod, as a jam's: the host first, then
/// guests; nothing outside a party.
class PartyFaces extends StatelessWidget {
  const PartyFaces({super.key});

  static int get count {
    final party = parties.current;
    return party == null || devices.jellyfin == null
        ? 0
        : math.min(4, party.people);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: parties,
    builder: (context, _) {
      final party = parties.current, jf = devices.jellyfin;
      if (party == null || jf == null) return const SizedBox.shrink();
      final people = [
        (id: party.hostId, name: party.hostName),
        ...party.members,
      ];
      return HonuAvatarStack(
        diameter: podPerchSize,
        overlap: podPerchSize - podPerchStep,
        onOpen: (k) => openProfile(context, jf, people[k].id),
        avatars: [
          for (final p in people.take(4))
            HonuAvatar(
              name: p.name,
              diameter: podPerchSize,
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
