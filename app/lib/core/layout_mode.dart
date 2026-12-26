// Which of Honu's layouts this is: TV, desktop or phone. Decided at launch.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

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

/// A phone that's locked, or with another app in front: nobody is looking.
/// Honu only runs on then while music plays, so what's just for the screen
/// can rest. (Never on TV or desktop.)
bool get phoneAway =>
    phoneLayout &&
    switch (WidgetsBinding.instance.lifecycleState) {
      AppLifecycleState.hidden ||
      AppLifecycleState.paused ||
      AppLifecycleState.detached => true,
      _ => false,
    };

/// An iPad (or an Android tablet): by its screen, so in a narrow window
/// beside another app too.
bool get isTablet {
  final screen =
      WidgetsBinding.instance.platformDispatcher.views.firstOrNull?.display;
  return screen != null &&
      screen.size.shortestSide / screen.devicePixelRatio >= 600;
}

/// "On this …": what the device is called on screen.
String get deviceWord => !isTablet
    ? 'phone'
    : Platform.isIOS
    ? 'iPad'
    : 'tablet';

/// Phones stay upright, and turn sideways for the video player; a tablet
/// turns however it's held.
void turnScreen({required bool sideways}) =>
    SystemChrome.setPreferredOrientations([
      if (isTablet)
        ...DeviceOrientation.values
      else if (sideways) ...[
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ] else
        DeviceOrientation.portraitUp,
    ]);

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
