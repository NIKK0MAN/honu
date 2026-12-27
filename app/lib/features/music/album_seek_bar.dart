// The pod's seek bar: dragged, clicked or moved along with a controller.
part of 'album_page.dart';

/// The playing song's timeline (Glass A, over the art): the time so far,
/// a track to click or drag, the length. Desktop shows it while the
/// pointer is over the art. TV shows it while the pod (or it) is lit:
/// Left from Play lights it, Select starts moving along it (Left and Right
/// seek 10 s), Select or Back stops, Right goes back to Play.
class MusicSeekBar extends StatefulWidget {
  const MusicSeekBar({
    super.key,
    required this.music,
    required this.focusNode,
    required this.playNode,
    required this.hovered,
    required this.onHover,
    required this.tint,
    required this.scrubbing,
    required this.onScrub,
    required this.podArea,
  });

  /// TV: it shows while anything in the pod is lit.
  final FocusNode podArea;

  /// TV: moving along it (Select started it; Select or Back stops).
  final bool scrubbing;
  final ValueChanged<bool> onScrub;

  static const height = 56.0;

  /// The pod's colour: the glass takes it, as the pod does.
  final Color? tint;
  final MusicPlayer music;
  final FocusNode focusNode;
  final FocusNode playNode;
  final bool hovered;
  final ValueChanged<bool> onHover;

  @override
  State<MusicSeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<MusicSeekBar> {
  /// Where a drag is (0–1), until it's let go.
  double? _drag;

  Duration get _length => widget.music.value.duration;

  void _seek(Duration to) {
    final len = _length;
    if (len <= Duration.zero) return;
    widget.music.seekTo(
      to < Duration.zero ? Duration.zero : (to > len ? len : to),
    );
  }

  void _step(int seconds) =>
      _seek(widget.music.value.position + Duration(seconds: seconds));

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.music,
        widget.focusNode,
        widget.podArea,
      ]),
      builder: (context, _) {
        final focused = widget.focusNode.hasFocus;
        final tv = !desktopLayout;
        // Focus moved away while moving along it: stop.
        if (!focused && widget.scrubbing) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => widget.onScrub(false),
          );
        }
        final scrubbing = widget.scrubbing && focused;
        final v = widget.music.value;
        final total = v.duration.inMilliseconds;
        final at =
            _drag ??
            (total == 0
                ? 0.0
                : (v.position.inMilliseconds / total).clamp(0.0, 1.0));
        final thumb = (tv ? scrubbing : focused) || _drag != null ? 30.0 : 22.0;
        final shown =
            focused ||
            _drag != null ||
            (tv ? widget.podArea.hasFocus : widget.hovered);
        return MouseRegion(
          onEnter: (_) => widget.onHover(true),
          onExit: (_) => widget.onHover(false),
          child: AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !shown,
              child: Actions(
                actions: {
                  DirectionalFocusIntent:
                      CallbackAction<DirectionalFocusIntent>(
                        onInvoke: (i) => switch (i.direction) {
                          // TV, lit but not moving: Right back to Play.
                          TraversalDirection.right when tv && !scrubbing =>
                            widget.playNode.requestFocus(),
                          TraversalDirection.left when tv && !scrubbing => null,
                          TraversalDirection.left => _step(-10),
                          TraversalDirection.right => _step(10),
                          _ when scrubbing => null,
                          _ => widget.playNode.requestFocus(),
                        },
                      ),
                },
                child: HonuFocusable(
                  focusNode: widget.focusNode,
                  semanticLabel: 'Seek',
                  slider: spokenSeek(v.position, v.duration, _step),
                  onSelect: tv
                      ? () => widget.onScrub(!scrubbing)
                      : widget.playNode.requestFocus,
                  builder: (context, _) => DecoratedBox(
                    // Lit (TV, not yet moving): a ring round the pill.
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(HonuRadius.pill),
                      border: tv && focused && !scrubbing
                          ? Border.all(color: c.focusFill, width: 3)
                          : null,
                    ),
                    // One soft layer, as the buttons (Figma "One style"); drawn
                    // at full size and scaled like the pod, so its numbers
                    // match the pod's.
                    child: LayoutBuilder(
                      builder: (context, outer) => FittedBox(
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          width: outer.maxWidth / podScale,
                          height: MusicSeekBar.height,
                          child: PlasticPill.soft(
                            base: plasticBase(context, widget.tint),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 28,
                              ),
                              child: Row(
                                spacing: 20,
                                children: [
                                  _time(
                                    context,
                                    _drag == null
                                        ? v.position
                                        : v.duration * _drag!,
                                  ),
                                  Expanded(
                                    child: LayoutBuilder(
                                      builder: (context, box) {
                                        double frac(Offset p) =>
                                            (p.dx / box.maxWidth).clamp(
                                              0.0,
                                              1.0,
                                            );
                                        return GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTapUp: (d) => _seek(
                                            v.duration * frac(d.localPosition),
                                          ),
                                          onHorizontalDragStart: (d) =>
                                              setState(
                                                () => _drag = frac(
                                                  d.localPosition,
                                                ),
                                              ),
                                          onHorizontalDragUpdate: (d) =>
                                              setState(
                                                () => _drag = frac(
                                                  d.localPosition,
                                                ),
                                              ),
                                          onHorizontalDragEnd: (_) {
                                            final to = _drag;
                                            setState(() => _drag = null);
                                            if (to != null) {
                                              _seek(v.duration * to);
                                            }
                                          },
                                          onHorizontalDragCancel: () =>
                                              setState(() => _drag = null),
                                          child: SizedBox(
                                            height: MusicSeekBar.height,
                                            child: Stack(
                                              alignment: Alignment.centerLeft,
                                              clipBehavior: Clip.none,
                                              children: [
                                                // A sunken groove; the part played
                                                // in the art's colour; a cream dome to drag,
                                                // bigger while moving.
                                                SizedBox(
                                                  width: box.maxWidth,
                                                  height: 8,
                                                  child: const PlasticGroove(),
                                                ),
                                                Positioned(
                                                  left: 2,
                                                  child: Container(
                                                    width:
                                                        (box.maxWidth - 4) * at,
                                                    height: 4,
                                                    decoration: BoxDecoration(
                                                      // The art's colour, as
                                                      // the mini player's.
                                                      color: artAccent(
                                                        context,
                                                        widget.tint,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            2,
                                                          ),
                                                    ),
                                                  ),
                                                ),
                                                Positioned(
                                                  left:
                                                      2 +
                                                      (box.maxWidth - 4) * at -
                                                      thumb / 2,
                                                  child: _Thumb(thumb),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  _time(context, v.duration),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _time(BuildContext context, Duration d) =>
      Text(formatTime(d), style: podLabel(context));
}

/// The seek bar's handle: a cream dome with its shade.
class _Thumb extends StatelessWidget {
  const _Thumb(this.size);
  final double size;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 120),
    width: size,
    height: size,
    // Solid under the dome, so the track doesn't show through.
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: context.colors.focusFill,
      boxShadow: const [
        BoxShadow(
          color: Color(0x4D000000),
          offset: Offset(0, 3),
          blurRadius: 4,
        ),
      ],
    ),
    child: PlasticFace(focused: true, child: SizedBox.square(dimension: size)),
  );
}
