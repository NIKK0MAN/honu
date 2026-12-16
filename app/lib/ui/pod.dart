// The pod (PRD PL-0): one player control for video, music, social and
// confirmations. A 150 px circle joined to a 540×104 pill, 660×150 overall,
// glass with a 1 px hairline, background blur and the Pod shadow.
// D-pad left/right walks along it (normal directional focus).
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'focusable.dart';
import 'icons.dart';
import 'layout.dart';
import 'plastic.dart';
import 'pod_lane.dart';
import 'theme.dart';
import 'tokens.dart';

/// Where a perch (the mini player's disc, a nested face) sits on the pill:
/// over the gap between its last two buttons, then stepping left. A
/// phone's bigger buttons move it a little; its faces are 62 across.
double get podPerchX => phoneLayout ? 575 : 580;
double get podPerchStep => phoneLayout ? 66 : 60;
double get podPerchSize => phoneLayout ? 62 : 56;

/// Outline of the pod in a 660×150 box (Figma "Soft · Pod over colour"):
/// a 150 px circle and a 510×104 pill, joined by a neck that curves into
/// both. With [up] > 0 the pill grows a panel that many px upwards (pod
/// menus, Figma 09b): one shape, the box then 150 + [up] tall. [perches]:
/// circles grown out of the pill's top edge (a jam's people, a disc),
/// each at its centre x with how far it has grown (0–1).
Path podShape({double up = 0, List<(double, double)> perches = const []}) =>
    _plasticShape(up, perches, ridge: false);

/// The raised ridge inside [podShape]: a collar round the circle and a
/// band along the pill, joined the same way.
Path podRidge({double up = 0, List<(double, double)> perches = const []}) =>
    _plasticShape(up, perches, ridge: true);

Path _plasticShape(
  double up,
  List<(double, double)> perches, {
  required bool ridge,
}) {
  // Body, then the ridge 8 in (13 on the pill, 11 at its right end).
  final inset = ridge ? 13.0 : 0.0;
  final left = ridge ? 164.0 : 150.0, right = ridge ? 649.0 : 660.0;
  final r = ridge ? 39.0 : 52.0;
  final centre = Offset(75, up + 75);
  final circleR = ridge ? 67.0 : 75.0;
  var shape = Path()..addOval(Rect.fromCircle(center: centre, radius: circleR));
  shape = _union(
    shape,
    Path()..addRRect(
      RRect.fromLTRBR(
        left,
        up + 23 + inset,
        right,
        up + 127 - inset,
        Radius.circular(r),
      ),
    ),
  );
  // A menu's panel: its top edge rises with the menu (it starts as the
  // pill's own top) and its top corners ease from the pill's round ends to
  // the panel's 40, so nothing jumps as it opens.
  final top = podTop(up) + inset;
  final topR = r + (40 - inset - r) * (up / 60).clamp(0.0, 1.0);
  if (up > 0) {
    shape = _union(
      shape,
      Path()..addRRect(
        RRect.fromLTRBAndCorners(
          left,
          top,
          right,
          up + 127 - inset,
          topLeft: Radius.circular(topR),
          topRight: Radius.circular(topR),
          bottomLeft: Radius.circular(r),
          bottomRight: Radius.circular(r),
        ),
      ),
    );
  }
  // The neck: curves tangent to the circle and to the pill's end (or, a
  // menu open, its straight side). Radii as in Figma: the body meets the
  // circle 36 px above and below its middle.
  final cap = Offset(left + r, up + 75);
  shape = _union(
    shape,
    _neck(
      centre,
      circleR,
      top: Offset(left + topR, top + topR),
      topR: topR,
      lineX: left,
      capR: r,
      bottom: cap,
      radius: ridge ? 22.257 : 13.222,
    ),
  );
  // Perches: a third over the pill's top edge when grown; growing, they
  // rise out of it.
  final line = podTop(up);
  for (final (x, t) in perches) {
    if (t <= 0.02) continue;
    final c = Offset(x, line + (13.667 - 23) * t);
    final pr = (ridge ? 31.0 : 34.0) * t;
    shape = _union(
      shape,
      Path()..addOval(Rect.fromCircle(center: c, radius: pr)),
    );
    if (!ridge) {
      // The pill's rounded right end (the menu panel's corner when open).
      final cap = Offset(right - topR, top + topR);
      final capR = topR;
      shape = _union(shape, _perchNeck(c, pr, line, 10 * t, cap, capR));
    }
  }
  return shape;
}

