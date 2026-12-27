// What screens need from the app: the profile store, settings, and a way
// to go home once someone is signed in.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/downloads.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/music.dart';
import '../../core/session/profiles.dart';
import '../../core/session/settings.dart';
import '../../ui/layout.dart' show phoneLayout;
import '../../ui/pod_lane.dart';

/// What was typed to sign in, kept as a computer's window changes between the
/// desktop's and the phone's sign-in. Never the password.
({String server, String user}) signInTyped = (server: '', user: '');

class HonuServices extends InheritedWidget {
  const HonuServices({
    super.key,
    required this.store,
    required this.settings,
    required this.homeBuilder,
    required super.child,
    this.music,
    this.lane,
  });

  final ProfileStore store;
  final HonuSettings settings;

  /// Music that keeps playing across screens (null in single-screen tests).
  final MusicPlayer? music;

  /// The bottom-centre pod lane (null in single-screen tests).
  final PodLane? lane;

  /// Builds the signed-in home screen for [jellyfin].
  final Widget Function(Jellyfin jellyfin) homeBuilder;

  // These services never change while the app runs, so no rebuild link is
  // needed, and screens can look them up during initState.
  static HonuServices of(BuildContext context) => maybeOf(context)!;

  /// Null outside the app (widget tests of single screens).
  static HonuServices? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HonuServices>();

  /// Replaces the whole onboarding stack with home, in that profile's look.
  void goHome(BuildContext context, Jellyfin jellyfin) {
    settings.activeUser = jellyfin.userId;
    signInTyped = (server: '', user: '');
    downloads.signedIn(jellyfin.userId, only: store.profiles.length == 1);
    // Its name or picture may have changed on the server.
    unawaited(store.refresh(jellyfin));
    // Someone else's music doesn't carry over to this profile.
    if (music?.jellyfin?.userId != jellyfin.userId) music?.stop();
    Navigator.of(context).pushAndRemoveUntil(
      // The phone fades Home in (no slide from the side on opening).
      phoneLayout
          ? PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => homeBuilder(jellyfin),
              transitionsBuilder: (_, a, _, child) =>
                  FadeTransition(opacity: a, child: child),
            )
          : MaterialPageRoute(builder: (_) => homeBuilder(jellyfin)),
      (_) => false,
    );
  }

  @override
  bool updateShouldNotify(HonuServices old) => false;
}
