// Now Playing on a phone (Figma M07): the album art square across the top
// (hard cut), then the art's colour in plastic below it with the song, its
// artist, favourite and time, and an iPod-style click wheel: MENU on top,
// previous and next on the sides, play/pause at the bottom, the song's
// progress in sage round the edge. A finger going round the wheel seeks.
// MENU grows the wheel up into a panel to the art (shuffle, repeat, queue);
// the queue grows it again, over the art.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/music.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/plastic.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_ui.dart';

void openPhoneNowPlaying(BuildContext context, MusicPlayer music) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true, // up from the bottom; swipe down to close
        builder: (_) => PhoneNowPlaying(music: music),
      ),
    );

String _time(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

enum _Menu { closed, list, queue }

class PhoneNowPlaying extends StatefulWidget {
  const PhoneNowPlaying({super.key, required this.music});
  final MusicPlayer music;

  @override
  State<PhoneNowPlaying> createState() => _PhoneNowPlayingState();
}

class _PhoneNowPlayingState extends State<PhoneNowPlaying> {
  MusicPlayer get _music => widget.music;
  _Menu _menu = _Menu.closed;

  /// Where a finger going round the wheel is taking the song, while it does.
  Duration? _scrub;

  Future<void> _favourite(MediaItem track) async {
    final jf = _music.jellyfin;
    if (jf == null) return;
    final on = !track.isFavorite;
    setState(() => track.setUserData(favorite: on));
    try {
      await jf.setFavorite(track.id, on);
    } on JellyfinException {
      if (mounted) setState(() => track.setUserData(favorite: !on));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _music,
    builder: (context, _) {
      final c = context.colors;
      final track = _music.current;
      if (track == null) {
        // The queue ran out (or was stopped elsewhere).
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).maybePop();
        });
        return Scaffold(backgroundColor: c.ground);
      }
      final jf = _music.jellyfin!;
      final tint = blurHashColour(track.artBlurHash);
      final base = Color.alphaBlend(plasticBase(context, tint), c.ground);
      final top = MediaQuery.paddingOf(context).top;
      final bottom = MediaQuery.paddingOf(context).bottom;
      final value = _music.value;
      final at = _scrub ?? value.position;
      final total = value.duration;
      return Scaffold(
        backgroundColor: base,
        // No back button: a swipe down (anywhere but the wheel, which
        // takes a finger going round it) closes it.
        body: GestureDetector(
          onVerticalDragEnd: (e) {
            if (_menu == _Menu.closed && (e.primaryVelocity ?? 0) > 300) {
              Navigator.of(context).maybePop();
            }
          },
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              // Layout C: the page's colour behind the clock and camera, the
              // full square art below, the song on the art, the time in the
              // wheel's hole, the wheel as big as the room left.
              final artBottom = top + w;
              final room = box.maxHeight - bottom - artBottom;
              final wheel = math.min(w - 56, room - 32);
              final wheelTop = artBottom + (room - wheel) / 2;
              final cover = track.cover;
              return Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(
                    left: 0,
                    top: top,
                    width: w,
                    height: w,
                    child: cover == null
                        ? ColoredBox(color: tint ?? c.surfaceGlass)
                        : HonuImage(
                            url: jf.imageUrl(cover, maxWidth: 1200),
                            headers: jf.headers,
                            width: 1200,
                            blurHash: track.artBlurHash,
                          ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: artBottom - 150,
                    height: 150,
                    child: const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x00000000), Color(0x99000000)],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 24,
                    right: 24,
                    bottom: box.maxHeight - artBottom + 20,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 4,
                            children: [
                              Text(
                                track.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: HonuPhoneText.title.copyWith(
                                  fontSize: 24,
                                  color: c.textPrimary,
                                ),
                              ),
                              Text(
                                HonuText.label(track.artist ?? ''),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: HonuPhoneText.label.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        GestureDetector(
                          onTap: () => _favourite(track),
                          child: HonuIcon(
                            track.isFavorite
                                ? HonuIcons.heartFilled
                                : HonuIcons.heart,
                            size: 24,
                            color: track.isFavorite
                                ? c.accentSage
                                : c.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: (w - wheel) / 2,
                    top: wheelTop,
                    child: _ClickWheel(
                      size: wheel,
                      base: base,
                      progress: total == Duration.zero
                          ? 0
                          : at.inMilliseconds / total.inMilliseconds,
                      playing: _music.playing,
                      onMenu: () => setState(() => _menu = _Menu.list),
                      onPrevious: _music.previous,
                      onNext: _music.next,
                      onPlayPause: _music.toggle,
                      onScrub: (turns) {
                        // One turn round the wheel: a minute.
                        final to =
                            value.position +
                            Duration(milliseconds: (turns * 60000).round());
                        setState(
                          () => _scrub = to < Duration.zero
                              ? Duration.zero
                              : to > total
                              ? total
                              : to,
                        );
                      },
                      onScrubEnd: () {
                        if (_scrub case final to?) _music.seekTo(to);
                        setState(() => _scrub = null);
                      },
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: wheelTop + wheel / 2 - 9,
                    child: IgnorePointer(
                      child: Text(
                        '${_time(at)} / ${_time(total)}',
                        textAlign: TextAlign.center,
                        style: HonuPhoneText.label.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  // MENU: the wheel grows up into a panel to the art; the
                  // queue grows it again, over the art.
                  AnimatedPositioned(
                    duration: HonuPod.growTime,
                    curve: HonuPod.growCurve,
                    left: _menu == _Menu.closed ? (w - wheel) / 2 : 16,
                    right: _menu == _Menu.closed ? (w - wheel) / 2 : 16,
                    top: switch (_menu) {
                      _Menu.closed => wheelTop,
                      _Menu.list => artBottom + 8,
                      _Menu.queue => top + 8,
                    },
                    bottom: bottom + 24,
                    child: IgnorePointer(
                      ignoring: _menu == _Menu.closed,
                      child: AnimatedOpacity(
                        duration: HonuPod.growTime,
                        opacity: _menu == _Menu.closed ? 0 : 1,
                        child: _Panel(
                          tint: tint,
                          child: _menu == _Menu.queue
                              ? _Queue(
                                  music: _music,
                                  onBack: () =>
                                      setState(() => _menu = _Menu.list),
                                )
                              : _MenuList(
                                  music: _music,
                                  onQueue: () =>
                                      setState(() => _menu = _Menu.queue),
                                  onClose: () =>
                                      setState(() => _menu = _Menu.closed),
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
    },
  );
}

/// The wheel (Figma M07): a raised plastic ring in a soft socket, the base
/// showing through its hole. Taps on its quarters press MENU, previous,
/// next and play/pause (the hole plays and pauses too); a finger going round
/// it reports how far it has turned.
class _ClickWheel extends StatefulWidget {
  const _ClickWheel({
    required this.size,
    required this.base,
    required this.progress,
    required this.playing,
    required this.onMenu,
    required this.onPrevious,
    required this.onNext,
    required this.onPlayPause,
    required this.onScrub,
    required this.onScrubEnd,
  });
  final double size;
  final Color base;
  final double progress;
  final bool playing;
  final VoidCallback onMenu, onPrevious, onNext, onPlayPause;
  final ValueChanged<double> onScrub;
  final VoidCallback onScrubEnd;

  @override
  State<_ClickWheel> createState() => _ClickWheelState();
}

class _ClickWheelState extends State<_ClickWheel> {
  double _turned = 0; // turns since the finger went down
  double? _last; // the finger's last angle

  Offset get _centre => Offset(widget.size / 2, widget.size / 2);

  void _tap(Offset at) {
    final d = at - _centre;
    if (d.distance < widget.size * 0.26) return widget.onPlayPause();
    final a = math.atan2(d.dy, d.dx); // 0 = right, π/2 = down
    if (a.abs() < math.pi / 4) return widget.onNext();
    if (a.abs() > math.pi * 3 / 4) return widget.onPrevious();
    a < 0 ? widget.onMenu() : widget.onPlayPause();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = widget.size;
    Widget label(Widget child, Alignment where) => Align(
      alignment: where,
      child: Padding(padding: EdgeInsets.all(s * 0.1), child: child),
    );
    return GestureDetector(
      onTapUp: (e) => _tap(e.localPosition),
      onPanStart: (e) {
        final d = e.localPosition - _centre;
        _last = math.atan2(d.dy, d.dx);
        _turned = 0;
      },
      onPanUpdate: (e) {
        final d = e.localPosition - _centre;
        final a = math.atan2(d.dy, d.dx);
        var step = a - (_last ?? a);
        // Across the ±π seam, the short way round.
        if (step > math.pi) step -= 2 * math.pi;
        if (step < -math.pi) step += 2 * math.pi;
        _last = a;
        _turned += step / (2 * math.pi);
        widget.onScrub(_turned);
      },
      onPanEnd: (_) => widget.onScrubEnd(),
      child: SizedBox.square(
        dimension: s,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _WheelPainter(
                  base: widget.base,
                  progress: widget.progress.clamp(0.0, 1.0),
                  sage: c.accentSage,
                ),
              ),
            ),
            label(
              Text(
                HonuText.label('Menu'),
                style: HonuPhoneText.label.copyWith(color: c.textSecondary),
              ),
              Alignment.topCenter,
            ),
            label(
              HonuIcon(HonuIcons.prev, size: 20, color: c.textPrimary),
              Alignment.centerLeft,
            ),
            label(
              HonuIcon(HonuIcons.next, size: 20, color: c.textPrimary),
              Alignment.centerRight,
            ),
            label(
              HonuIcon(
                widget.playing ? HonuIcons.pause : HonuIcons.play,
                size: 20,
                color: c.textPrimary,
              ),
              Alignment.bottomCenter,
            ),
          ],
        ),
      ),
    );
  }
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter({
    required this.base,
    required this.progress,
    required this.sage,
  });
  final Color base;
  final double progress;
  final Color sage;

  static const _black = Color(0xFF000000);
  static const _white = Color(0xFFFFFFFF);

  // Figma's wheel (M07, "Click wheel"): a translucent plastic donut in a
  // socket, the base showing through its hole. Sizes are Figma's (310
  // with the socket), scaled. Figma's background blur is left out: only
  // the flat base is behind it, so it would not show.
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 310;
    final o = size.center(Offset.zero);
    final ringR = 148 * s;
    final holeR = ringR * 0.55;
    final ridgeR = 139 * s;

    Path donut(Offset c, double outer, double inner) => Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: c, radius: outer))
      ..addOval(Rect.fromCircle(center: c, radius: inner));
    Path disc(Offset c, double r) =>
        Path()..addOval(Rect.fromCircle(center: c, radius: r));
    // Figma's blur radius is about twice Flutter's sigma.
    MaskFilter blur(double r) => MaskFilter.blur(BlurStyle.normal, r * s / 2);
    void inner(Path shape, double dy, double r, Color c) {
      canvas.save();
      canvas.clipPath(shape);
      final out = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(shape.getBounds().inflate(60 * s))
        ..addPath(shape, Offset.zero);
      canvas.drawPath(
        out.shift(Offset(0, dy * s)),
        Paint()
          ..color = c
          ..maskFilter = blur(r),
      );
      canvas.restore();
    }

    // Socket, pressed into the base, a hairline of light on its lower lip.
    final socket = disc(o, 155 * s);
    canvas.drawPath(
      socket.shift(Offset(0, s)),
      Paint()..color = _white.withValues(alpha: 0.07),
    );
    canvas.drawPath(socket, Paint()..color = _black.withValues(alpha: 0.14));
    inner(socket, 3, 8, _black.withValues(alpha: 0.35));

    // The ring: drop shadow, tinted plastic at 85 %, a light-to-dark sheen,
    // lit inside from above and shaded from below.
    final ring = donut(o, ringR, holeR);
    canvas.drawPath(
      ring.shift(Offset(0, 14 * s)),
      Paint()
        ..color = _black.withValues(alpha: 0.32)
        ..maskFilter = blur(30),
    );
    canvas.drawPath(
      ring,
      Paint()
        ..color = Color.alphaBlend(
          _white.withValues(alpha: 0.06),
          base,
        ).withValues(alpha: 0.85),
    );
    canvas.drawPath(
      ring,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _white.withValues(alpha: 0.16),
            _black.withValues(alpha: 0.34),
          ],
        ).createShader(Rect.fromCircle(center: o, radius: ringR)),
    );
    inner(ring, 6, 11, _white.withValues(alpha: 0.16));
    inner(ring, -4, 18, _black.withValues(alpha: 0.32));

    // The raised ridge and its soft shade.
    canvas.drawPath(
      donut(o.translate(0, 4 * s), ridgeR, ridgeR * 0.65),
      Paint()
        ..color = _black.withValues(alpha: 0.28)
        ..maskFilter = blur(10),
    );
    canvas.drawPath(
      donut(o, ridgeR, ridgeR * 0.65),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _white.withValues(alpha: 0.2),
            _white.withValues(alpha: 0.05),
          ],
        ).createShader(Rect.fromCircle(center: o, radius: ridgeR))
        ..maskFilter = blur(4),
    );

    // The hole: the base shows through, sunk, a hairline of light above.
    final hole = disc(o, holeR);
    canvas.drawPath(
      hole.shift(Offset(0, -s)),
      Paint()..color = _white.withValues(alpha: 0.1),
    );
    canvas.drawPath(hole, Paint()..color = _black.withValues(alpha: 0.06));
    inner(hole, 4, 10, _black.withValues(alpha: 0.35));

    // The song's progress, a thin band on the ring's outer edge.
    if (progress > 0) {
      final band = ringR * 0.025;
      canvas.drawArc(
        Rect.fromCircle(center: o, radius: ringR - band / 2),
        -math.pi / 2,
        progress * 2 * math.pi,
        false,
        Paint()
          ..color = sage
          ..style = PaintingStyle.stroke
          ..strokeWidth = band,
      );
    }
  }

  @override
  bool shouldRepaint(_WheelPainter old) =>
      old.base != base || old.progress != progress || old.sage != sage;
}

/// The grown wheel: the live build's plastic, in the art's colour.
class _Panel extends StatelessWidget {
  const _Panel({required this.tint, required this.child});
  final Color? tint;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, box) => PhoneHalf(
            size: box.biggest,
            child: PlasticPill(
              base: plasticBase(context, tint),
              radius: 56,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
      ClipRRect(borderRadius: BorderRadius.circular(28), child: child),
    ],
  );
}

class _MenuList extends StatelessWidget {
  const _MenuList({
    required this.music,
    required this.onQueue,
    required this.onClose,
  });
  final MusicPlayer music;
  final VoidCallback onQueue, onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget row(String label, String? value, VoidCallback onTap) =>
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: HonuPhoneText.body.copyWith(color: c.textPrimary),
                  ),
                ),
                if (value != null)
                  Text(
                    HonuText.label(value),
                    style: HonuPhoneText.label.copyWith(color: c.textSecondary),
                  ),
              ],
            ),
          ),
        );
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
      children: [
        row('Queue', '${music.queue.length}', onQueue),
        row(
          'Shuffle',
          music.shuffle ? 'On' : 'Off',
          () => music.shuffle = !music.shuffle,
        ),
        row(
          'Repeat',
          music.repeat.label,
          () => music.repeat = MusicRepeat
              .values[(music.repeat.index + 1) % MusicRepeat.values.length],
        ),
        row('Close', null, onClose),
      ],
    );
  }
}

class _Queue extends StatelessWidget {
  const _Queue({required this.music, required this.onBack});
  final MusicPlayer music;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final q = music.queue;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onBack,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 24, 8),
            child: Row(
              spacing: 8,
              children: [
                HonuIcon(HonuIcons.back, size: 18, color: c.textPrimary),
                Text(
                  'Queue',
                  style: HonuPhoneText.bodyMedium.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            itemCount: q.length,
            itemBuilder: (_, i) {
              final now = i == music.index;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => music.jumpTo(i),
                child: SizedBox(
                  height: 52,
                  child: Row(
                    spacing: 12,
                    children: [
                      SizedBox(
                        width: 22,
                        child: Text(
                          '${i + 1}',
                          style: HonuPhoneText.meta.copyWith(
                            color: now ? c.accentSage : c.textTertiary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              q[i].name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: HonuPhoneText.body.copyWith(
                                color: now ? c.accentSage : c.textPrimary,
                              ),
                            ),
                            if (q[i].artist != null)
                              Text(
                                q[i].artist!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: HonuPhoneText.label.copyWith(
                                  letterSpacing: 0,
                                  color: c.textTertiary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
