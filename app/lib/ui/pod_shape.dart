// The pods' outlines: a pill, its circles and the necks between them.
part of 'pod.dart';

/// Outline of the pod in a 660×150 box (Figma "Soft · Pod over colour"):
/// a 150 px circle and a 510×104 pill, joined by a neck that curves into
/// both. With [up] > 0 the pill grows a panel that many px upwards (pod
/// menus, Figma 09b): one shape, the box then 150 + [up] tall. [perches]:
/// circles grown out of the pill's top edge (a jam's people, a disc),
/// each at its centre x with how far it has grown (0–1).
Path podShape({
  double up = 0,
  List<(double, double)> perches = const [],
  double width = 660,
  double tail = 0,
}) => _plasticShape(up, perches, ridge: false, width: width, tail: tail);

/// The raised ridge inside [podShape]: a collar round the circle and a
/// band along the pill, joined the same way.
Path podRidge({
  double up = 0,
  List<(double, double)> perches = const [],
  double width = 660,
  double tail = 0,
}) => _plasticShape(up, perches, ridge: true, width: width, tail: tail);

Path _plasticShape(
  double up,
  List<(double, double)> perches, {
  required bool ridge,

  /// Narrower than 660 beside the folded tab bar: the pill shorter.
  double width = 660,

  /// Grown (0–1): a second circle, as tall as the pill, out of its right
  /// end (the phone's folded tab bar sits in it); the pill shortens.
  double tail = 0,
}) {
  // Body, then the ridge 8 in (13 on the pill, 11 at its right end).
  final inset = ridge ? 13.0 : 0.0;
  final end = width - 104 * tail;
  final left = ridge ? 164.0 : 150.0, right = ridge ? end - 11 - 3 * tail : end;
  final r = ridge ? 39.0 : 52.0;
  final centre = Offset(75, up + 75);
  final circleR = ridge ? 67.0 : 75.0;
  var shape = Path()..addOval(Rect.fromCircle(center: centre, radius: circleR));
  shape = _union(
    shape,
    tail > 0
        ? _tailedPill(
            left,
            Offset(right - r, up + 75),
            r,
            // The pill's own round end, left behind as the pill draws back.
            // (Never grown from nothing: inside the pill's end, no curve
            // joins the two.)
            Offset(width - (ridge ? 50 + 2 * tail : 52), up + 75),
            ridge ? r + 5 * tail * tail : r,
            ridge ? 22.257 : 13.222,
          )
        : (Path()..addRRect(
            RRect.fromLTRBR(
              left,
              up + 23 + inset,
              right,
              up + 127 - inset,
              Radius.circular(r),
            ),
          )),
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

/// A pill from [left] to its round end ([cap], [r]), joined by a neck
/// curved at [rf] to the circle ([c], [cr]) past it. Drawn as one outline:
/// uniting the parts leaves holes where they barely touch.
Path _tailedPill(
  double left,
  Offset cap,
  double r,
  Offset c,
  double cr,
  double rf,
) {
  final a = _fillet(c, cr, cap, r, 0, -1, rf);
  final b = _fillet(c, cr, cap, r, 0, 1, rf);
  final end = Radius.circular(r);
  final path = Path()
    ..moveTo(left + r, cap.dy - r)
    ..lineTo(cap.dx, cap.dy - r)
    ..arcToPoint(a.t2, radius: end);
  _arc(path, a.p, a.t2, a.t1, rf);
  path.arcToPoint(b.t1, radius: Radius.circular(cr), largeArc: true);
  _arc(path, b.p, b.t1, b.t2, rf);
  return path
    ..arcToPoint(Offset(cap.dx, cap.dy + r), radius: end)
    ..lineTo(left + r, cap.dy + r)
    ..arcToPoint(Offset(left + r, cap.dy - r), radius: end)
    ..close();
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
