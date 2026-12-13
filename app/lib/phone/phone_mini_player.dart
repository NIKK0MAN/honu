// The music mini player on a phone (Figma M06): the TV's music pod at phone
// size above the tab bar. The circle is the album as a spinning disc; the
// pill has the song, its progress and previous / play-pause / next. A tap
// on the disc or the song opens Now Playing.
import 'package:material_ui/material_ui.dart';

import '../core/playback/music.dart';
import '../core/playback/remote_film.dart';
import '../features/music/mini_player.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_now_playing.dart';
import 'phone_ui.dart';

/// The music the mini player shows (the shell's pick: this phone's, or
/// another device's), for the disc on other pages' pods.
final phoneMiniMusic = ValueNotifier<MusicPlayer?>(null);

class PhoneMiniPlayer extends StatefulWidget {
  const PhoneMiniPlayer({super.key, required this.music});
  final MusicPlayer music;

  @override
  State<PhoneMiniPlayer> createState() => _PhoneMiniPlayerState();
}

class _PhoneMiniPlayerState extends State<PhoneMiniPlayer> {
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
      // A film on the box: this pod is its remote (Figma M09).
      final film = music is RemoteFilm ? music : null;
      return LayoutBuilder(
        builder: (context, box) => PhonePod(
          width: box.maxWidth,
          pod: HonuPod(
            tint: tint,
            circle: SizedBox.square(
              dimension: 130,
              child: PhoneMiniDisc(music: music),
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
                            film != null ? track.title : track.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: HonuText.body.copyWith(
                              fontWeight: FontWeight.w500,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            HonuText.label(
                              film != null
                                  ? 'On ${film.deviceName ?? 'the TV'}'
                                  : track.artist ?? '',
                            ),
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
                  icon: film != null ? HonuIcons.rw : HonuIcons.prev,
                  semanticLabel: film != null ? 'Back 10 seconds' : 'Previous',
                  onPressed: music.previous,
                ),
                PodButton(
                  icon: music.playing ? HonuIcons.pause : HonuIcons.play,
                  semanticLabel: music.playing ? 'Pause' : 'Play',
                  onPressed: music.toggle,
                ),
                PodButton(
                  icon: film != null ? HonuIcons.ff : HonuIcons.next,
                  semanticLabel: film != null ? 'On 10 seconds' : 'Next',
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

/// A film's circle: its poster, plain (no record grooves), still.
class _Poster extends StatelessWidget {
  const _Poster({required this.film, required this.onTap});
  final RemoteFilm film;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final track = film.current!, jf = film.jellyfin, cover = track.cover;
    return Semantics(
      button: true,
      label: 'Open the remote',
      child: GestureDetector(
        onTap: onTap,
        child: ClipOval(
          child: ColoredBox(
            color: context.colors.surfaceGlass,
            child: cover == null || jf == null
                ? null
                : HonuImage(
                    url: jf.imageUrl(cover, maxWidth: 300),
                    headers: jf.headers,
                    width: 300,
                    blurHash: track.blurHash(cover),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The mini player's circle: the album as a spinning disc (a film on the
/// box: its poster, still). The same disc sits on other pages' pods
/// ([PhonePod.nest]) and flies between them. A tap opens Now Playing.
class PhoneMiniDisc extends StatefulWidget {
  const PhoneMiniDisc({super.key, required this.music, this.nested = false});
  final MusicPlayer music;

  /// Perched on a page's pod.
  final bool nested;

  @override
  State<PhoneMiniDisc> createState() => _PhoneMiniDiscState();
}

class _PhoneMiniDiscState extends State<PhoneMiniDisc>
    with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  final _focus = FocusNode(skipTraversal: true);

  @override
  void initState() {
    super.initState();
    widget.music.addListener(_changed);
    _changed();
  }

  @override
  void didUpdateWidget(PhoneMiniDisc old) {
    super.didUpdateWidget(old);
    if (old.music == widget.music) return;
    old.music.removeListener(_changed);
    widget.music.addListener(_changed);
    _changed();
  }

  void _changed() {
    // A film's poster stays still; only a record spins.
    if (widget.music.playing && widget.music is! RemoteFilm) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    widget.music.removeListener(_changed);
    _spin.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _open() => openPhoneNowPlaying(context, widget.music);

  @override
  Widget build(BuildContext context) {
    final music = widget.music;
    return Hero(
      tag: phoneMiniMusic,
      child: music is RemoteFilm
          ? _Poster(film: music, onTap: _open)
          : MusicDisc(
              music: music,
              remote: null,
              spin: _spin,
              focusNode: _focus,
              nested: widget.nested,
              onSelect: _open,
            ),
    );
  }
}