Path _union(Path a, Path b) => Path.combine(PathOperation.union, a, b);

/// The pod's top edge in its box with a menu [up] tall: the pill's top
/// (23) closed, rising to the box's top as the menu opens.
double podTop(double up) => math.max(0, 23 - up);

/// Where a circle of radius [rf] touches both the circle ([c1], [r1]) and
/// the other side: a circle ([c2], [r2]) or, [c2] null, the line x = [lineX].
/// [s] −1 for the join above, 1 below.
({Offset p, Offset t1, Offset t2}) _fillet(
  Offset c1,
  double r1,
  Offset? c2,
  double r2,
  double lineX,
  int s,
  double rf,
) {
  Offset p, t2;
  if (c2 != null) {
    final d = (c2 - c1).distance, a = r1 + rf, b = r2 + rf;
    final e = (c2 - c1) / d;
    final along = (a * a - b * b + d * d) / (2 * d);
    final h = math.sqrt(math.max(0, a * a - along * along));
    final base = c1 + e * along;
    final p1 = base + Offset(-e.dy, e.dx) * h,
        p2 = base - Offset(-e.dy, e.dx) * h;
    p = s < 0 ? (p1.dy < p2.dy ? p1 : p2) : (p1.dy > p2.dy ? p1 : p2);
    t2 = c2 + (p - c2) * (r2 / (r2 + rf));
  } else {
    final px = lineX - rf;
    p = Offset(
      px,
      c1.dy + s * math.sqrt(math.pow(r1 + rf, 2) - math.pow(px - c1.dx, 2)),
    );
    t2 = Offset(lineX, p.dy);
  }
  return (p: p, t1: c1 + (p - c1) * (r1 / (r1 + rf)), t2: t2);
}

/// Arc from [a] to [b] round [p], the short way.
void _arc(Path path, Offset p, Offset a, Offset b, double rf) {
  var d = (b - p).direction - (a - p).direction;
  while (d > math.pi) {
    d -= 2 * math.pi;
  }
  while (d < -math.pi) {
    d += 2 * math.pi;
  }
  path.arcToPoint(b, radius: Radius.circular(rf), clockwise: d > 0);
}

Path _neck(
  Offset c1,
  double r1, {
  required Offset top,
  required double topR,
  required Offset bottom,
  required double lineX,
  required double capR,
  required double radius,
}) {
  // Round the top corner [top] while the join meets it above its middle;
  // lower, the panel's straight side (both give the same join there).
  var a = _fillet(c1, r1, top, topR, lineX, -1, radius);
  if (a.p.dy > top.dy) a = _fillet(c1, r1, null, 0, lineX, -1, radius);
  final b = _fillet(c1, r1, bottom, capR, lineX, 1, radius);
  final path = Path()..moveTo(a.t1.dx, a.t1.dy);
  _arc(path, a.p, a.t1, a.t2, radius);
  path.lineTo(b.t2.dx, b.t2.dy);
  _arc(path, b.p, b.t2, b.t1, radius);
  return path..close();
}

