// Profile pictures: alone, stacked, and with their status.
part of 'nav.dart';

enum HonuStatus { online, away, doNotDisturb, invisible }

/// "Mika, away": a friend and their status, out loud.
String withStatus(String name, HonuStatus? status) => switch (status) {
  HonuStatus.online => '$name, online',
  HonuStatus.away => '$name, away',
  HonuStatus.doNotDisturb => '$name, do not disturb',
  HonuStatus.invisible || null => name,
};

/// A status in words.
String statusName(HonuStatus? status) => switch (status) {
  HonuStatus.online => 'Online',
  HonuStatus.away => 'Away',
  HonuStatus.doNotDisturb => 'Do not disturb',
  HonuStatus.invisible => 'Invisible',
  null => 'Offline',
};

/// Someone you can invite: they're here, so never offline.
String presentStatus(HonuStatus? status) => switch (status) {
  HonuStatus.invisible || null => statusName(HonuStatus.online),
  _ => statusName(status),
};

/// Round avatar with a 3 px status ring. Away and Do not disturb also
/// show a shape badge (status is never colour alone).
class HonuAvatar extends StatelessWidget {
  const HonuAvatar({
    super.key,
    required this.image,
    required this.name,
    this.status,
    this.diameter = 52,
    this.focused = false,
    this.onPlastic = false,
  });

  final Widget image;
  final String name;
  final HonuStatus? status;
  final double diameter;

  /// The cream focus ring, round the picture and under the badge.
  final bool focused;

