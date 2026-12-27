// Pieces the video player and the trailer player share: the scrub bar,
// Honu's own subtitles, and the shadow that keeps text readable on video.
import 'package:material_ui/material_ui.dart';

import '../../core/playback/subtitles.dart';
import '../../core/session/settings.dart';
import '../../ui/focusable.dart';
import '../../ui/pod.dart';
import '../../ui/layout.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';

/// The subtitle style before a profile has picked one.
const SubtitleStyle defaultSubtitleStyle = (
  size: SubtitleSize.medium,
  colour: SubtitleColour.white,
  background: SubtitleBackground.shadow,
  position: SubtitlePosition.bottom,
);

/// Subtitles drawn by Honu in the profile's style, centred near
/// the bottom; [lift] moves them up while the controls are showing.
class VideoSubtitles extends StatelessWidget {
  const VideoSubtitles({
    super.key,
    required this.cues,
    required this.style,
    this.lift = 0,
  });

  final List<Cue> cues;
  final SubtitleStyle style;
  final double lift;

  @override
  Widget build(BuildContext context) {
    if (cues.isEmpty) return const SizedBox.shrink();
    final colour = style.colour == SubtitleColour.yellow
        ? const Color(0xFFF2E15C)
        : const Color(0xFFFFFFFF);
    final text = HonuText.body.copyWith(
      fontSize: style.size.px,
      height: 1.25,
      fontWeight: FontWeight.w500,
      color: colour,
      shadows: style.background == SubtitleBackground.shadow
          ? const [
              Shadow(color: Color(0xE6000000), blurRadius: 6),
              Shadow(
                color: Color(0xE6000000),
                offset: Offset(0, 2),
                blurRadius: 2,
              ),
            ]
          : null,
    );
    final base = style.position == SubtitlePosition.raised ? 200.0 : 80.0;
    return Positioned(
      left: 160,
      right: 160,
      bottom: base + lift,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          for (final cue in cues)
            Container(
              padding: style.background == SubtitleBackground.box
                  ? const EdgeInsets.symmetric(horizontal: 18, vertical: 6)
                  : EdgeInsets.zero,
              decoration: style.background == SubtitleBackground.box
                  ? BoxDecoration(
                      color: const Color(0xB3000000),
                      borderRadius: BorderRadius.circular(10),
                    )
                  : null,
              child: Text(
                cue.text,
                textAlign: TextAlign.center,
                style: cue.italic
                    ? text.copyWith(fontStyle: FontStyle.italic)
                    : text,
              ),
            ),
        ],
      ),
    );
  }
}

/// Soft shadow that keeps light text and the scrub bar readable over
/// bright video. (A gradient strip showed as a hard dark band on the box.)
const legibleShadows = [Shadow(color: Color(0x99000000), blurRadius: 12)];

/// The full-width scrub bar. Focus it (up from the pod) and press left or
/// right to jump 10 s; holding keeps going.
class ScrubBar extends StatefulWidget {
  const ScrubBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    required this.onSeekTo,
    this.preview,
  });

  final Duration position;
  final Duration duration;

  /// Left / right: a step back or on (relative).
  final ValueChanged<Duration> onSeek;

  /// The pointer: a click or a drag let go at a moment (absolute).
  final ValueChanged<Duration> onSeekTo;

  /// The picture at a moment (server previews), shown above the bar while
  /// it's focused; null when the server has none (then just the time).
  final Widget Function(Duration at)? preview;

  @override
  State<ScrubBar> createState() => _ScrubBarState();
}

class _ScrubBarState extends State<ScrubBar> {
  // Holding left/right speeds up: each repeat within a moment of the last
  // adds 3 s to the step, from 10 s up to 60 s (about 9 minutes a second
  // at the controller's repeat rate).
  DateTime _last = DateTime(0);
  int _streak = 0, _way = 0;

  /// Where a drag with the pointer is, until it's let go.
  Duration? _dragAt;

