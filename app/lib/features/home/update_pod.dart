// The update pod (Figma 04b, in today's plastic): "Update ready, restart to
// apply" in Home's bottom-centre lane once a newer Honu has downloaded. It
// waits while music plays (the mini player has the lane), and nothing
// happens until Restart is pressed, so it never interrupts anything.
// Placed by Home in the lane (where the mini player sits).
import 'package:material_ui/material_ui.dart';

import '../../core/playback/devices.dart';
import '../../core/playback/music.dart';
import '../../core/updates.dart';
import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/marquee.dart';
import '../../ui/pod.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';

class UpdatePod extends StatelessWidget {
  const UpdatePod({super.key, required this.music});

  final MusicPlayer? music;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([updateReady, music, devices]),
    builder: (context, _) {
      final update = updateReady.value;
      // The lane is the mini player's while there's music here or elsewhere.
      final busy = (music?.active ?? false) || devices.elsewhere != null;
      if (update == null || busy) return const SizedBox.shrink();
      return HonuPod(
        circle: PodCircleButton(
          icon: HonuIcons.download,
          semanticLabel: 'Restart to update to Honu ${update.version}',
          onPressed: restartToUpdate,
        ),
        content: Row(
          spacing: 12,
          children: [
            Expanded(
              // Close to the neck (the line is long for the pill); it slides
              // along if it still doesn't fit.
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: HonuMarquee(
                  'Update ready, restart to apply',
                  active: true,
                  align: TextAlign.start,
                  style: HonuText.bodySmall.copyWith(
                    color: context.colors.textPrimary,
                  ),
                ),
              ),
            ),
            HonuButton(
              label: 'Restart',
              size: HonuButtonSize.small,
              onPressed: restartToUpdate,
            ),
          ],
        ),
      );
    },
  );
}