/// A perch's joins to the pill's top edge (y = [line]), left and right.
/// Past the edge's straight part the right join curves into the pill's
/// rounded end ([cap], radius [capR]) instead, leaving no notch.
Path _perchNeck(
  Offset c,
  double r,
  double line,
  double rf,
  Offset cap,
  double capR,
) {
  if (rf < 0.5) return Path();
  final dy = line - rf - c.dy;
  final dx = math.sqrt(math.max(0, math.pow(r + rf, 2) - dy * dy));
  final pl = Offset(c.dx - dx, line - rf), pr = Offset(c.dx + dx, line - rf);
  final t1l = c + (pl - c) * (r / (r + rf));
  final left = Path()
    ..moveTo(c.dx, c.dy)
    ..lineTo(t1l.dx, t1l.dy);
  _arc(left, pl, t1l, Offset(pl.dx, line), rf);
  left
    ..lineTo(c.dx, line)
    ..close();
  final right = Path()..moveTo(c.dx, c.dy);
  if (pr.dx <= cap.dx) {
    final t1r = c + (pr - c) * (r / (r + rf));
    right
      ..lineTo(c.dx, line)
      ..lineTo(pr.dx, line);
    _arc(right, pr, Offset(pr.dx, line), t1r, rf);
  } else {
    final f = _fillet(c, r, cap, capR, 0, -1, rf);
    right.lineTo(f.t1.dx, f.t1.dy);
    _arc(right, f.p, f.t1, f.t2, rf);
    right.lineTo(cap.dx, cap.dy);
  }
  return _union(left, right..close());
}

/// A pod surface in [art]'s hue at one fixed brightness, so text and
/// status colours keep their contrast whatever the art: as bright as
/// option C on Figma 00D (#3A4836), a little above Moss lift, so colours
/// show.
Color podTone(Color art) => _tone(
  art,
  const Color(0xFF3A4836).computeLuminance(),
  0.45,
).withValues(alpha: 0.92);

/// A page's ground in [art]'s hue (details): much
/// darker than its pods, so they stand out lighter and every text colour
/// keeps its contrast on it (a test checks).
Color sheetTone(Color art) => _tone(art, 0.011, 0.35);

/// [art]'s hue, gently saturated, at the lightness giving [luminance].
Color _tone(Color art, double luminance, double maxSaturation) {
  final hsl = HSLColor.fromColor(art);
  // Grey art gives a near-grey tone; colourful art a gentle tint of it
  // (pale colours need more saturation to show).
  final saturation = (hsl.saturation * 0.9).clamp(0.08, maxSaturation);
  final target = luminance;
  // Find the lightness that matches the default pod's brightness.
  var lo = 0.0, hi = 0.6;
  for (var i = 0; i < 16; i++) {
    final mid = (lo + hi) / 2;
    final l = HSLColor.fromAHSL(
      1,
      hsl.hue,
      saturation,
      mid,
    ).toColor().computeLuminance();
    if (l < target) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return HSLColor.fromAHSL(1, hsl.hue, saturation, lo).toColor();
}

/// A page beside its art (details, album, Now Playing, artist, book)
/// grounded in the art's colour ([sheetTone]): the background and
/// everything drawn in the ground. No art: the plain ground.
class ArtGround extends StatelessWidget {
  const ArtGround({super.key, required this.tint, required this.builder});

  final Color? tint;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final tint = this.tint;
    if (tint == null) return builder(context);
    final ground = sheetTone(tint);
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: ground,
        extensions: [context.colors.copyWith(ground: ground)],
      ),
      child: Builder(builder: builder),
    );
  }
}

/// The plastic's base: [tint] (the art's colour) as the pods take it,
/// translucent, else the frosted float.
Color plasticBase(BuildContext context, Color? tint) => tint == null
    ? context.colors.surfaceFloat
    : podTone(tint).withValues(alpha: 0.72);

