// The watch party's pod on a phone (Figma M20b), at the bottom.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../features/player/party_pod.dart';
import 'phone_ui.dart';

class PhonePartyPod extends StatelessWidget {
  const PhonePartyPod({super.key, required this.party, required this.item});
  final Party party;
  final MediaItem item;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => PartyPod(
      party: party,
      item: item,
      wrap: (pod) => PhonePod(
        width: box.maxWidth,
        fullWidth: MediaQuery.sizeOf(context).width - 48,
        pod: pod,
      ),
    ),
  );
}
