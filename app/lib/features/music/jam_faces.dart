// A jam's people, sitting on a pod (Figma 11j, 11m): the host
// first, then guests; nothing outside a jam.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/devices.dart';
import '../../core/playback/jams.dart';
import '../../core/playback/parties.dart';
import '../../phone/phone_sort_sheet.dart'
    show PhoneMenuRow, PhoneSheet, showPhoneSheet;
import '../../ui/layout.dart' show phoneLayout;
import '../../ui/nav.dart';
import '../../ui/pod.dart' show podPerchSize, podPerchStep;
import '../../ui/sheet.dart' show HonuSheetHeader, HonuSheetRow, showHonuSheet;
import '../../ui/user_face.dart';
import '../player/party_sheet.dart';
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

/// Up to [_podMost] of [people] on a pod; more, and "+N" in the last's place
/// opens [everyone].
Widget _podFaces(
  BuildContext context,
  Jellyfin jf,
  List<({String id, String name})> people,
  VoidCallback everyone,
) {
  final shown = people
      .take(people.length > _podMost ? _podMost - 1 : _podMost)
      .toList();
  final more = people.length - shown.length;
  return HonuAvatarStack(
    diameter: podPerchSize,
    overlap: podPerchSize - podPerchStep,
    onOpen: (k) =>
        k < shown.length ? openProfile(context, jf, shown[k].id) : everyone(),
    avatars: [
      for (final p in shown)
        HonuAvatar(
          name: p.name,
          diameter: podPerchSize,
          image: UserFace(
            url: jf.userImageUrl(p.id, maxWidth: 120),
            headers: jf.headers,
            name: p.name,
          ),
        ),
      if (more > 0)
        HonuAvatar(
          name: '$more more people',
          diameter: podPerchSize,
          image: MoreFace(more),
        ),
    ],
  );
}

/// Everyone in the jam, a guest's list too: a name opens their profile.
void _jamPeople(
  BuildContext context,
  Jellyfin jf,
  List<({String id, String name})> people,
) {
  const eyebrow = 'Listening together';
  final title = 'Jam · ${people.length} people';
  void open(BuildContext sheet, String id) {
    Navigator.of(sheet).pop();
    openProfile(context, jf, id);
  }

  if (phoneLayout) {
    showPhoneSheet<void>(
      context,
      (sheet) => PhoneSheet(
        eyebrow: eyebrow,
        title: title,
        children: [
          for (final (i, p) in people.indexed)
            PhoneMenuRow(
              label: p.name,
              leading: friendFace(p.id, p.name, size: 28),
              value: i == 0 ? 'Host' : null,
              onTap: () => open(sheet, p.id),
            ),
        ],
      ),
    );
    return;
  }
  showHonuSheet<void>(
    context,
    Builder(
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          HonuSheetHeader(eyebrow: eyebrow, title: title),
          const SizedBox(height: 8),
          for (final (i, p) in people.indexed)
            HonuSheetRow(
              label: p.name,
              picture: friendFace(p.id, p.name),
              value: i == 0 ? 'Host' : '',
              autofocus: i == 0,
              onSelect: () => open(sheet, p.id),
            ),
        ],
      ),
    ),
  );
}

/// How many fit on a pod, clear of its circle and most of the pill's top.
const _podMost = 4;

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
        : math.min(_podMost, 1 + jam.members.length);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: jams,
    builder: (context, _) {
      final jam = jams.current, jf = devices.jellyfin;
      if (jam == null || jf == null) return const SizedBox.shrink();
      final people = [(id: jam.hostId, name: jam.hostName), ...jam.members];
      final over = navigator?.currentContext ?? context;
      return _podFaces(over, jf, people, () => _jamPeople(over, jf, people));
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
        : math.min(_podMost, party.people);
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
      return _podFaces(
        context,
        jf,
        people,
        () => showPartySheet(context, onStart: (_) async => null),
      );
    },
  );
}
