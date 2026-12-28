// The pod: one player control for video, music, social and
// confirmations. A 150 px circle joined to a 540×104 pill, 660×150 overall,
// glass with a 1 px hairline, background blur and the Pod shadow.
// D-pad left/right walks along it (normal directional focus).
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'baked_paint.dart';
import 'blurhash.dart';
import 'controls.dart';
import 'focusable.dart';
import 'icons.dart';
import 'layout.dart';
import 'plastic.dart';
import 'pod_lane.dart';
import '../phone/phone_ui.dart' show phonePodBase, phonePodWidth;
import 'theme.dart';
import 'tokens.dart';

part 'pod_colour.dart';
part 'pod_shape.dart';
part 'video_pod.dart';

/// Where a perch (the mini player's disc, a nested face) sits on the pill:
/// over the gap between its last two buttons, then stepping left. A
/// phone's bigger buttons move it a little; its faces are 62 across.
double get podPerchX => phoneLayout ? 575 : 580;
double get podPerchStep => phoneLayout ? 66 : 60;
double get podPerchSize => phoneLayout ? 62 : 56;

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
    this.tail = 0,
  });

  /// Grown (0–1): a circle as tall as the pill out of its right end, the
  /// pill shortening (the phone's mini player, its tab bar folded into it).
  final double tail;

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
  /// as the mini player's disc does. Shows as far as [nestCount]'s perches
  /// have grown.
  final Widget? nest;

  /// The main colour of what the pod is for (its art's average); dark
  /// pods take its hue, toned like the default pod (see [podTone]).
  final Color? tint;

  /// Sits in the circle (up to 130 px: a play button, a disc, an avatar).
  final Widget circle;

  /// Sits in the pill, vertically centred, from x 176 to the right end.
  final Widget content;

  /// A menu growing out of the pill (pod choices grow upwards out of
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
    // Held narrower than itself (the phone's mini player beside the folded
    // tab bar) or, on an iPad, wider: its pill's length changes, the pod as
    // tall.
    return LayoutBuilder(
      builder: (context, box) => _sized(
        context,
        c,
        closing,
        faces,
        disc,
        // Its height sets the scale, the width what's left of the pill.
        box.hasTightWidth && box.hasTightHeight
            ? math.min(
                phoneLayout ? double.infinity : HonuSize.pod.width,
                box.maxWidth / box.maxHeight * HonuSize.pod.height,
              )
            : HonuSize.pod.width,
      ),
    );
  }

  Widget _sized(
    BuildContext context,
    HonuColors c,
    bool closing,
    List<(double, double)> faces,
    (double, double) disc,
    double width,
  ) {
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
        // The faces sit on the pod's top edge, riding up as it grows, as far
        // from its right end whatever its length.
        final longer = width - HonuSize.pod.width;
        final perches = [
          for (final (x, t) in [...faces, disc])
            if (t > 0.02) (x + longer, t),
        ];
        return SizedBox(
          width: width * podScale,
          height: (HonuSize.pod.height + up) * podScale,
          child: FittedBox(
            alignment: Alignment.bottomLeft,
            child: SizedBox(
              width: width,
              height: HonuSize.pod.height + up,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: BakedPaint(
                      bleed: 110,
                      painter: _PodShadow(c.shadow, up, perches, widget.tail),
                    ),
                  ),
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: ClipPath(
                        clipper: _PodClipper(up, perches, widget.tail),
                        child: BackdropFilter(
                          filter: ui.ImageFilter.blur(
                            sigmaX: HonuEffects.glassSigma,
                            sigmaY: HonuEffects.glassSigma,
                          ),
                          child: BakedPaint(
                            bleed: 60, // the perches, over its top edge
                            painter: _PodBody(
                              plasticBase(context, widget.tint),
                              up,
                              perches,
                              widget.tail,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Its outline feathered, outside the clip.
                  Positioned.fill(
                    child: IgnorePointer(
                      child: BakedPaint(
                        bleed: 60,
                        painter: _PodEdge(
                          plasticBase(context, widget.tint),
                          up,
                          perches,
                          widget.tail,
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
                      right: 660 - podPerchX - podPerchSize / 2,
                      top: podTop(up) - 28 / 3 - podPerchSize / 2,
                      height: podPerchSize,
                      // Fading with the plastic drawn round it.
                      child: Opacity(
                        opacity: faces.firstOrNull?.$2 ?? 0,
                        child: nest,
                      ),
                    ),
                  // On a phone from the ridge's ends, 8 in: the buttons
                  // (centred in the pill) sit in its round ends.
                  Positioned(
                    key: const ValueKey('content'),
                    left: phoneLayout ? 172 : 176,
                    right: (phoneLayout ? 19 : 24) + 104 * widget.tail,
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
    this.chosen,
  });

  final HonuIcons icon;
  final String semanticLabel;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  /// On or off in Now Playing's tray: on, rimmed in cream as the chosen
  /// Queue/Lyrics tab; off, the icon greyed. Null: not that kind of button.
  final bool? chosen;

  /// On (a favourite): the icon turns sage.
  final bool selected;

  /// Drawn in place of the icon when not focused (a download's ring).
  final Widget? face;

  /// On a phone bigger, in the ridge's round ends with its shade round them.
  static const phoneSize = 62.0;

  @override
  Widget build(BuildContext context) {
    final button = _RoundButton(
      phoneLayout ? phoneSize : 52,
      phoneLayout ? 26 : 22,
      icon,
      semanticLabel,
      onPressed,
      false,
      selected: selected,
      focusNode: focusNode,
      face: face,
      chosen: chosen,
    );
    return phoneLayout && isInPod(context) ? podTouch(button) : button;
  }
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
    this.chosen,
  });

  final bool selected;
  final FocusNode? focusNode;
  final Widget? face;
  final bool? chosen;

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
      selected: chosen,
      builder: (context, focused) => PlasticFace(
        focused: focused,
        chosen: chosen ?? false,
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
                        : chosen == false
                        ? c.textSecondary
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
  _PodClipper(this.up, this.perches, this.tail);
  final double up, tail;
  final List<(double, double)> perches;
  @override
  Path getClip(Size size) =>
      podShape(up: up, perches: perches, width: size.width, tail: tail);
  @override
  bool shouldReclip(_PodClipper old) =>
      old.up != up || old.tail != tail || !listEquals(old.perches, perches);
}

/// What draws a pod's shape in [color].
abstract class _PodPainter extends CustomPainter {
  _PodPainter(this.color, this.up, this.perches, this.tail);
  final Color color;
  final double up, tail;
  final List<(double, double)> perches;

  Path shape(Size size) =>
      podShape(up: up, perches: perches, width: size.width, tail: tail);

  @override
  bool shouldRepaint(_PodPainter old) =>
      old.color != color ||
      old.up != up ||
      old.tail != tail ||
      !listEquals(old.perches, perches);
}

/// The plastic: body, then its ridge (see plastic.dart).
class _PodBody extends _PodPainter {
  _PodBody(super.color, super.up, super.perches, super.tail);

  @override
  void paint(Canvas canvas, Size size) {
    paintPlasticBody(canvas, shape(size), base: color);
    paintPlasticRidge(
      canvas,
      podRidge(up: up, perches: perches, width: size.width, tail: tail),
    );
  }
}

class _PodEdge extends _PodPainter {
  _PodEdge(super.color, super.up, super.perches, super.tail);

  @override
  void paint(Canvas canvas, Size size) =>
      paintSoftEdge(canvas, shape(size), color);
}

/// Pod shadow: 0, 26 offset, 50 blur (Figma soft pod).
class _PodShadow extends _PodPainter {
  _PodShadow(super.color, super.up, super.perches, super.tail);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      shape(size).shift(const Offset(0, 26)),
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 25),
    );
  }
}

/// A phone pod's button, 44 points tall to a finger and as wide as they are
/// apart (a pod's unit there is about 0.52 of a point).
Widget podTouch(Widget button) => TouchArea(
  reach: const EdgeInsets.symmetric(horizontal: 4),
  child: SizedBox(
    height: 86,
    child: Center(
      widthFactor: 1,
      child: TouchArea(
        reach: const EdgeInsets.symmetric(vertical: 12),
        child: button,
      ),
    ),
  ),
);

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

/// Soft plastic beads (centre, radius) joined by curved necks, as the pod's
/// circle joins its pill: what avatars sit in on Home and in a watch party.
void paintBeads(Canvas canvas, List<(Offset, double)> beads, Color base) {
  final body = beadsPath(beads);
  paintSoftLayer(canvas, body, base);
  paintSoftEdge(canvas, body, base);
}

/// The outline of [paintBeads].
Path beadsPath(List<(Offset, double)> beads) {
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
  return body;
}

/// The pod's plastic as a lone pill (or a circle, when square) [size] on
/// screen, drawn at the pod's own scale (its pill is 104 tall): the same
/// shadow, frosted body, ridge and edge, in [tint] (the art's colour) as a
/// pod takes it. The phone's folded tab bar beside the mini player.
class PodPill extends StatelessWidget {
  const PodPill({super.key, required this.size, this.tint, this.child});
  final Size size;
  final Color? tint;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final k = size.height / 104;
    final design = Size(size.width / k, 104);
    final base = plasticBase(context, tint);
    return SizedBox.fromSize(
      size: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: FittedBox(
              child: SizedBox.fromSize(
                size: design,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: BakedPaint(
                        bleed: 110,
                        painter: _PillPaint(context.colors.shadow, null),
                      ),
                    ),
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(52),
                          child: BackdropFilter(
                            filter: ui.ImageFilter.blur(
                              sigmaX: HonuEffects.glassSigma,
                              sigmaY: HonuEffects.glassSigma,
                            ),
                            child: BakedPaint(
                              bleed: 0,
                              painter: _PillPaint(null, base),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: BakedPaint(
                          bleed: 8,
                          painter: _PillPaint(null, base, edge: true),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ?child,
        ],
      ),
    );
  }
}

/// [PodPill]'s layers: its shadow ([shadow] set), body and ridge ([base]
/// set), or feathered edge ([edge]).
class _PillPaint extends CustomPainter {
  _PillPaint(this.shadow, this.base, {this.edge = false});
  final Color? shadow, base;
  final bool edge;

  Path _pill(Size size, double inset, double r) => roundedPath(
    RRect.fromLTRBR(
      inset,
      inset,
      size.width - inset,
      size.height - inset,
      Radius.circular(r),
    ),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final body = _pill(size, 0, 52);
    if (shadow case final shadow?) {
      canvas.drawPath(
        body.shift(const Offset(0, 26)),
        Paint()
          ..color = shadow
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 25),
      );
    } else if (base case final base? when edge) {
      paintSoftEdge(canvas, body, base);
    } else if (base case final base?) {
      paintPlasticBody(canvas, body, base: base);
      paintPlasticRidge(canvas, _pill(size, 13, 39));
    }
  }

  @override
  bool shouldRepaint(_PillPaint old) =>
      old.shadow != shadow || old.base != base || old.edge != edge;
}