/// [art]'s hue as an accent (the playing ring, the equaliser): as bright
/// as [sage] (the theme's), so it reads where sage does; grey art (or
/// none) keeps sage.
Color artAccent(BuildContext context, Color? art, {Color? sage}) {
  sage ??= context.colors.accentSage;
  if (art == null) return sage;
  final hsl = HSLColor.fromColor(art);
  // Blurs average the cover, so even colourful art comes out muted: only
  // real greys keep sage.
  if (hsl.saturation < 0.03 || hsl.lightness < 0.02) return sage;
  final saturation = (hsl.saturation * 1.6).clamp(0.4, 0.8);
  final target = sage.computeLuminance();
  var lo = 0.0, hi = 1.0;
  for (var i = 0; i < 16; i++) {
    final mid = (lo + hi) / 2;
    final l = HSLColor.fromAHSL(
      1,
      hsl.hue,
      saturation,
      mid,
    ).toColor().computeLuminance();
    if (l < target) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return HSLColor.fromAHSL(1, hsl.hue, saturation, lo).toColor();
}

class HonuPod extends StatefulWidget {
  const HonuPod({
    super.key,
    required this.circle,
    required this.content,
    this.menu,
    this.menuHeight = 0,
    this.onDismiss,
    this.tint,
    this.nest,
    this.nestCount,
    this.nestChanges,
    this.disc,
  });

  /// How many sit on the pill (each 60 px along, right to left; the pill
  /// grows a perch for each): [nest]'s, or avatars placed over the pod by
  /// its page (an open status pod). And what tells when that changes.
  final int Function()? nestCount;
  final Listenable? nestChanges;

  /// Grows the mini player's disc perch, whatever the page (the phone's
  /// pages, which have no [PodPage]); null: as the page nests.
  final bool? disc;

  /// Sits on the pill's top edge at its right (a jam's people, Figma 11j,
  /// 11m), as avatars nest on an open status pod. Rides up with a menu,
  /// as the mini player's disc does.
  final Widget? nest;

  /// The main colour of what the pod is for (its art's average); dark
  /// pods take its hue, toned like the default pod (see [podTone]).
  final Color? tint;

  /// Sits in the circle (up to 130 px: a play button, a disc, an avatar).
  final Widget circle;

  /// Sits in the pill, vertically centred, from x 176 to the right end.
  final Widget content;

  /// A menu growing out of the pill (PRD: pod choices grow upwards out of
  /// the pod), [menuHeight] tall; the circle stays where it is.
  final Widget? menu;
  final double menuHeight;

  /// A click outside the pod while its menu is open: close the menu.
  final VoidCallback? onDismiss;

  /// How long a menu takes to grow out (or back in), and a level to
  /// resize: every pod menu in the app, and the mini player's disc riding
  /// on top of one.
  static const growTime = Duration(milliseconds: 220);
  static const growCurve = Curves.easeInOutCubic;

  /// How far the pill's top edge moves up when a menu [menuHeight] tall is
  /// open: the menu, plus the gap above a closed pill (an open pod's
  /// shape reaches the top of its box).
  static double riseFor(double menuHeight) =>
      menuHeight <= 0 ? 0 : menuHeight + 23;

  @override
  State<HonuPod> createState() => _HonuPodState();
}

class _HonuPodState extends State<HonuPod> {
  // The menu on show: kept while it shrinks away after closing.
  Widget? _menu;
  double _menuHeight = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.menu != null) {
      _menu = widget.menu;
      _menuHeight = widget.menuHeight;
    }
    final closing = widget.menu == null;
    return TapRegion(
      onTapOutside: closing || widget.onDismiss == null
          ? null
          : (_) => widget.onDismiss!(),
      child: Focus(
        // The pod as a group, for moving along it ([moveAlongPod]).
        canRequestFocus: false,
        skipTraversal: true,
        child: _PodMarker(
          child: ListenableBuilder(
            listenable: Listenable.merge([
              widget.nestChanges,
              if (podPageNests(context)) perchedDisc,
            ]),
            builder: (context, _) => _perched(context, closing),
          ),
        ),
      ),
    );
  }

  // Perches grown out of the pill: the nest's faces and the mini player's
  // disc, both riding up with a menu.
  List<double> _faces = const [];

  Widget _perched(BuildContext context, bool closing) {
    final faces = [
      for (var k = 0; k < (widget.nestCount?.call() ?? 0); k++)
        podPerchX - podPerchStep * k,
    ];
    final disc = widget.disc ?? (podPageNests(context) && perchedDisc.value);
    if (faces.isNotEmpty) _faces = faces;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: faces.isEmpty ? 0.0 : 1.0),
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
      builder: (context, facesT, _) => TweenAnimationBuilder<double>(
        tween: Tween(end: disc ? 1.0 : 0.0),
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
        builder: (context, discT, _) => _grown(
          context,
          closing,
          [for (final x in _faces) (x, facesT)],
          (podPerchX, discT),
        ),
      ),
    );
  }

  Widget _grown(
    BuildContext context,
    bool closing,
    List<(double, double)> faces,
    (double, double) disc,
  ) {
    final c = context.colors;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: closing ? 0.0 : widget.menuHeight),
      duration: HonuPod.growTime,
      curve: HonuPod.growCurve,
      onEnd: () {
        if (widget.menu == null && _menu != null) {
          setState(() => _menu = null);
        }
      },
      // Drawn at full size, scaled down on desktop ([podScale]).
      builder: (context, up, _) {
        // The faces sit on the pod's top edge, riding up as it grows.
        final perches = [
          for (final f in faces)
            if (f.$2 > 0.02) f,
          if (disc.$2 > 0.02) disc,
        ];
        return SizedBox(
          width: HonuSize.pod.width * podScale,
          height: (HonuSize.pod.height + up) * podScale,
          child: FittedBox(
            alignment: Alignment.bottomLeft,
            child: SizedBox(
              width: HonuSize.pod.width,
              height: HonuSize.pod.height + up,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _PodShadow(c.shadow, up, perches),
                    ),
                  ),
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: ClipPath(
                        clipper: _PodClipper(up, perches),
                        child: BackdropFilter(
                          filter: ui.ImageFilter.blur(
                            sigmaX: HonuEffects.glassSigma,
                            sigmaY: HonuEffects.glassSigma,
                          ),
                          child: CustomPaint(
                            painter: _PodBody(
                              plasticBase(context, widget.tint),
                              up,
                              perches,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Its outline feathered, outside the clip.
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _PodEdge(
                          plasticBase(context, widget.tint),
                          up,
                          perches,
                        ),
                      ),
                    ),
                  ),
                  // Built as soon as it opens (its first row takes focus at
                  // once), uncovered as the pod grows.
                  if (_menu case final menu? when !(closing && up <= 0))
                    Positioned(
                      left: 150,
                      right: 0,
                      top: 0,
                      height: up + 10,
                      // Laid out at full height and uncovered as the pod
                      // grows, fading in with it.
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.bottomCenter,
                          minHeight: _menuHeight + 10,
                          maxHeight: _menuHeight + 10,
                          child: Opacity(
                            opacity: _menuHeight <= 0
                                ? 1
                                : (up / _menuHeight).clamp(0.0, 1.0),
                            child: ExcludeFocus(
                              excluding: closing,
                              child: menu,
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Keyed, so the menu coming and going doesn't rebuild these
                  // (the focused button would lose its highlight).
                  Positioned(
                    key: const ValueKey('circle'),
                    left: 10,
                    top: up + 10,
                    width: 130,
                    height: 130,
                    child: Center(child: widget.circle),
                  ),
                  // Pinned to the top: rides up as a menu grows.
                  if (widget.nest case final nest?)
                    Positioned(
                      key: const ValueKey('nest'),
                      right: 52,
                      top: podTop(up) + 56 / 3 - 56,
                      height: 56,
                      child: nest,
                    ),
                  // On a phone from the ridge's ends, 8 in: the buttons
                  // (centred in the pill) sit in its round ends.
                  Positioned(
                    key: const ValueKey('content'),
                    left: phoneLayout ? 172 : 176,
                    right: phoneLayout ? 19 : 24,
                    top: up + 23,
                    height: 104,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: widget.content,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The big round button in the pod's circle (play / pause, 126 px).
class PodCircleButton extends StatelessWidget {
  const PodCircleButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.autofocus = false,
    this.focusNode,
  });

  final HonuIcons icon;
  final String semanticLabel;
  final VoidCallback onPressed;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => _RoundButton(
    126,
    53,
    icon,
    semanticLabel,
    onPressed,
    autofocus,
    focusNode: focusNode,
  );
}

/// A small round button inside the pill (52 px, e.g. −10 s, settings).
class PodButton extends StatelessWidget {
  const PodButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.selected = false,
    this.focusNode,
    this.face,
  });

  final HonuIcons icon;
  final String semanticLabel;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  /// On (a favourite): the icon turns sage.
  final bool selected;

  /// Drawn in place of the icon when not focused (a download's ring).
  final Widget? face;

  // On a phone bigger (62), in the ridge's round ends with its shade
  // round them.
  @override
  Widget build(BuildContext context) => _RoundButton(
    phoneLayout ? 62 : 52,
    phoneLayout ? 26 : 22,
    icon,
    semanticLabel,
    onPressed,
    false,
    selected: selected,
    focusNode: focusNode,
    face: face,
  );
}

/// Video pod: play/pause circle; −10 s, +10 s, time and settings in the pill.
class HonuVideoPod extends StatelessWidget {
  const HonuVideoPod({
    super.key,
    required this.playing,
    required this.position,
    required this.duration,
    required this.onPlayPause,
    required this.onRewind,
    required this.onForward,
    this.onSettings,
    this.autofocus = true,
    this.playFocusNode,
    this.settingsFocusNode,
    this.menu,
    this.menuHeight = 0,
    this.tint,
    this.onVolume,
    this.volumeFocusNode,
    this.volumeOpen = false,
    this.onDismiss,
    this.lit = 0,
    this.skip,
  });

  /// −1 or 1: the −10 s or +10 s button lights up for a moment (the arrow
  /// keys skipped while the controls showed).
  final int lit;

  /// Skip intro (PRD PL-6, Figma 09f): a pill in place of the time while
  /// there's an intro, recap or credits to skip; [skip]'s node takes focus.
  final ({String label, VoidCallback onSkip, FocusNode node})? skip;

  /// See [HonuPod.onDismiss].
  final VoidCallback? onDismiss;

  final FocusNode? settingsFocusNode;

  /// Desktop: the speaker button, which opens the Volume menu ([menu] then
  /// holds it, and [volumeOpen] is true).
  final VoidCallback? onVolume;
  final FocusNode? volumeFocusNode;
  final bool volumeOpen;

  /// See [HonuPod.tint].
  final Color? tint;

  /// The play/pause circle's focus, so the player can return to it.
  final FocusNode? playFocusNode;

  /// The settings menu, grown out of the pill while open.
  final Widget? menu;
  final double menuHeight;

  final bool playing;
  final Duration position;
  final Duration duration;
  final VoidCallback onPlayPause;
  final VoidCallback onRewind;
  final VoidCallback onForward;

  /// Null: no settings button (a trailer has nothing to set).
  final VoidCallback? onSettings;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HonuPod(
      menu: menu,
      menuHeight: menuHeight,
      onDismiss: onDismiss,
      tint: tint,
      circle: PodCircleButton(
        icon: playing ? HonuIcons.pause : HonuIcons.play,
        semanticLabel: playing ? 'Pause' : 'Play',
        onPressed: onPlayPause,
        autofocus: autofocus,
        focusNode: playFocusNode,
      ),
      content: Row(
        spacing: 8,
        children: [
          PodButton(
            icon: HonuIcons.rw,
            semanticLabel: 'Rewind 10 seconds',
            selected: lit < 0,
            onPressed: onRewind,
          ),
          PodButton(
            icon: HonuIcons.ff,
            semanticLabel: 'Forward 10 seconds',
            selected: lit > 0,
            onPressed: onForward,
          ),
          Expanded(
            child: Center(
              // The pill fades and grows in over the time, and back.
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: ScaleTransition(
                    scale: Tween(begin: 0.9, end: 1.0).animate(anim),
                    child: child,
                  ),
                ),
                child: switch (skip) {
                  // A shade smaller where the time's space is tight (the TV
                  // pod has the least).
                  final s? => FittedBox(
                    key: ValueKey(s.label),
                    fit: BoxFit.scaleDown,
                    child: HonuButton(
                      label: s.label,
                      icon: HonuIcons.next,
                      size: HonuButtonSize.small,
                      // Lit by focus (it takes it as it appears), like
                      // any button: not once focus moves on.
                      focusNode: s.node,
                      onPressed: s.onSkip,
                    ),
                  ),
                  null => Text(
                    '${formatTime(position)} / ${formatTime(duration)}',
                    key: const ValueKey('time'),
                    style: HonuText.labelStyle.copyWith(color: c.textSecondary),
                  ),
                },
              ),
            ),
          ),
          if (onVolume case final open?)
            PodButton(
              icon: HonuIcons.volume,
              semanticLabel: 'Volume',
              onPressed: open,
              selected: volumeOpen,
              focusNode: volumeFocusNode,
            ),
          if (onSettings case final open?)
            PodButton(
              icon: HonuIcons.settings,
              semanticLabel: 'Settings',
              onPressed: open,
              selected: menu != null && !volumeOpen,
              focusNode: settingsFocusNode,
            )
          else if (onVolume == null)
            // Balances the rewind and forward buttons: the time stays
            // centred.
            const SizedBox(width: 52),
        ],
      ),
    );
  }
}

