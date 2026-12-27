// The Honu app shell: theme, app-wide controller input, and the start
// screen (Welcome when nobody is signed in on this device, otherwise
// Who's watching).
import 'dart:io' show Platform;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/desktop_bridge.dart';
import 'core/input/gamepad_input.dart';
import 'core/jellyfin/jellyfin_client.dart';
import 'core/playback/music.dart';
import 'core/session/profiles.dart';
import 'core/session/settings.dart';
import 'features/music/mini_player.dart';
import 'features/onboarding/services.dart';
import 'features/onboarding/welcome_page.dart';
import 'features/onboarding/whos_watching_page.dart';
import 'phone/phone_sign_in.dart';
import 'phone/phone_whos_watching.dart';
import 'ui/focusable.dart';
import 'core/log.dart';
import 'ui/layout.dart';
import 'ui/pod_lane.dart';
import 'ui/theme.dart';
import 'ui/tv_canvas.dart';

class HonuApp extends StatefulWidget {
  const HonuApp({
    super.key,
    required this.store,
    required this.settings,
    required this.homeBuilder,
  });

  final ProfileStore store;
  final HonuSettings settings;
  final Widget Function(Jellyfin jellyfin) homeBuilder;

  @override
  State<HonuApp> createState() => _HonuAppState();
}

