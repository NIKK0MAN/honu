// The music mini player on a phone (Figma M06): the TV's music pod at phone
// size at the bottom. The circle is the album as a spinning disc; the
// pill has the song, its progress and previous / play-pause / next. A tap
// on the disc or the song opens Now Playing.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/devices.dart';
import '../core/playback/jams.dart';
import '../core/playback/music.dart';
import '../core/playback/remote_film.dart';
import '../core/playback/remote_music.dart';
import '../features/music/jam_faces.dart';
import '../features/music/mini_player.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/paced_ticker.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_now_playing.dart';
import 'phone_ui.dart';

/// The music the mini player shows (the shell's pick: this phone's, or
/// another device's), for the disc on other pages' pods.
final phoneMiniMusic = ValueNotifier<MusicPlayer?>(null);

class PhoneMiniPlayer extends StatefulWidget {
  const PhoneMiniPlayer({
    super.key,
    required this.music,
    this.fold = 0,
    this.spread = 0,
  });
  final MusicPlayer music;

  /// The tab bar folded into the pod (1): a circle grown out of the pill's
  /// right end holds it, the song giving way to just the buttons.
  final double fold;

  /// Then the buttons, already in the shorter pill's middle, spacing out
  /// to fill it (1).
  final double spread;

  @override
  State<PhoneMiniPlayer> createState() => _PhoneMiniPlayerState();
}

class _PhoneMiniPlayerState extends State<PhoneMiniPlayer> {
  void _open() => openPhoneNowPlaying(context, widget.music);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.music.changes, // not its clock
    builder: (context, _) {
      final music = widget.music;
      final track = music.current;
      if (track == null) return const SizedBox();
      final c = context.colors;
      final tint = blurHashColour(track.artBlurHash);
      // A film on the box: this pod is its remote (Figma M09).
      final film = music is RemoteFilm ? music : null;
      final fold = widget.fold;
      final gap = 8 + 28 * widget.spread;
      return LayoutBuilder(
        builder: (context, box) {
          return PhonePod(
            width: box.maxWidth,
            pod: HonuPod(
              tint: tint,
              tail: fold,
              // A jam's people sit on it, as on the desktop's; folded into the
              // tab bar there's no room, so they go first.
              nest: IgnorePointer(
                ignoring: fold > 0,
                child: ExcludeSemantics(
                  excluding: fold > 0,
                  child: Opacity(
                    opacity: (1 - fold * 5).clamp(0.0, 1.0),
                    child: const JamFaces(),
                  ),
                ),
              ),
              nestCount: () => fold > 0 ? 0 : JamFaces.count,
              nestChanges: jams,
              circle: SizedBox.square(
                dimension: 130,
                child: PhoneMiniDisc(music: music),
              ),
              content: Row(
                children: [
                  // Folding, the room left of the buttons is shared out to
                  // both sides, so they glide to the pill's middle.
                  Expanded(
                    flex: 1000 - (500 * fold).round(),
                    child: PhoneTap(
                      label:
                          'Now playing, '
                          '${film != null ? track.title : [track.name, ?track.artist].join(', ')}',
                      onTap: _open,
                      // The tab bar folded in: just the buttons, the song
                      // fading as it goes.
                      child: Opacity(
                        opacity: (1 - fold * 2).clamp(0.0, 1.0),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 24),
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
                                      // Music on another device: its name in
                                      // the artist's place, as the desktop's.
                                      : music is RemoteMusic
                                      ? 'On ${devices.elsewhere?.name ?? 'another device'}'
                                      : track.artist ?? '',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: HonuText.labelStyle.copyWith(
                                  // Another device's name in sage, as the desktop's.
                                  color: film != null || music is RemoteMusic
                                      ? c.accentSage
                                      : c.textOnPlastic,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 20 * (1 - fold)),
                  PodButton(
                    icon: film != null ? HonuIcons.rw : HonuIcons.prev,
                    semanticLabel: film != null
                        ? 'Back 10 seconds'
                        : 'Previous',
                    onPressed: music.previous,
                  ),
                  SizedBox(width: gap),
                  PodButton(
                    icon: music.playing ? HonuIcons.pause : HonuIcons.play,
                    semanticLabel: music.playing ? 'Pause' : 'Play',
                    onPressed: music.toggle,
                  ),
                  SizedBox(width: gap),
                  PodButton(
                    icon: film != null ? HonuIcons.ff : HonuIcons.next,
                    semanticLabel: film != null ? 'Forward 10 seconds' : 'Next',
                    onPressed: music.next,
                  ),
                  if (fold > 0) Spacer(flex: (500 * fold).ceil()),
                ],
              ),
            ),
          );
        },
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
    with PacedTickerProvider {
  /// How often the turning disc is redrawn, and so the whole screen: at 30
  /// its steps could be seen. It rests when untouched ([_restAfter]).
  @override
  double get fps => 60;

  /// One turn. The value counts turns: whole is upright.
  static const _turn = Duration(seconds: 6);
  late final _spin = AnimationController.unbounded(vsync: this);

  /// Untouched this long, the disc comes to rest: turning, it redraws the
  /// screen all the time (measured at 30 a second: 3.6% of the
  /// battery an hour).
  static const _restAfter = Duration(seconds: 30);
  Timer? _idle;
  bool _playing = false, _resting = false;

  final _focus = FocusNode(skipTraversal: true);

  @override
  void initState() {
    super.initState();
    widget.music.addListener(_changed);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_touched);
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
    final playing = widget.music.playing && widget.music is! RemoteFilm;
    if (playing == _playing) return;
    _playing = playing;
    if (playing) return _go();
    _idle?.cancel();
    if (!_resting) _spin.stop();
  }

  void _go() {
    _resting = false;
    _wait();
    _spin.value %= 1;
    _spin.repeat(min: 0, max: 1, period: _turn);
  }

  void _wait() {
    _idle?.cancel();
    _idle = Timer(_restAfter, _rest);
  }

  /// Slows evenly from full speed to a stop, upright: over what's left of
  /// this turn, or a turn more when that's too short to be smooth.
  void _rest() {
    _resting = true;
    final to = (_spin.value + 0.25).ceilToDouble();
    _spin.animateTo(
      to,
      // Slowing evenly takes twice as long as turning that far.
      duration: _turn * (2 * (to - _spin.value)),
      curve: Curves.decelerate,
    );
  }

  /// A finger anywhere on the screen, down or lifted.
  void _touched(PointerEvent event) {
    if (!_playing || (event is! PointerDownEvent && event is! PointerUpEvent)) {
      return;
    }
    _resting ? _go() : _wait();
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_touched);
    _idle?.cancel();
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
