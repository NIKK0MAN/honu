// Now Playing's click wheel and the seek ring round its art.
part of 'phone_now_playing.dart';

/// The wheel (Figma M07): a raised plastic ring in a soft socket, the base
/// showing through its hole. Taps on its quarters press MENU, previous,
/// next and play/pause (the hole plays and pauses too); a finger going round
/// it reports where on the seek ring it is.
class _ClickWheel extends StatefulWidget {
  const _ClickWheel({
    required this.size,
    required this.accent,
    required this.ink,
    required this.progress,
    required this.playing,
    required this.onMenu,
    required this.onPrevious,
    required this.onNext,
    required this.onPlayPause,
    required this.onScrub,
    required this.onScrubEnd,
    required this.total,
    required this.onSeek,
    this.cover,
    this.film = false,
  });
  final Path? cover;

  /// A film's remote: back and on 10 seconds at the sides.
  final bool film;
  final double size;
  final Color accent; // the seek ring's
  final Color ink; // its labels', to read on the ring
  final ValueListenable<double> progress;
  final bool playing;
  final VoidCallback onMenu, onPrevious, onNext, onPlayPause;
  final ValueChanged<double> onScrub;
  final VoidCallback onScrubEnd;

  /// Its length, and a jump in it: VoiceOver's swipe up and down on the
  /// middle, 10 seconds each.
  final Duration total;
  final ValueChanged<Duration> onSeek;

  @override
  State<_ClickWheel> createState() => _ClickWheelState();
}