/// 1:05:09 / 21:12 style time, as shown in the pod.
String formatTime(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

class _RoundButton extends StatelessWidget {
  const _RoundButton(
    this.diameter,
    this.iconSize,
    this.icon,
    this.semanticLabel,
    this.onPressed,
    this.autofocus, {
    this.selected = false,
    this.focusNode,
    this.face,
  });

  final bool selected;
  final FocusNode? focusNode;
  final Widget? face;

  final double diameter;
  final double iconSize;
  final HonuIcons icon;
  final String semanticLabel;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HonuFocusable(
      onSelect: onPressed,
      autofocus: autofocus,
      focusNode: focusNode,
      semanticLabel: semanticLabel,
      builder: (context, focused) => PlasticFace(
        focused: focused,
        child: SizedBox.square(
          dimension: diameter,
          // A favourite's heart is filled, so it shows focused too.
          child: Center(
            child: face != null && !focused
                ? SizedBox.square(dimension: iconSize, child: face)
                : HonuIcon(
                    selected && icon == HonuIcons.heart
                        ? HonuIcons.heartFilled
                        : icon,
                    size: iconSize,
                    color: focused
                        ? c.focusOn
                        : selected
                        ? c.accentSage
                        : c.textPrimary,
                  ),
          ),
        ),
      ),
    );
  }
}

