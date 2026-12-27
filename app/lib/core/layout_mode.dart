// Which of Honu's layouts this is: TV, desktop or phone. Decided at launch;
// a computer's window also changes it when it gets narrow ([fitWindow]).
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
/// at the phone's real size instead of on the 1920 canvas. A computer's narrow
/// window has them too ([phoneWindow]).
/// Shared widgets see [desktopLayout] on too: touch wants real text fields
/// and no focus highlights, as the mouse does.
bool phoneLayout = false;

/// [phoneLayout] in a computer's narrow window: a mouse and keyboard, and
/// nothing of a phone's own (its photos, turning sideways).
bool phoneWindow = false;

/// A real phone or tablet, not a computer's narrow window.
bool get onPhone => phoneLayout && !phoneWindow;

/// The desktop layout's narrowest window: about where the art stops fitting
/// beside a page, so a page changes its arrangement only here. Below it the phone's screens take
/// over; a little further down, so the edge of a window being dragged doesn't
/// flick between the two.
const _desktopLeast = 844.0, _phoneMost = 820.0;

/// Switched on at launch where [fitWindow] applies.
// shortcut: the Mac only; Windows and Linux once tried on those machines.
bool layoutFollowsWindow = false;

/// Sets the layout for a computer's window [width] wide; true if it changed.
bool fitWindow(double width) {
  if (onPhone || !desktopLayout || width <= 0) return false;
  final narrow = width < (phoneWindow ? _desktopLeast : _phoneMost);
  if (narrow == phoneWindow) return false;
  phoneLayout = phoneWindow = narrow;
  _changedAt = DateTime.now();
  return true;
}

DateTime? _changedAt;

/// The window just got narrow or wide: the pages being built are those that
/// were on screen, so what they last showed will do ([Jellyfin]).
bool get layoutJustChanged =>
    _changedAt != null &&
    DateTime.now().difference(_changedAt!) < const Duration(seconds: 3);

/// Asked to load afresh: what pages last showed won't do.
void forgetLayoutChange() => _changedAt = null;

/// What a page was in the middle of when the window changed size, for the
/// one that takes its place ([State.deactivate] comes before the new page's
/// initState).
void carryOver(String key, Object? value) {
  if (_swapping && value != null) _carried[key] = value;
}

/// What the page before this one left at [key], once.
T? carriedOver<T extends Object>(String key) {
  final value = _carried.remove(key);
  return layoutJustChanged && value is T ? value : null;
}

final _carried = <String, Object>{};
bool _swapping = false;

/// Builds every page anew after [fitWindow]: those going hand over what they
/// were in the middle of ([carryOver]).
void swapLayout() {
  _carried.clear();
  _swapping = true;
  WidgetsBinding.instance
    ..addPostFrameCallback((_) => _swapping = false)
    ..reassembleApplication();
}

/// A page that can't be swapped just now (signing in): the layout waits.
final layoutHeldBy = ValueNotifier<Object?>(null);

/// [page] is done; the layout catches up with the window.
void releaseLayout(Object page) {
  if (layoutHeldBy.value == page) layoutHeldBy.value = null;
}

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

/// VoiceOver or Switch Control is on (only iOS says so; the Mac has the
/// "Show controls" button): what fades away by itself stays, as it would go from
/// under the listener.
bool get screenReaderOn => WidgetsBinding
    .instance
    .platformDispatcher
    .accessibilityFeatures
    .accessibleNavigation;

/// An iPad (or an Android tablet): by its screen, so in a narrow window
/// beside another app too. A computer's narrow window: by its own size.
bool get isTablet {
  final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
  if (phoneWindow) {
    return view != null &&
        view.physicalSize.shortestSide / view.devicePixelRatio >= 600;
  }
  final screen = view?.display;
  return screen != null &&
      screen.size.shortestSide / screen.devicePixelRatio >= 600;
}

/// Films and music can be saved here: everywhere but the TV layout.
bool get canDownload => desktopLayout;

/// "On this …": what the device is called on screen.
String get deviceWord => !onPhone
    ? (Platform.isMacOS ? 'Mac' : 'computer')
    : !isTablet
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
