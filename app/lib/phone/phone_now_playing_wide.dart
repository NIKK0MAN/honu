// Now Playing sideways on an iPad, laid out as the desktop's: the art big on
// the left with the seek bar over it; beside it the song, the queue or its
// lyrics, and the pod.
part of 'phone_now_playing.dart';

/// The art, and the desktop's seek bar over it, level with the pod. Always
/// there: a finger has no hover to bring it out.
class _SeekArt extends StatefulWidget {
  const _SeekArt({
    required this.music,
    required this.tint,
    required this.child,
  });
  final MusicPlayer music;
  final Color? tint;
  final Widget child;

  @override
  State<_SeekArt> createState() => _SeekArtState();
}

class _SeekArtState extends State<_SeekArt> {
  // The bar wants the desktop's focus; touch has none.
  final _node = FocusNode(canRequestFocus: false);

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The pod's scale, so its time is as big as the pod's words.
    final scale = phonePodBase(phonePodWidth(context)) / 660;
    final height = MusicSeekBar.height * scale;
    // The pod's middle, in the column beside the art.
    final middle =
        phoneFloor(context) +
        phonePodHeight(
              context,
              page:
                  MediaQuery.sizeOf(context).width - PhoneArtPage.side(context),
            ) /
            2;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned(
          left: 24,
          right: 24,
          bottom: middle - height / 2,
          height: height,
          child: PhoneFixedText(
            child: TouchArea(
              reach: const EdgeInsets.symmetric(vertical: 6),
              child: LayoutBuilder(
                builder: (context, box) => FittedBox(
                  child: SizedBox(
                    width: box.maxWidth / scale * podScale,
                    height: MusicSeekBar.height * podScale,
                    child: MusicSeekBar(
                      music: widget.music,
                      tint: widget.tint,
                      focusNode: _node,
                      playNode: _node,
                      podArea: _node,
                      hovered: true,
                      onHover: (_) {},
                      scrubbing: false,
                      onScrub: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

extension on _PhoneNowPlayingState {
  /// The column beside the art.
  Widget _besideArt(
    BuildContext context,
    MediaItem track,
    Color? tint,
    Duration at,
  ) {
    final c = context.colors;
    final accent = artAccent(context, tint);
    final from = _music.playingFrom;
    final here = HonuServices.maybeOf(context)?.music;
    return Padding(
      padding: EdgeInsets.only(
        top: MediaQuery.paddingOf(context).top + 24,
        bottom: phoneFloor(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              HonuText.label(['Now playing', ?from?.name].join('   /   ')),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: HonuPhoneText.label.copyWith(color: c.textSecondary),
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: _song(context, track, tint, 32, lines: 2),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              // Playing on and the jam take the queue's place, as in the
              // upright page's tray.
              child: _playingOn != null && here != null
                  ? Padding(
                      key: const ValueKey('playing on'),
                      // Its own margins are the tray's, 4 less.
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: PhonePlayingOn(
                        music: here,
                        page: _playingOn!,
                        onPage: _showPlayingOn,
                        onClose: () => _showPlayingOn(null),
                      ),
                    )
                  : Column(
                      key: const ValueKey('queue'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PhoneTabsPill(
                          tabs: const [
                            ('queue', 'Queue'),
                            ('lyrics', 'Lyrics'),
                          ],
                          chosen: _tab.name,
                          onChoose: (id) => _showTab(_Tab.values.byName(id)),
                          margin: 24,
                        ),
                        const SizedBox(height: 12),
                        Expanded(
                          child: _tab == _Tab.queue
                              ? PhoneQueueList(music: _music, accent: accent)
                              : _Lyrics(lines: _lyrics, position: at),
                        ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: phoneGap),
          Center(
            child: PhonePod(
              width: phonePodWidth(context),
              pod: HonuPod(
                tint: tint,
                nest: const JamFaces(),
                nestCount: () => JamFaces.count,
                nestChanges: jams,
                circle: PodCircleButton(
                  icon: _music.going ? HonuIcons.pause : HonuIcons.play,
                  semanticLabel: _music.going ? 'Pause' : 'Play',
                  onPressed: _music.toggle,
                ),
                // The desktop's Shuffle and Repeat are in a menu; the time,
                // on the seek bar, leaves them room here.
                content: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    PodButton(
                      icon: HonuIcons.prev,
                      semanticLabel: 'Previous',
                      onPressed: _music.previous,
                    ),
                    PodButton(
                      icon: HonuIcons.next,
                      semanticLabel: 'Next',
                      onPressed: _music.next,
                    ),
                    PodButton(
                      icon: HonuIcons.shuffle,
                      semanticLabel: 'Shuffle',
                      chosen: _music.shuffle,
                      onPressed: () => _music.shuffle = !_music.shuffle,
                    ),
                    PodButton(
                      icon: _music.repeat == MusicRepeat.one
                          ? HonuIcons.repeatOne
                          : HonuIcons.repeat,
                      semanticLabel: 'Repeat, ${_music.repeat.label}',
                      chosen: _music.repeat != MusicRepeat.off,
                      onPressed: _nextRepeat,
                    ),
                    PodButton(
                      icon: HonuIcons.devices,
                      semanticLabel: 'Playing on',
                      chosen: _playingOn != null,
                      onPressed: _togglePlayingOn,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
