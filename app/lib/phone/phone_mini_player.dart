// The music mini player on a phone (Figma M06): the TV's music pod at phone
// size above the tab bar. The circle is the album as a spinning disc; the
// pill has the song, its progress and previous / play-pause / next. A tap
// on the disc or the song opens Now Playing.
import 'package:material_ui/material_ui.dart';

import '../core/playback/music.dart';
import '../features/music/mini_player.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_now_playing.dart';
import 'phone_ui.dart';

class PhoneMiniPlayer extends StatefulWidget {
  const PhoneMiniPlayer({super.key, required this.music});
  final MusicPlayer music;

  @override
  State<PhoneMiniPlayer> createState() => _PhoneMiniPlayerState();
}

class _PhoneMiniPlayerState extends State<PhoneMiniPlayer>
    with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  final _discFocus = FocusNode(skipTraversal: true);

  @override
  void initState() {
    super.initState();
    widget.music.addListener(_changed);
    _changed();
  }

  void _changed() {
    if (widget.music.playing) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    widget.music.removeListener(_changed);
    _spin.dispose();
    _discFocus.dispose();
    super.dispose();
  }

  void _open() => openPhoneNowPlaying(context, widget.music);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.music,
    builder: (context, _) {
      final music = widget.music;
      final track = music.current;
      if (track == null) return const SizedBox();
      final c = context.colors;
      final total = music.value.duration.inMilliseconds;
      final tint = blurHashColour(track.artBlurHash);
      return LayoutBuilder(
        builder: (context, box) => PhonePod(
          width: box.maxWidth,
          pod: HonuPod(
            tint: tint,
            circle: SizedBox.square(
              dimension: 130,
              child: MusicDisc(
                music: music,
                remote: null,
                spin: _spin,
                focusNode: _discFocus,
                nested: false,
                onSelect: _open,
              ),
            ),
            content: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _open,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: HonuText.body.copyWith(
                              fontWeight: FontWeight.w500,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            HonuText.label(track.artist ?? ''),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: HonuText.labelStyle.copyWith(
                              color: c.textTertiary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: total == 0
                                  ? 0
                                  : (music.value.position.inMilliseconds /
                                            total)
                                        .clamp(0.0, 1.0),
                              minHeight: 4,
                              color: artAccent(context, tint),
                              backgroundColor: c.borderHairline,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                PodButton(
                  icon: HonuIcons.prev,
                  semanticLabel: 'Previous',
                  onPressed: music.previous,
                ),
                PodButton(
                  icon: music.playing ? HonuIcons.pause : HonuIcons.play,
                  semanticLabel: music.playing ? 'Pause' : 'Play',
                  onPressed: music.toggle,
                ),
                PodButton(
                  icon: HonuIcons.next,
                  semanticLabel: 'Next',
                  onPressed: music.next,
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
