// TV or desktop layout (PRD input rules: decided at launch, never mid-browse).
// Both draw the same screens on the 1920-wide canvas; the desktop layout
// adds what a mouse and keyboard need (a typed search field in the nav,
// right-click menus, volume) and keeps art square on split pages.
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';
import 'tv_canvas.dart';

enum LayoutChoice {
  auto('Auto'),
  tv('TV'),
  desktop('Desktop');

  const LayoutChoice(this.label);
  final String label;
}

/// Set once at launch by [decideLayout]; false (TV) in tests.
bool desktopLayout = false;

/// Phones (iOS, Android; Figma "Visual — Mobile"): their own screens, drawn
/// at the phone's real size instead of on the 1920 canvas. Set at launch.
/// Shared widgets see [desktopLayout] on too: touch wants real text fields
/// and no focus highlights, as the mouse does.
bool phoneLayout = false;

/// Whether this system is a phone.
bool get isPhone => Platform.isIOS || Platform.isAndroid;

/// Auto: TV in SteamOS Gaming Mode (Steam runs apps under gamescope),
/// desktop everywhere else.
bool decideLayout(LayoutChoice choice) => switch (choice) {
  LayoutChoice.tv => false,
  LayoutChoice.desktop => true,
  LayoutChoice.auto => !Platform.environment.containsKey(
    'GAMESCOPE_WAYLAND_DISPLAY',
  ),
};

/// The art on split pages (details, album and Now Playing, artist, book):
/// the full canvas height. Square on desktop (Figma D03, D06), never taller
/// than the window (a laptop window is shorter than 1080 under its title bar
/// and taskbar, which put the pod below the bottom edge); TV keeps the 1080
/// column so the text has room on 16:10 screens.
double artSide(BuildContext context) =>
    desktopLayout ? MediaQuery.sizeOf(context).height.clamp(0.0, 1264.0) : 1080;

/// Where the text beside that art starts.
/// On desktop, level with the pod's left edge, as on the TV.
double besideArt(BuildContext context) =>
    artSide(context) + (desktopLayout ? podRight(context) : 96);

/// The back button's distance from the left on split and detail pages: the
/// page margin, so it lines up with the sections under it.
const backLeft = 96.0;

/// The pod's distance from the right on split pages: centred under the
/// right-hand side on desktop; the TV keeps its 96 margin.
double podRight(BuildContext context) =>
    desktopLayout ? (designWidth - artSide(context) - podSize.width) / 2 : 96;

/// Cmd+R (Ctrl+R) on desktop bumps this: open pages reload what they show.
final refreshPages = ValueNotifier(0);

/// Pods are a little smaller on desktop, to fit the side of split pages.
double get podScale => desktopLayout ? 0.85 : 1;

/// A pod's size on screen ([HonuSize.pod], scaled).
Size get podSize => HonuSize.pod * podScale;

/// From the bottom of the screen to the top of a split page's pod (it sits
/// 50 up): text beside the art stops a little above it.
double get podTopFromBottom => 50 + podSize.height;
