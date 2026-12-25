// TV or desktop layout (decided at launch, never mid-browse).
// Both draw the same screens on the 1920-wide canvas; the desktop layout
// adds what a mouse and keyboard need (a typed search field in the nav,
// right-click menus, volume) and keeps art square on split pages.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/layout_mode.dart';
import 'tokens.dart';
import 'tv_canvas.dart';

export '../core/layout_mode.dart';

/// The art on split pages (details, album and Now Playing, artist, book):
/// the full canvas height. Square on desktop (Figma D03, D06), never taller
/// than the window (a laptop window is shorter than 1080 under its title bar
/// and taskbar, which put the pod below the bottom edge); TV keeps the 1080
/// column so the text has room on 16:10 screens.
double splitHeight(BuildContext context) =>
    desktopLayout ? MediaQuery.sizeOf(context).height.clamp(0.0, 1264.0) : 1080;

/// That art's width: square, but in a small desktop window narrower, so the
/// pod keeps its room beside it.
double artSide(BuildContext context) {
  final wide = MediaQuery.sizeOf(context).width, tall = splitHeight(context);
  return desktopLayout && wide < designWidth
      ? math.min(tall, wide - 720)
      : tall;
}

/// Where the text beside that art starts.
/// On desktop, level with the pod's left edge, as on the TV.
double besideArt(BuildContext context) =>
    artSide(context) + (desktopLayout ? podRight(context) : 96);

/// The back button's distance from the left on split and detail pages: the
/// page margin, so it lines up with the sections under it.
const backLeft = 96.0;

/// The pod's distance from the right on split pages: centred under the
/// right-hand side on desktop; the TV keeps its 96 margin.
double podRight(BuildContext context) => desktopLayout
    ? (MediaQuery.sizeOf(context).width - artSide(context) - podSize.width) / 2
    : 96;

/// How many tiles [tile] wide go across a page, of the [full] a whole
/// canvas has, and the space between them. A small window has fewer, the
/// same size, never closer than 0.6 of the usual space.
({int count, double gap}) tilesAcross(
  BuildContext context,
  int full,
  double tile,
) {
  const whole = designWidth - 2 * 96;
  final room = MediaQuery.sizeOf(context).width - 2 * 96;
  final gap = (whole - full * tile) / (full - 1);
  if (room >= whole) return (count: full, gap: gap);
  final least = gap * 0.6;
  final n = math.max(2, (room + least) ~/ (tile + least));
  return (count: n, gap: (room - n * tile) / (n - 1));
}

/// Cmd+R (Ctrl+R) on desktop bumps this: open pages reload what they show.
final refreshPages = ValueNotifier(0);

/// Bumped by an empty playlist's Add songs: the Music page shows Albums.
final showMusicAlbums = ValueNotifier(0);

/// Pods are a little smaller on desktop, to fit the side of split pages.
double get podScale => desktopLayout ? 0.85 : 1;

/// A pod's size on screen ([HonuSize.pod], scaled).
Size get podSize => HonuSize.pod * podScale;

/// From the bottom of the screen to the top of a split page's pod (it sits
/// 50 up): text beside the art stops a little above it.
double get podTopFromBottom => 50 + podSize.height;

/// Closes the page [context] is on, even with a sheet or page opened over
/// it (those stay; only this page goes).
void closeOwnPage(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  final nav = route.navigator;
  if (nav == null) return;
  route.isCurrent ? nav.pop() : nav.removeRoute(route);
}
