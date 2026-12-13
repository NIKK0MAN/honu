// A watch party you're in with the player closed (Figma M20b): the mini
// player's place holds the party. The circle is the video's poster, the
// party's people nest on the pill (as a jam's on the TV's mini player and
// avatars on an open status pod); Rejoin opens the player where the group
// is, Leave (the host: End) is out of it.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/devices.dart';
import '../core/playback/parties.dart';
import '../features/music/jam_faces.dart';
import '../ui/blurhash.dart';
import '../ui/controls.dart';
import '../ui/marquee.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_ui.dart';

class PhonePartyPod extends StatefulWidget {
  const PhonePartyPod({super.key, required this.party, required this.item});
  final Party party;
  final MediaItem item;

  @override
  State<PhonePartyPod> createState() => _PhonePartyPodState();
}

class _PhonePartyPodState extends State<PhonePartyPod> {
  // The group's place moves on while it plays.
  late final Timer _tick = Timer.periodic(
    const Duration(seconds: 1),
    (_) => parties.groupPlaying ? setState(() {}) : null,
  );

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final party = widget.party, item = widget.item;
    final hosting = party == parties.hosting;
    final jf = devices.jellyfin;
    final poster = item.poster;
    final tint = blurHashColour(poster == null ? null : item.blurHash(poster));
    final total = item.runtime.inMilliseconds;
    return LayoutBuilder(
      builder: (context, box) => PhonePod(
        width: box.maxWidth,
        pod: HonuPod(
          tint: tint,
          disc: false,
          nest: const PartyFaces(),
          nestCount: () => PartyFaces.count,
          nestChanges: parties,
          circle: Semantics(
            button: true,
            label: 'Rejoin the watch party',
            child: GestureDetector(
              onTap: parties.rejoin,
              child: SizedBox.square(
                dimension: 130,
                child: ClipOval(
                  child: ColoredBox(
                    color: c.surfaceGlass,
                    child: poster == null || jf == null
                        ? null
                        : HonuImage(
                            url: jf.imageUrl(poster, maxWidth: 300),
                            headers: jf.headers,
                            width: 300,
                            blurHash: item.blurHash(poster),
                          ),
                  ),
                ),
              ),
            ),
          ),
          content: Row(
            spacing: 8,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        party.title.isEmpty ? item.name : party.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: HonuText.body.copyWith(
                          fontWeight: FontWeight.w500,
                          color: c.textPrimary,
                        ),
                      ),
                      // As a jam's line on the TV's mini player.
                      // Scrolls through when it doesn't fit, as the TV's.
                      HonuMarquee(
                        HonuText.label(
                          'Watch party · ${party.people} '
                          '${party.people == 1 ? 'person' : 'people'}',
                        ),
                        active: true,
                        pace: 24,
                        hold: 3,
                        align: TextAlign.start,
                        style: HonuText.labelStyle.copyWith(
                          color: c.accentSage,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: total == 0
                              ? 0
                              : (parties.at.inMilliseconds / total).clamp(
                                  0.0,
                                  1.0,
                                ),
                          minHeight: 4,
                          color: artAccent(context, tint),
                          backgroundColor: c.borderHairline,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              HonuButton(
                label: 'Rejoin',
                size: HonuButtonSize.small,
                onPressed: parties.rejoin,
              ),
              HonuButton(
                label: hosting ? 'End' : 'Leave',
                size: HonuButtonSize.small,
                onPressed: hosting ? parties.end : parties.leave,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
