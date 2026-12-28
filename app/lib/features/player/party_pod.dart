// A watch party you're in with the player closed (Figma M20b): the mini
// player's place holds the party (the phone's above its tab bar; the
// TV's and desktop's in the bottom lane). The circle is the video's poster, the
// party's people nest on the pill (as a jam's on the TV's mini player and
// avatars on an open status pod); Rejoin opens the player where the group
// is, Leave (the host: End) is out of it.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/devices.dart';
import '../../core/playback/parties.dart';
import '../music/jam_faces.dart';
import '../../ui/blurhash.dart';
import '../../ui/controls.dart';
import '../../ui/marquee.dart';
import '../../ui/pod.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';

/// Rejoin on the TV's and desktop's party pod: Home focuses it when the
/// party's player closes, and the jump to the pod (R3, P) lands there.
final partyRejoin = FocusNode(debugLabel: 'party rejoin');

class PartyPod extends StatefulWidget {
  const PartyPod({
    super.key,
    required this.party,
    required this.item,
    this.wrap,
    this.rejoinFocus,
    this.fold = 0,
    this.spread = 0,
  });
  final Party party;
  final MediaItem item;

  /// Fits the pod to its place (a phone's width).
  final Widget Function(HonuPod pod)? wrap;

  /// The phone's tab bar folded into the pod (1): only the buttons stay, and
  /// then space out ([spread]).
  final double fold, spread;

  /// Rejoin's focus (the TV's jump to the pod lands there).
  final FocusNode? rejoinFocus;

  @override
  State<PartyPod> createState() => _PartyPodState();
}

class _PartyPodState extends State<PartyPod> {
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
    final fold = widget.fold;
    final pod = HonuPod(
      tint: tint,
      tail: fold,
      disc: false,
      nest: foldedFaces(fold, const PartyFaces()),
      nestCount: () => fold > 0 ? 0 : PartyFaces.count,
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
        children: [
          // Folding, the room left of the buttons is shared out to both
          // sides, so they glide to the pill's middle (as the mini player's).
          Expanded(
            flex: 1000 - (500 * fold).round(),
            child: ExcludeSemantics(
              excluding: fold > 0,
              child: Opacity(
                opacity: (1 - fold * 2).clamp(0.0, 1.0),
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
                      // Scrolls through when it doesn't fit, as the TV's.
                      HonuMarquee(
                        HonuText.label(
                          'Watch party · ${party.people} '
                          '${party.people == 1 ? 'person' : 'people'}',
                        ),
                        active: true,
                        times: 3, // (then the battery rests)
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
                          backgroundColor: c.track,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SizedBox(width: 8 * (1 - fold)),
          HonuButton(
            label: 'Rejoin',
            size: HonuButtonSize.small,
            focusNode: widget.rejoinFocus,
            onPressed: parties.rejoin,
          ),
          SizedBox(width: 8 + 8 * widget.spread),
          HonuButton(
            label: hosting ? 'End' : 'Leave',
            size: HonuButtonSize.small,
            onPressed: hosting ? parties.end : parties.leave,
          ),
          if (fold > 0) Spacer(flex: (500 * fold).ceil()),
        ],
      ),
    );
    return widget.wrap?.call(pod) ?? pod;
  }
}
