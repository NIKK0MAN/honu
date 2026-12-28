// Who's watching along, at the player's top right (Figma 09b), and who just
// left: their face stays a moment beside a line that says so, then slips out.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/parties.dart';
import '../../ui/nav.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../../ui/user_face.dart';
import '../social/friend_page.dart';
import 'video_parts.dart' show legibleShadows;

class PartyCorner extends StatefulWidget {
  const PartyCorner({
    super.key,
    required this.jellyfin,
    required this.width,
    required this.onLeft,
  });

  final Jellyfin jellyfin;

  /// The most room it may take: with less, fewer faces.
  final double width;

  /// Someone left: the controls come up to show it.
  final VoidCallback onLeft;

  @override
  State<PartyCorner> createState() => _PartyCornerState();
}

class _PartyCornerState extends State<PartyCorner>
    with SingleTickerProviderStateMixin {
  late final StreamSubscription<PartyLeft> _sub;
  PartyLeft? _gone;

  late final _time = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
    // It's how long the line can be read, not only a movement.
    animationBehavior: AnimationBehavior.preserve,
  );

  /// Stays for three seconds, then goes.
  late final _stay = ReverseAnimation(
    CurvedAnimation(
      parent: _time,
      curve: const Interval(0.85, 1, curve: Curves.easeInOutCubic),
    ),
  );

  @override
  void initState() {
    super.initState();
    _time.addStatusListener((s) {
      if (s.isCompleted) setState(() => _gone = null);
    });
    _sub = parties.left.listen((gone) {
      setState(() => _gone = gone);
      _time.forward(from: 0);
      widget.onLeft();
    });
  }

  @override
  void dispose() {
    _sub.cancel();
    _time.dispose();
    super.dispose();
  }

  Widget _faces(List<({String id, String name})> people) => HonuAvatarStack(
    diameter: 48,
    overlap: -18,
    beads: true,
    onOpen: (k) => openProfile(context, widget.jellyfin, people[k].id),
    avatars: [
      for (final p in people)
        HonuAvatar(
          name: p.name,
          diameter: 48,
          image: UserFace(
            url: widget.jellyfin.userImageUrl(p.id, maxWidth: 120),
            headers: widget.jellyfin.headers,
            name: p.name,
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final party = parties.current, gone = _gone;
    if (party == null && gone == null) return const SizedBox();
    final line = switch (gone) {
      null => '${party!.people} watching',
      (people: _, ended: true) => 'The party ended',
      (people: [final one], ended: _) => '${one.name} left the party',
      (:final people, ended: _) => '${people.length} people left the party',
    };
    // A narrow window: the line goes under the faces.
    final narrow = widget.width < 240;
    // Beads are 64 wide, 2 apart; beside them the line keeps at least 172
    // (two lines for a leaver).
    final room = ((widget.width - (narrow ? 0 : 14 + 172)) / 66).floor().clamp(
      1,
      5,
    );
    final leaving = gone == null ? 0 : 1;
    final says = Semantics(
      liveRegion: gone != null,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        layoutBuilder: (now, before) =>
            Stack(alignment: Alignment.topRight, children: [...before, ?now]),
        child: Text(
          HonuText.label(line),
          key: ValueKey(line),
          maxLines: narrow ? 3 : 2,
          textAlign: TextAlign.right,
          overflow: TextOverflow.ellipsis,
          style: HonuText.labelStyle.copyWith(
            color: context.colors.textPrimary,
            shadows: legibleShadows,
          ),
        ),
      ),
    );
    final faces = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (party != null && room > leaving)
          _faces(
            [
              (id: party.hostId, name: party.hostName),
              ...party.members,
            ].take(room - leaving).toList(),
          ),
        if (gone != null)
          // Shrinks away, and the others close up.
          AnimatedBuilder(
            animation: _stay,
            builder: (context, child) => Align(
              widthFactor: _stay.value,
              child: Transform.scale(scale: _stay.value, child: child),
            ),
            child: FadeTransition(
              opacity: _stay,
              child: Padding(
                padding: EdgeInsets.only(
                  left: party != null && room > leaving ? 2 : 0,
                ),
                child: _faces([gone.people.first]),
              ),
            ),
          ),
      ],
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: widget.width),
      child: narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 6,
              children: [faces, says],
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 14,
              children: [
                Flexible(child: says),
                faces,
              ],
            ),
    );
  }
}
