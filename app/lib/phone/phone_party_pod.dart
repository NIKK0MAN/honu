// The watch party's pod on a phone (Figma M20b), at the bottom.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../features/player/party_pod.dart';
import 'phone_ui.dart';

class PhonePartyPod extends StatelessWidget {
  const PhonePartyPod({
    super.key,
    required this.party,
    required this.item,
    this.fold = 0,
    this.spread = 0,
  });
  final Party party;
  final MediaItem item;

  /// As the mini player's: the tab bar folded into it, then its buttons
  /// spacing out.
  final double fold, spread;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => PartyPod(
      party: party,
      item: item,
      fold: fold,
      spread: spread,
      wrap: (pod) => PhonePod(width: box.maxWidth, pod: pod),
    ),
  );
}