class _PodClipper extends CustomClipper<Path> {
  _PodClipper(this.up, this.perches);
  final double up;
  final List<(double, double)> perches;
  @override
  Path getClip(Size size) => podShape(up: up, perches: perches);
  @override
  bool shouldReclip(_PodClipper old) =>
      old.up != up || !listEquals(old.perches, perches);
}

/// The plastic: body, then its ridge (see plastic.dart).
class _PodBody extends CustomPainter {
  _PodBody(this.base, this.up, this.perches);
  final Color base;
  final double up;
  final List<(double, double)> perches;

  @override
  void paint(Canvas canvas, Size size) {
    paintPlasticBody(
      canvas,
      podShape(up: up, perches: perches),
      base: base,
    );
    paintPlasticRidge(canvas, podRidge(up: up, perches: perches));
  }

  @override
  bool shouldRepaint(_PodBody old) =>
      old.base != base || old.up != up || !listEquals(old.perches, perches);
}

/// Pod shadow: 0, 26 offset, 50 blur (Figma soft pod).
class _PodEdge extends CustomPainter {
  _PodEdge(this.base, this.up, this.perches);
  final Color base;
  final double up;
  final List<(double, double)> perches;

  @override
  void paint(Canvas canvas, Size size) =>
      paintSoftEdge(canvas, podShape(up: up, perches: perches), base);