class _HonuAppState extends State<HonuApp> with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _music = MusicPlayer();
  final _lane = PodLane();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_keyPressed);
    NowPlayingBridge(_music);
    WidgetsBinding.instance.addObserver(this);
    // A press cut short by a menu opening counts as a touch to Flutter, which
    // then hides every highlight until a key is pressed.
    if (!onPhone) {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
    }
    _lane.addListener(_fitWindow);
    layoutHeldBy.addListener(_fitSoon);
    // A 4K picture takes 33 MB: the usual 100 MB holds hardly three.
    if (!onPhone) {
      PaintingBinding.instance.imageCache.maximumSizeBytes = 300 << 20;
    }
  }

  @override
  void didChangeMetrics() => _fitWindow();

  // A page may let go as it's thrown away, in the middle of a frame.
  void _fitSoon() => WidgetsBinding.instance
    ..addPostFrameCallback((_) {
      if (mounted) _fitWindow();
    })
    ..ensureVisualUpdate();

  /// The window got narrow or wide: the phone's or the desktop's screens,
  /// with the page you're on staying put. Under an open menu or sheet it
  /// waits, not to close it; and while signing in.
  void _fitWindow() {
    if (!layoutFollowsWindow || !_lane.onPage) return;
    if (layoutHeldBy.value != null) return;
    final view = View.of(context);
    if (!fitWindow(view.physicalSize.width / view.devicePixelRatio)) return;
    log('[layout] ${phoneWindow ? 'phone' : 'desktop'} (window)');
    swapLayout();
  }

  /// F11: TV and desktop layout switch on the fly, the
  /// page you're on staying put (every screen rebuilds in place).
  void _switchLayout() {
    if (phoneLayout) return; // a narrow window has only the phone's
    desktopLayout = !desktopLayout;
    WidgetsBinding.instance.reassembleApplication();
    _fitWindow();
  }

  void _refresh() {
    log('[keys] reload (desktop: $desktopLayout)');
    if (!desktopLayout) return;
    // Pictures are cached by address: changed art shows once reloaded.
    PaintingBinding.instance.imageCache.clear();
    forgetLayoutChange();
    refreshPages.value++;
  }

  // A key press means the pointer isn't what's in use (no hover highlights).
  bool _keyPressed(KeyEvent e) {
    pointerInUse.value = touchInUse.value = false;
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_keyPressed);
    layoutHeldBy.removeListener(_fitSoon);
    WidgetsBinding.instance.removeObserver(this);
    _music.dispose();
    _lane.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HonuServices(
      store: widget.store,
      settings: widget.settings,
      music: _music,
      lane: _lane,
      homeBuilder: widget.homeBuilder,
      child: MaterialApp(
        title: 'Honu',
        debugShowCheckedModeBanner: false,
        // Lists stop at their ends on every system (the Mac's rubber band
        // jittered at the end of long lists).
        scrollBehavior: const _NoBounce(),
        navigatorKey: _navigatorKey,
        navigatorObservers: [_lane],
        theme: honuTheme(),
        builder: (context, child) => _UnderTitleBar(
          child: TvCanvas(
            // Moving or clicking the pointer brings hover highlights back.
            child: Listener(
              onPointerHover: (_) {
                pointerInUse.value = true;
                touchInUse.value = false;
              },
              onPointerDown: (e) {
                pointerInUse.value =
                    e.kind == PointerDeviceKind.mouse ||
                    e.kind == PointerDeviceKind.trackpad;
                touchInUse.value = !pointerInUse.value;
              },
              // Esc is Back (B on a controller); sheets, menus and the
              // players handle it first where they need to.
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () =>
                      _navigatorKey.currentState?.maybePop(),
                  const SingleActivator(LogicalKeyboardKey.f11): _switchLayout,
                  // Cmd+R / Ctrl+R: reload, as in a browser (desktop).
                  const SingleActivator(LogicalKeyboardKey.keyR, meta: true):
                      _refresh,
                  const SingleActivator(LogicalKeyboardKey.keyR, control: true):
                      _refresh,
                  // F: fullscreen (desktop; typing in a field types it).
                  const SingleActivator(LogicalKeyboardKey.keyF): () {
                    if (desktopLayout) toggleFullScreen();
                  },
                  // A narrow window: Space plays and pauses the music, unless
                  // a button has focus and takes it.
                  if (phoneWindow)
                    const SingleActivator(LogicalKeyboardKey.space): () {
                      if (_music.active) _music.toggle();
                    },
                },
                child: Shortcuts(
                  shortcuts: const {
                    SingleActivator(LogicalKeyboardKey.pageUp): TabIntent(-1),
                    SingleActivator(LogicalKeyboardKey.pageDown): TabIntent(1),
                    SingleActivator(LogicalKeyboardKey.keyM): MenuIntent(),
                    SingleActivator(LogicalKeyboardKey.contextMenu):
                        MenuIntent(),
                    SingleActivator(LogicalKeyboardKey.keyP): PodIntent(),
                    SingleActivator(LogicalKeyboardKey.slash): SearchIntent(),
                  },
                  child: FocusTraversalGroup(
                    policy: HonuTraversalPolicy(),
                    child: GamepadInput(
                      navigatorKey: _navigatorKey,
                      child: MiniPlayerHost(
                        music: _music,
                        lane: _lane,
                        navigatorKey: _navigatorKey,
                        child: child!,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        home: onPhone && widget.store.profiles.isNotEmpty
            ? const PhoneResumePage()
            : startPage(signedOut: widget.store.profiles.isEmpty),
      ),
    );
  }
}

/// A Mac's narrow window: the phone's pages keep their top row under the
/// window's own buttons, as they do under a phone's clock.
class _UnderTitleBar extends StatelessWidget {
  const _UnderTitleBar({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: phoneWindow && Platform.isMacOS
          ? media.copyWith(
              padding: media.padding.copyWith(top: 28),
              viewPadding: media.viewPadding.copyWith(top: 28),
            )
          : media,
      child: child,
    );
  }
}

/// Scrolling stops firmly at the ends instead of bouncing past them.
class _NoBounce extends MaterialScrollBehavior {
  const _NoBounce();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();

  // A narrow window's rows drag with the mouse, as with a finger.
  @override
  Set<PointerDeviceKind> get dragDevices => {
    ...super.dragDevices,
    if (phoneWindow) PointerDeviceKind.mouse,
  };
}

/// The page to start from (at launch, switching profile, signing out):
/// Who's watching, or signing in when no profiles are left; a phone's own.
Widget startPage({required bool signedOut}) =>
    switch ((phoneLayout, signedOut)) {
      (true, true) => const PhoneSignInPage(),
      (true, false) => const PhoneWhosWatchingPage(),
      (false, true) => const WelcomePage(),
      (false, false) => const WhosWatchingPage(),
    };
