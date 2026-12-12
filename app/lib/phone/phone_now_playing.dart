// Now Playing on a phone (Figma M07): the album art square across the top
// (hard cut), then the art's colour in plastic below it with the song, its
// artist, favourite and time, and an iPod-style click wheel: MENU on top,
// previous and next on the sides, play/pause at the bottom, the song's
// progress in sage round the edge. A finger going round the wheel seeks.
// MENU grows the ring itself up over the art (Figma M07 C · Menu open · D):
// one plastic shape, the ring, a curved neck as the pods have, and a body to
// the screen's edges holding the menu (queue, shuffle, repeat). A swipe down
// closes it.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/music.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';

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

class _PhoneNowPlayingState extends State<PhoneNowPlaying>
    with SingleTickerProviderStateMixin {
  MusicPlayer get _music => widget.music;
  _Menu _menu = _Menu.closed;
  // Two of the pods' grows: the necks curve out, then the body slides up.
  late final _grow = AnimationController(
    vsync: this,
    duration: HonuPod.growTime * 2.5,
  );

  void _setMenu(_Menu m) {
    setState(() => _menu = m);
    m == _Menu.closed ? _grow.reverse() : _grow.forward();
  }

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }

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
        // takes a finger going round it) closes the menu, or the page.
        body: GestureDetector(
          onVerticalDragEnd: (e) {
            if ((e.primaryVelocity ?? 0) <= 300) return;
            _menu == _Menu.closed
                ? Navigator.of(context).maybePop()
                : _setMenu(_Menu.closed);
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
              final centre = Offset(w / 2, wheelTop + wheel / 2);
              final ringR = 148 * wheel / 310;
              return AnimatedBuilder(
                animation: _grow,
                builder: (context, _) {
                  final t = _grow.value;
                  final shape = _menuShape(centre, ringR, w, artBottom, t);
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
                      if (t > 0)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: ClipPath(
                              clipper: _PathClip(shape),
                              child: BackdropFilter(
                                filter: ui.ImageFilter.blur(
                                  sigmaX: 7,
                                  sigmaY: 7,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                        ),
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _ShapePainter(
                              shape: shape,
                              centre: centre,
                              ringR: ringR,
                              base: base,
                              socket: (1 - t / 0.4).clamp(0.0, 1.0),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: (w - wheel) / 2,
                        top: wheelTop,
                        child: _ClickWheel(
                          size: wheel,
                          base: base,
                          accent: artAccent(context, tint),
                          progress: total == Duration.zero
                              ? 0
                              : at.inMilliseconds / total.inMilliseconds,
                          playing: _music.playing,
                          onMenu: () => _setMenu(
                            _menu == _Menu.closed ? _Menu.list : _Menu.closed,
                          ),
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
                      // The menu, in the grown body.
                      Positioned(
                        left: 0,
                        right: 0,
                        top: top + 8,
                        bottom: box.maxHeight - artBottom,
                        child: IgnorePointer(
                          ignoring: _menu == _Menu.closed,
                          child: Opacity(
                            opacity: ((t - 0.7) / 0.3).clamp(0.0, 1.0),
                            child: _menu == _Menu.queue
                                // Pulled down past its top, the queue closes the menu
                                // too (the list takes the swipe otherwise).
                                ? NotificationListener<
                                    ScrollUpdateNotification
                                  >(
                                    onNotification: (n) {
                                      if (n.metrics.pixels < -80 &&
                                          _menu != _Menu.closed) {
                                        _setMenu(_Menu.closed);
                                      }
                                      return false;
                                    },
                                    child: _Queue(
                                      music: _music,
                                      onBack: () => _setMenu(_Menu.list),
                                    ),
                                  )
                                : _MenuList(
                                    music: _music,
                                    onQueue: () => _setMenu(_Menu.queue),
                                    onClose: () => _setMenu(_Menu.closed),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      );
    },
  );
}

/// The ring grown [t] (0–1) into the menu, in the page's coordinates (Figma
/// M07 C · Menu open · D): the ring (centre [c], radius [r]), a body to the
/// screen's edges from its top down to the art's bottom, and between them a
/// neck that curves tangent to both, as the pods' do (its radius a third of
/// the ring's). Closed, just the ring; growing, the body rises out of the
/// ring's top and widens as the neck forms.
/// In two steps over [t]: to 0.4 the necks curve out of the ring's top
/// into a lip across the screen; after, the body slides up from it.
Path _menuShape(Offset c, double r, double w, double artBottom, double t) {
  final ring = Path()..addOval(Rect.fromCircle(center: c, radius: r));
  if (t <= 0.001) return ring;
  final curve = HonuPod.growCurve;
  final out = curve.transform((t / 0.4).clamp(0.0, 1.0));
  final up = curve.transform(((t - 0.4) / 0.6).clamp(0.0, 1.0));
  final bottom = ui.lerpDouble(c.dy - r * 0.6, artBottom, out)!;
  final top = ui.lerpDouble(bottom, 0, up)!;
  final rf = math.max(0.5, r * 0.335 * out);
  final fy = bottom + rf;
  final dy = c.dy - fy;
  final fx = c.dx + math.sqrt(math.max(0, math.pow(r + rf, 2) - dy * dy));
  final half = math.max(ui.lerpDouble(r * 0.5, w / 2, out)!, fx - c.dx);
  final x0 = c.dx - half, x1 = c.dx + half;
  final a = math.atan2(c.dy - fy, c.dx - fx); // fillet centre to ring centre
  final p = math.atan2(fy - c.dy, fx - c.dx); // ring centre to fillet centre
  final shape = Path()
    ..moveTo(x0, top)
    ..lineTo(x1, top)
    ..lineTo(x1, bottom)
    ..lineTo(fx, bottom)
    ..arcTo(
      Rect.fromCircle(center: Offset(fx, fy), radius: rf),
      -math.pi / 2,
      a - 1.5 * math.pi,
      false,
    )
    ..arcTo(Rect.fromCircle(center: c, radius: r), p, math.pi - 2 * p, false)
    ..arcTo(
      Rect.fromCircle(center: Offset(2 * c.dx - fx, fy), radius: rf),
      math.pi - a,
      a - 1.5 * math.pi,
      false,
    )
    ..lineTo(x0, bottom)
    ..close();
  return Path.combine(PathOperation.union, shape, ring);
}

class _PathClip extends CustomClipper<Path> {
  _PathClip(this.path);
  final Path path;
  @override
  Path getClip(Size size) => path;
  @override
  bool shouldReclip(_PathClip old) => old.path != path;
}

/// The ring's plastic (Figma M07, "Ring · plastic (raised)") on the grown
/// [shape]: its socket fading as it grows, a drop shadow, the tint at 85 %,
/// a light-to-dark sheen, inner light above and shade below. The hole is
/// cut out; Figma's background blur is the BackdropFilter under it.
class _ShapePainter extends CustomPainter {
  const _ShapePainter({
    required this.shape,
    required this.centre,
    required this.ringR,
    required this.base,
    required this.socket,
  });
  final Path shape;
  final Offset centre;
  final double ringR;
  final Color base;
  final double socket;

  @override
  void paint(Canvas canvas, Size size) {
    final s = ringR / 148;
    final hole = Path()
      ..addOval(Rect.fromCircle(center: centre, radius: ringR * 0.55));
    final body = Path.combine(PathOperation.difference, shape, hole);
    final pen = _Plastic(canvas, s);
    if (socket > 0) {
      final disc = Path()
        ..addOval(Rect.fromCircle(center: centre, radius: 155 * s));
      canvas.drawPath(
        disc.shift(Offset(0, s)),
        Paint()..color = _white.withValues(alpha: 0.07 * socket),
      );
      canvas.drawPath(
        disc,
        Paint()..color = _black.withValues(alpha: 0.14 * socket),
      );
      pen.inner(disc, 3, 8, _black.withValues(alpha: 0.35 * socket));
    }
    canvas.drawPath(
      body.shift(Offset(0, 14 * s)),
      Paint()
        ..color = _black.withValues(alpha: 0.32)
        ..maskFilter = pen.blur(30),
    );
    canvas.drawPath(
      body,
      Paint()
        ..color = Color.alphaBlend(
          _white.withValues(alpha: 0.06),
          base,
        ).withValues(alpha: 0.85),
    );
    canvas.drawPath(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _white.withValues(alpha: 0.16),
            _black.withValues(alpha: 0.34),
          ],
        ).createShader(body.getBounds()),
    );
    pen.inner(body, 6, 11, _white.withValues(alpha: 0.16));
    pen.inner(body, -4, 18, _black.withValues(alpha: 0.32));
  }

  @override
  bool shouldRepaint(_ShapePainter old) =>
      old.shape != shape || old.base != base || old.socket != socket;
}

const _black = Color(0xFF000000);
const _white = Color(0xFFFFFFFF);

/// Figma's blur and inner shadow, at the wheel's scale [s].
class _Plastic {
  _Plastic(this.canvas, this.s);
  final Canvas canvas;
  final double s;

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
}

/// The wheel (Figma M07): a raised plastic ring in a soft socket, the base
/// showing through its hole. Taps on its quarters press MENU, previous,
/// next and play/pause (the hole plays and pauses too); a finger going round
/// it reports how far it has turned.
class _ClickWheel extends StatefulWidget {
  const _ClickWheel({
    required this.size,
    required this.base,
    required this.accent,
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
  final Color accent; // the art's, as the desktop queue's equaliser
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
                  sage: widget.accent,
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

  // Figma's wheel (M07, "Click wheel"), sizes Figma's (310 with the
  // socket) scaled: the raised ridge, the sunken hole and the progress. The
  // socket and the plastic ring are [_ShapePainter]'s, as the ring grows
  // into the menu.
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 310;
    final o = size.center(Offset.zero);
    final ringR = 148 * s;
    final holeR = ringR * 0.55;
    final ridgeR = 139 * s;
    final pen = _Plastic(canvas, s);
    final blur = pen.blur;
    final inner = pen.inner;

    Path donut(Offset c, double outer, double inner) => Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: c, radius: outer))
      ..addOval(Rect.fromCircle(center: c, radius: inner));
    Path disc(Offset c, double r) =>
        Path()..addOval(Rect.fromCircle(center: c, radius: r));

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
    // A column, not a list: four rows need no scrolling, and a swipe down
    // on them closes the menu.
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 12, 32, 12),
      child: Column(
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
      ),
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