class _ClickWheelState extends State<_ClickWheel> {
  double _at = 0; // where on the seek ring the finger is, in turns
  double? _last; // the finger's last angle
  Offset _down = Offset.zero; // where the finger landed
  bool _moved = false; // far enough to be a turn, not a tap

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
    final s = widget.size;
    // Each centred on the middle of the ring's band, between its outer edge
    // and the hole.
    Widget label(
      Widget child,
      Alignment where,
      String name,
      VoidCallback press,
    ) => Positioned.fill(
      child: Transform.translate(
        offset: Offset(where.x, where.y) * (s * 0.37),
        // The wheel tells taps itself: this is only for VoiceOver.
        child: Center(
          child: Semantics(
            container: true,
            button: true,
            label: name,
            onTap: press,
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: phoneControl,
                minHeight: phoneControl,
              ),
              child: Center(widthFactor: 1, heightFactor: 1, child: child),
            ),
          ),
        ),
      ),
    );
    // The wheel takes the finger the moment it lands, so the page's swipe
    // back and Now Playing's swipe down never win a turn; it tells a tap
    // (barely moved) from a turn itself.
    return RawGestureDetector(
      gestures: {
        _EagerPan: GestureRecognizerFactoryWithHandlers<_EagerPan>(
          _EagerPan.new,
          (r) => r
            ..onStart = (e) {
              _down = e.localPosition;
              _moved = false;
              final d = e.localPosition - _centre;
              _last = math.atan2(d.dy, d.dx);
              _at = ringAt(d, widget.progress.value);
            }
            ..onUpdate = (e) {
              if (!_moved && (e.localPosition - _down).distance < 12) return;
              _moved = true;
              final d = e.localPosition - _centre;
              final a = math.atan2(d.dy, d.dx);
              var step = a - (_last ?? a);
              // Across the ±π seam, the short way round.
              if (step > math.pi) step -= 2 * math.pi;
              if (step < -math.pi) step += 2 * math.pi;
              _last = a;
              _at += step / (2 * math.pi);
              widget.onScrub(_at);
            }
            ..onEnd = (_) {
              _moved ? widget.onScrubEnd() : _tap(_down);
            }
            ..onCancel = () {
              if (_moved) widget.onScrubEnd();
            },
        ),
      },
      child: SizedBox.square(
        dimension: s,
        child: Stack(
          children: [
            const Positioned.fill(
              child: BakedPaint(bleed: 0, painter: _WheelPainter()),
            ),
            Positioned.fill(
              child: ValueListenableBuilder(
                valueListenable: widget.progress,
                builder: (context, progress, _) => _SeekRing(
                  progress: progress,
                  sage: widget.accent,
                  cover: widget.cover,
                ),
              ),
            ),
            label(
              PhoneFixedText(
                child: Text(
                  HonuText.label('Menu'),
                  style: HonuPhoneText.label.copyWith(
                    color: widget.ink.withValues(alpha: 0.8),
                  ),
                ),
              ),
              Alignment.topCenter,
              'Menu',
              widget.onMenu,
            ),
            label(
              HonuIcon(
                widget.film ? HonuIcons.rw : HonuIcons.prev,
                size: 20,
                color: widget.ink,
              ),
              Alignment.centerLeft,
              widget.film ? 'Back 10 seconds' : 'Previous',
              widget.onPrevious,
            ),
            label(
              HonuIcon(
                widget.film ? HonuIcons.ff : HonuIcons.next,
                size: 20,
                color: widget.ink,
              ),
              Alignment.centerRight,
              widget.film ? 'Forward 10 seconds' : 'Next',
              widget.onNext,
            ),
            label(
              HonuIcon(
                widget.playing ? HonuIcons.pause : HonuIcons.play,
                size: 20,
                color: widget.ink,
              ),
              Alignment.bottomCenter,
              widget.playing ? 'Pause' : 'Play',
              widget.onPlayPause,
            ),
            Center(
              child: ValueListenableBuilder(
                // No reader on: nothing to rebuild as the song goes.
                valueListenable: SemanticsBinding.instance.semanticsEnabled
                    ? widget.progress
                    : const AlwaysStoppedAnimation<double>(0),
                builder: (context, progress, child) {
                  final spoken = spokenSeek(
                    widget.total * progress.clamp(0, 1),
                    widget.total,
                    (by) => widget.onSeek(
                      widget.total * widget.progress.value.clamp(0, 1) +
                          Duration(seconds: by),
                    ),
                  );
                  return Semantics(
                    container: true,
                    slider: true,
                    label: 'Position',
                    value: spoken.at,
                    increasedValue: spoken.up,
                    decreasedValue: spoken.down,
                    onIncrease: spoken.more,
                    onDecrease: spoken.less,
                    child: child,
                  );
                },
                child: SizedBox.square(dimension: s * 0.4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A pan that wins the moment the finger lands (see the wheel).
class _EagerPan extends PanGestureRecognizer {
  _EagerPan();

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter();

  // Figma's wheel (M07, "Click wheel"), sizes Figma's (310 with the
  // socket) scaled: the raised ridge and the sunken hole. The progress is
  // [_SeekRing]'s; the socket and the plastic ring are [_ShapePainter]'s,
  // as the ring grows into the menu.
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
  }

  @override
  bool shouldRepaint(_WheelPainter old) => false;
}

/// The song's progress (Figma "Seek 4 · Sunken channel"): in the channel
/// between the ring and its socket, sunk (shaded from above), in the art's
/// colour. Its shade never moves, so only the arc is drawn as it goes.
class _SeekRing extends StatelessWidget {
  const _SeekRing({
    required this.progress,
    required this.sage,
    this.cover,
    this.underTray = false,
  });
  final double progress;
  final Color sage;
  final Path? cover; // the tray's shape: no seek ring under it

  /// Only the seek ring's part under [cover] (drawn beneath the tray).
  final bool underTray;

  @override
  Widget build(BuildContext context) {
    final ring = CustomPaint(
      painter: _SeekArc(progress, sage),
      // Kept while there's nothing to shade, so its picture is too.
      child: Opacity(
        opacity: progress > 0 ? 1 : 0,
        child: const BakedPaint(
          bleed: 0,
          painter: _SeekShade(),
          child: SizedBox.expand(),
        ),
      ),
    );
    final cover = this.cover;
    return ClipPath(
      clipBehavior: cover == null ? Clip.none : Clip.antiAlias,
      clipper: cover == null ? null : _SeekClip(cover, underTray),
      child: ring,
    );
  }
}

/// The seek ring's part under the tray's shape, or the rest of it.
class _SeekClip extends CustomClipper<Path> {
  const _SeekClip(this.cover, this.underTray);
  final Path cover;
  final bool underTray;

  @override
  Path getClip(Size size) => underTray
      ? cover
      : Path.combine(
          PathOperation.difference,
          Path()..addRect(Offset.zero & size),
          cover,
        );

  @override
  bool shouldReclip(_SeekClip old) =>
      old.cover != cover || old.underTray != underTray;
}

/// The channel's radii, outer and inner, for a wheel [size].
(double, double) _channel(Size size) =>
    (155 * size.width / 310, 148 * size.width / 310);

class _SeekArc extends CustomPainter {
  const _SeekArc(this.progress, this.sage);
  final double progress;
  final Color sage;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final (outer, inner) = _channel(size);
    canvas.drawArc(
      Rect.fromCircle(
        center: size.center(Offset.zero),
        radius: (inner + outer) / 2,
      ),
      -math.pi / 2,
      progress * 2 * math.pi,
      false,
      Paint()
        ..color = sage.withValues(alpha: 0.95)
        ..style = PaintingStyle.stroke
        ..strokeWidth = outer - inner
        ..strokeCap = StrokeCap.butt,
    );
  }

  @override
  bool shouldRepaint(_SeekArc old) =>
      old.progress != progress || old.sage != sage;
}

class _SeekShade extends CustomPainter {
  const _SeekShade();

  @override
  void paint(Canvas canvas, Size size) {
    final (outer, inner) = _channel(size);
    final o = size.center(Offset.zero);
    _Plastic(canvas, size.width / 310).inner(
      Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: o, radius: outer)),
        Path()..addOval(Rect.fromCircle(center: o, radius: inner)),
      ),
      2,
      3,
      _black.withValues(alpha: 0.45),
    );
  }

  @override
  bool shouldRepaint(_SeekShade old) => false;
}