  @override
  bool shouldRepaint(_PodEdge old) =>
      old.base != base || old.up != up || !listEquals(old.perches, perches);
}

class _PodShadow extends CustomPainter {
  _PodShadow(this.color, this.up, this.perches);
  final Color color;
  final double up;
  final List<(double, double)> perches;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      podShape(up: up, perches: perches).shift(const Offset(0, 26)),
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 25),
    );
  }

  @override
  bool shouldRepaint(_PodShadow old) =>
      old.color != color || old.up != up || !listEquals(old.perches, perches);
}

/// Whether [context] is inside a pod (its buttons are plastic).
bool isInPod(BuildContext context) =>
    context.getInheritedWidgetOfExactType<_PodMarker>() != null;

class _PodMarker extends InheritedWidget {
  const _PodMarker({required super.child});

  @override
  bool updateShouldNotify(_PodMarker old) => false;
}

/// Left / right along the focused pod only: the nearest of its own buttons
/// that way. (Plain directional focus can pick something else at the
/// pod's height, like songs scrolled out of sight below a list.) False when
/// focus isn't in a pod or there's nothing further that way.
bool moveAlongPod(TraversalDirection d) {
  final from = FocusManager.instance.primaryFocus;
  final marker = from?.context
      ?.getElementForInheritedWidgetOfExactType<_PodMarker>();
  final pod = marker == null ? null : Focus.maybeOf(marker);
  if (from == null || pod == null) return false;
  final x = from.rect.center.dx;
  final right = d == TraversalDirection.right;
  FocusNode? best;
  for (final n in pod.traversalDescendants) {
    final dx = n.rect.center.dx - x;
    if (n == from || (right ? dx <= 1 : dx >= -1)) continue;
    if (best == null || dx.abs() < (best.rect.center.dx - x).abs()) best = n;
  }
  best?.requestFocus();
  return best != null;
}