  /// The picture above it: smaller on a phone, whose screen is shorter.
  Size get _shot => phoneLayout ? const Size(224, 126) : const Size(320, 180);

  Duration _at(double x, double width) =>
      widget.duration * (x / width).clamp(0.0, 1.0);

  void _step(int way) {
    final now = DateTime.now();
    final held =
        way == _way &&
        now.difference(_last) < const Duration(milliseconds: 450);
    _streak = held ? _streak + 1 : 0;
    _way = way;
    _last = now;
    widget.onSeek(Duration(seconds: way * (10 + _streak * 3).clamp(10, 60)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final total = widget.duration.inMilliseconds;
    final shown = _dragAt ?? widget.position;
    final f = total == 0 ? 0.0 : shown.inMilliseconds / total;
    return Actions(
      actions: {
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (i) {
            switch (i.direction) {
              case TraversalDirection.left:
                _step(-1);
              case TraversalDirection.right:
                _step(1);
              default:
                FocusManager.instance.primaryFocus?.focusInDirection(
                  i.direction,
                );
            }
            return null;
          },
        ),
      },
      child: HonuFocusable(
        semanticLabel: 'Seek',
        slider: spokenSeek(
          widget.position,
          widget.duration,
          (s) => widget.onSeek(Duration(seconds: s)),
        ),
        onSelect: () {},
        builder: (context, hovered) => SizedBox(
          height: 40,
          child: LayoutBuilder(
            builder: (context, box) {
              final focused = hovered || _dragAt != null;
              final x = box.maxWidth * f.clamp(0.0, 1.0);
              final knob = focused ? 26.0 : 14.0;
              // Click to jump there; drag to look (picture and time), let
              // go to jump.
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) =>
                    widget.onSeekTo(_at(d.localPosition.dx, box.maxWidth)),
                onHorizontalDragUpdate: (d) => setState(
                  () => _dragAt = _at(d.localPosition.dx, box.maxWidth),
                ),
                onHorizontalDragEnd: (_) {
                  final at = _dragAt;
                  setState(() => _dragAt = null);
                  if (at != null) widget.onSeekTo(at);
                },
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: focused ? 6 : 4,
                      decoration: BoxDecoration(
                        color: c.track,
                        boxShadow: const [
                          BoxShadow(color: Color(0x66000000), blurRadius: 8),
                        ],
                      ),
                    ),
                    Container(
                      width: x,
                      height: focused ? 6 : 4,
                      color: c.textPrimary,
                    ),
                    Positioned(
                      left: x - knob / 2,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        width: knob,
                        height: knob,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    if (focused && widget.preview != null)
                      Positioned(
                        left: (x - _shot.width / 2).clamp(
                          0,
                          box.maxWidth - _shot.width,
                        ),
                        top: -56 - _shot.height,
                        width: _shot.width,
                        height: _shot.height,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(color: c.textPrimary, width: 2),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x99000000),
                                blurRadius: 16,
                              ),
                            ],
                          ),
                          child: widget.preview!(shown),
                        ),
                      ),
                    if (focused)
                      Positioned(
                        left: (x - 50).clamp(0, box.maxWidth - 100),
                        top: -40,
                        width: 100,
                        child: Text(
                          formatTime(shown),
                          textAlign: TextAlign.center,
                          style: HonuText.labelStyle.copyWith(
                            color: c.textPrimary,
                            shadows: legibleShadows,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// All over a video whose controls are [hidden]: a button for VoiceOver and
/// Switch Control, unseen.
class ShowControls extends StatelessWidget {
  const ShowControls(this.onShow, {super.key, required this.hidden});
  final VoidCallback onShow;
  final bool hidden;

  @override
  Widget build(BuildContext context) => !hidden
      ? const SizedBox.expand()
      : Semantics(
          button: true,
          label: 'Show controls',
          onTap: onShow,
          child: const SizedBox.expand(),
        );
}