  /// Sitting in a bead or a pod: that's the badge's plastic too.
  final bool onPlastic;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ring = switch (status) {
      HonuStatus.online => c.statusOnline,
      HonuStatus.away => c.statusAway,
      HonuStatus.doNotDisturb => c.statusDnd,
      _ => null,
    };
    final badge =
        status == HonuStatus.away || status == HonuStatus.doNotDisturb;
    // On a big picture the badge grows slower than the picture.
    final bead = diameter < 56 ? diameter * 0.38 : 21 + (diameter - 56) * 0.16;
    // Its middle on the picture's rim, at 45 degrees.
    final corner = diameter * 0.146 - bead / 2;
    return Semantics(
      label: withStatus(name, status),
      child: SizedBox(
        width: diameter,
        height: diameter,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // The picture and both rings, cut away under the badge: its
            // plastic is see-through.
            Positioned.fill(
              child: ClipPath(
                clipper: badge ? _BadgeCut(corner, bead) : null,
                clipBehavior: badge ? Clip.antiAlias : Clip.none,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: focused
                        ? Border.all(
                            color: c.focusFill,
                            // A pixel of it in under the picture, so no gap
                            // shows between them.
                            width: HonuEffects.ringWidth + 1,
                            strokeAlign: 0.5,
                          )
                        : null,
                  ),
                  child: Container(
                    foregroundDecoration: ring == null
                        ? null
                        : BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: ring, width: 3),
                          ),
                    child: ClipOval(child: image),
                  ),
                ),
              ),
            ),
            if (badge)
              Positioned(
                right: corner,
                bottom: corner,
                width: bead,
                height: bead,
                child: CustomPaint(
                  painter: onPlastic
                      ? null
                      : _StackBeads([
                          (Offset(bead / 2, bead / 2), bead / 2),
                        ], c.surfaceFloat),
                  child: Padding(
                    padding: EdgeInsets.all(bead * 0.22),
                    child: CustomPaint(painter: _StatusGlyph(status!, ring!)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// All but the badge's circle, [size] across and [corner] in from the
/// picture's bottom right.
class _BadgeCut extends CustomClipper<Path> {
  _BadgeCut(this.corner, this.size);
  final double corner, size;

  @override
  Path getClip(Size box) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect((Offset.zero & box).inflate(box.width))
    ..addOval(
      Rect.fromLTWH(
        box.width - corner - size,
        box.height - corner - size,
        size,
        size,
      ),
    );

  @override
  bool shouldReclip(_BadgeCut old) => old.corner != corner || old.size != size;
}

/// Warm placeholder portrait picked from the name, until profile pictures
/// load (shared by Who's watching and the Home avatar).
class ProfileTone extends StatelessWidget {
  const ProfileTone({super.key, required this.name});
  final String name;

  // Figma 00E: Sage, Sand, Clay, Moss, Dusk, Tide.
  static const _tones = [
    [Color(0xFFB5C499), Color(0xFF4E6040)],
    [Color(0xFFDEC79E), Color(0xFF7A6038)],
    [Color(0xFFD98C73), Color(0xFF7A3F2E)],
    [Color(0xFF8FA597), Color(0xFF2F4236)],
    [Color(0xFFB2A3C4), Color(0xFF4F4466)],
    [Color(0xFF9DB8B4), Color(0xFF34504D)],
  ];

  static List<Color> colors(String name) =>
      _tones[name.hashCode.abs() % _tones.length];

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _ToneStripes(colors(name)),
    child: const SizedBox.expand(),
  );
}

/// The tone's fade, top to bottom, painted as thin solid stripes: the box's
/// GPU drew larger gradient fills as two flat blocks (Figma 00E).
class _ToneStripes extends CustomPainter {
  _ToneStripes(this.colors);
  final List<Color> colors;

  static const _stripes = 96;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height / _stripes;
    final paint = Paint()..isAntiAlias = false;
    for (var i = 0; i < _stripes; i++) {
      paint.color = Color.lerp(colors[0], colors[1], i / (_stripes - 1))!;
      // A pixel of overlap so no seam shows between stripes.
      canvas.drawRect(Rect.fromLTWH(0, i * h, size.width, h + 1), paint);
    }
  }

  @override
  bool shouldRepaint(_ToneStripes old) => old.colors != colors;
}

/// "+N" in a face's place: how many more there are.
class MoreFace extends StatelessWidget {
  const MoreFace(this.n, {super.key});
  final int n;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.surfaceFloat,
    child: Center(
      // As big in any face, a phone's small ones too.
      child: FractionallySizedBox(
        widthFactor: 0.66,
        heightFactor: 0.6,
        child: FittedBox(
          child: Text(
            '+$n',
            style: HonuText.tileTitle.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Overlapping avatars (presence bar, avatars nested on a pod). The first
/// avatar sits on top, so each status badge (bottom-right) lands on top of
/// its neighbour and stays visible.
class HonuAvatarStack extends StatefulWidget {
  const HonuAvatarStack({
    super.key,
    required this.avatars,
    this.diameter = 52,
    this.overlap = 14,
    this.onOpen,
    this.beads = false,
  });

  final List<HonuAvatar> avatars;
  final double diameter;
  final double overlap;

  /// Sit each avatar in a plastic bead, as Home's row does (give a
  /// negative [overlap] so the beads have room).
  final bool beads;

  /// A click on avatar i (with the mouse): usually their profile. The
  /// avatar under the pointer comes forward with a cream ring (no grow), so it's
  /// clear which one a click opens.
  final ValueChanged<int>? onOpen;

  @override
  State<HonuAvatarStack> createState() => _HonuAvatarStackState();
}

class _HonuAvatarStackState extends State<HonuAvatarStack> {
  int? _hovered;

  @override
  Widget build(BuildContext context) {
    final HonuAvatarStack(:avatars, :diameter, :overlap, :onOpen) = widget;
    final step = diameter - overlap;
    final stack = _stack(context, step);
    if (!widget.beads) return stack;
    final rim = diameter / 6; // 64 beads round 48 avatars, as on Home
    return CustomPaint(
      painter: _StackBeads([
        for (var i = 0; i < avatars.length; i++)
          (
            Offset(rim + diameter / 2 + step * i, rim + diameter / 2),
            diameter / 2 + rim,
          ),
      ], context.colors.surfaceFloat),
      child: Padding(padding: EdgeInsets.all(rim), child: stack),
    );
  }

  Widget _stack(BuildContext context, double step) {
    final HonuAvatarStack(:avatars, :diameter, :onOpen) = widget;
    final cream = context.colors.focusFill;
    // Painted last-to-first so the first avatar ends up on top; the
    // hovered one on top of all.
    final order = [
      for (var i = avatars.length - 1; i >= 0; i--)
        if (i != _hovered) i,
      ?_hovered,
    ];
    return SizedBox(
      width: avatars.isEmpty ? 0 : step * (avatars.length - 1) + diameter,
      height: diameter,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final i in order)
            Positioned(
              key: ValueKey(i),
              left: step * i,
              top: 0,
              child: onOpen == null
                  ? avatars[i]
                  : MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onEnter: (_) => setState(() => _hovered = i),
                      onExit: (_) => setState(
                        () => _hovered = _hovered == i ? null : _hovered,
                      ),
                      child: HonuFocusable(
                        semanticLabel: withStatus(
                          avatars[i].name,
                          avatars[i].status,
                        ),
                        onSelect: () => onOpen(i),
                        // By keys too, the one you're on comes forward.
                        onFocusChange: (on) => setState(
                          () => _hovered = on
                              ? i
                              : _hovered == i
                              ? null
                              : _hovered,
                        ),
                        builder: (context, lit) => AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          foregroundDecoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: lit ? cream : cream.withValues(alpha: 0),
                              width: HonuEffects.ringWidth,
                              strokeAlign: BorderSide.strokeAlignOutside,
                            ),
                          ),
                          child: avatars[i],
                        ),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}

class _StackBeads extends CustomPainter {
  _StackBeads(this.beads, this.base);
  final List<(Offset, double)> beads;
  final Color base;

  @override
  void paint(Canvas canvas, Size size) => paintBeads(canvas, beads, base);

  @override
  bool shouldRepaint(_StackBeads old) =>
      old.base != base || old.beads.length != beads.length;
}

/// A status as a shape (never colour alone): a dot for Online, a moon for
/// Away, a bar for Do not disturb, a ring for Invisible.
class HonuStatusGlyph extends StatelessWidget {
  const HonuStatusGlyph(
    this.status, {
    super.key,
    this.size = 16,
    this.onFocus = false,
  });
  final HonuStatus status;
  final double size;

  /// On a focused (cream) button: darker sage, sand and clay made for
  /// cream, and Invisible in the focus ink. The usual colours were hard to
  /// see there.
  final bool onFocus;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _StatusGlyph(status, switch (status) {
          HonuStatus.invisible when onFocus => c.focusOn,
          HonuStatus.online when onFocus => const Color(0xFF5A6F4A),
          HonuStatus.away when onFocus => const Color(0xFF8C7244),
          HonuStatus.doNotDisturb when onFocus => const Color(0xFF954F39),
          HonuStatus.online => c.statusOnline,
          HonuStatus.away => c.statusAway,
          HonuStatus.doNotDisturb => c.statusDnd,
          HonuStatus.invisible => c.textSecondary,
        }),
      ),
    );
  }
}

class _StatusGlyph extends CustomPainter {
  _StatusGlyph(this.status, this.color);
  final HonuStatus status;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final d = size.width;
    final disc = Path()..addOval(Offset.zero & size);
    final paint = Paint()..color = color;
    if (status == HonuStatus.online) return canvas.drawPath(disc, paint);
    if (status == HonuStatus.invisible) {
      return canvas.drawCircle(
        Offset(d / 2, d / 2),
        d * 0.38,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = d * 0.16,
      );
    }
    final Path cut;
    if (status == HonuStatus.away) {
      cut = Path()
        ..addOval(Rect.fromLTWH(d * 0.38, -d * 0.14, d * 0.78, d * 0.78));
    } else {
      final h = d * 0.18 < 2 ? 2.0 : d * 0.18;
      cut = Path()..addRect(Rect.fromLTWH(d * 0.21, (d - h) / 2, d * 0.58, h));
    }
    canvas.drawPath(Path.combine(PathOperation.difference, disc, cut), paint);
  }

  @override
  bool shouldRepaint(_StatusGlyph old) =>
      old.status != status || old.color != color;
}