/// The neck joining two circles side by side ([c1], [r1]) and ([c2], [r2]):
/// curves of radius [radius] tangent to both, above and below, as the
/// pod's circle joins its pill. Union it with the circles.
Path circleNeck(Offset c1, double r1, Offset c2, double r2, double radius) {
  final a = _fillet(c1, r1, c2, r2, 0, -1, radius);
  final b = _fillet(c1, r1, c2, r2, 0, 1, radius);
  final path = Path()..moveTo(a.t1.dx, a.t1.dy);
  _arc(path, a.p, a.t1, a.t2, radius);
  path.lineTo(b.t2.dx, b.t2.dy);
  _arc(path, b.p, b.t2, b.t1, radius);
  return path..close();
}

/// A pod's pill appearing: fades in while growing a touch, as if pulled
/// forward from behind the page (no slide). Every pod uses it.
class PodFade extends StatelessWidget {
  const PodFade({super.key, required this.shown, required this.child});

  final bool shown;
  final Widget child;

  static const time = Duration(milliseconds: 200);

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: shown ? 1 : 0,
    duration: time,
    child: AnimatedScale(
      scale: shown ? 1 : 0.94,
      duration: time,
      curve: Curves.easeOutCubic,
      child: child,
    ),
  );
}

/// Plastic beads (centre, radius) joined by curved necks, as the pod's
/// circle joins its pill: what avatars sit in on Home and in a watch party.
void paintBeads(Canvas canvas, List<(Offset, double)> beads, Color base) {
  var body = Path();
  for (final (c, r) in beads) {
    body = Path.combine(
      PathOperation.union,
      body,
      Path()..addOval(Rect.fromCircle(center: c, radius: r)),
    );
  }
  // Each bead joins the one beside it with a curved neck, as the pod's
  // circle joins its pill.
  for (var k = 1; k < beads.length; k++) {
    final (c1, r1) = beads[k - 1];
    final (c2, r2) = beads[k];
    if (r2 < 4) continue;
    body = Path.combine(
      PathOperation.union,
      body,
      circleNeck(c1, r1, c2, r2, 12),
    );
  }
  canvas.drawPath(
    body.shift(const Offset(0, 12)),
    Paint()
      ..color = const Color(0x52000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
  );
  paintPlasticBody(canvas, body, base: base);
  canvas.save();
  canvas.clipPath(body);
  for (final (c, r) in beads) {
    if (r < 6) continue;
    final ring = r * 0.875; // 72 in 82, 56 in 64
    paintPlasticRidge(
      canvas,
      Path()..addOval(Rect.fromCircle(center: c, radius: ring)),
      scale: r / 64,
    );
  }
  canvas.restore();
  paintSoftEdge(canvas, body, base);
}
