// The music mini player (Figma 11b, 07f, 10e). One for the
// whole app, drawn over every page in the bottom-centre lane: the circle is
// the album as a spinning disc, the pill has the song, its progress, and
// previous / play-pause / next. On a page with its own pod the pill fades
// and the disc shrinks onto that pod, still spinning. R3 (or P) jumps focus
// to it and back; A on the disc opens the queue.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../open_page.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/devices.dart';
import '../../core/playback/jams.dart';
import '../../core/playback/music.dart';
import '../../core/playback/parties.dart';
import '../../core/playback/remote_music.dart';
import '../../ui/blurhash.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../core/image_store.dart' show serverImage;
import '../../ui/marquee.dart';
import '../../ui/paced_ticker.dart';
import '../../ui/pod.dart';
import '../../ui/pod_lane.dart';
import '../../ui/pod_menu.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../player/party_pod.dart';
import 'jam_faces.dart';
import 'playing_on.dart';

/// Puts the mini player over [child] (the navigator) and handles R3.
class MiniPlayerHost extends StatefulWidget {
  const MiniPlayerHost({
    super.key,
    required this.music,
    required this.lane,
    required this.navigatorKey,
    required this.child,
  });

  final MusicPlayer music;
  final PodLane lane;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<MiniPlayerHost> createState() => _MiniPlayerHostState();
}

// Where the pod and the disc sit on the 1920×1080 canvas.
// Pods are scaled on desktop ([podScale]); these follow.
double get _podLeft => (1920 - podSize.width) / 2;
double get _podTop => 1080 - 54 - podSize.height;
// Inside the circle's plastic collar, as the play disc is.
Rect get _full => Rect.fromLTWH(
  _podLeft + 19 * podScale,
  _podTop + 19 * podScale,
  112 * podScale,
  112 * podScale,
);
// On a split page's pod (bottom-right), over the right end of its pill.
// On a split page's pod (right-anchored, 50 up), perched as avatars are
// (Figma "A3 · Perch between"): centred between the pill's last two buttons,
// 80 in from the pod's right end, a third of it over the pill's top edge.
Rect get _nested => Rect.fromCenter(
  center: Offset(
    1920 - 96 - 80 * podScale,
    1080 - 50 - (150 - 23 + 28 - 56 / 3) * podScale,
  ),
  width: 56 * podScale,
  height: 56 * podScale,
);

// Kept short so opening a page never waits on the music.
const _fade = Duration(milliseconds: 150);
const _move = Duration(milliseconds: 300);

class _MiniPlayerHostState extends State<MiniPlayerHost>
    with PacedTickerProvider {
  final _scope = FocusScopeNode(debugLabel: 'mini player');
  final _disc = FocusNode(debugLabel: 'mini disc');
  final _play = FocusNode(debugLabel: 'mini play');
  final _playingOn = FocusNode(debugLabel: 'mini playing on');

  /// In a watch party with the player closed, on a page with the lane
  /// free: the party's pod stands where the music's does (Figma M20b).
  (Party, MediaItem)? get _party {
    if (widget.lane.mode != LaneMode.full || parties.watching != null) {
      return null;
    }
    return switch ((parties.current, parties.playing)) {
      (final party?, final item?) => (party, item),
      _ => null,
    };
  }

  // The Playing on menu, grown out of the pill.
  bool _menuOpen = false;
  Timer? _tick; // moves another device's progress on between reports

  /// Another of your devices' music, shown when nothing plays here.
  OtherDevice? get _remote => _music.active ? null : devices.elsewhere;

  bool get _playing => _music.active
      ? _music.playing
      : _remote != null && !devices.pausedOf(_remote!);

  void _openMenu() {
    setState(() => _menuOpen = true);
    devices.lookNow();
  }

  void _closeMenu() {
    setState(() => _menuOpen = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scope.hasFocus) _playingOn.requestFocus();
    });
  }

  FocusNode? _back; // where focus was before jumping here
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  MusicPlayer get _music => widget.music;

  // What's on screen, which trails the lane mode so the two parts move one
  // after the other: going onto a page's pod, the pill fades and then the
  // disc moves; coming back, the disc lands and then the pill fades in.
  LaneMode _shown = LaneMode.hidden;
  late Rect _spot = _full;

  /// The disc's journeys take [_move]; riding up and down with a page's
  /// pod menu takes the menu's own time.
  Duration _travel = _move;
  bool _pill = false;
  Timer? _step;

  void _choreograph(LaneMode mode) {
    final was = _shown;
    _shown = mode;
    _step?.cancel();
    final target = mode == LaneMode.nested ? _nestedNow : _full;
    if (mode == LaneMode.hidden) {
      _pill = false; // the disc fades where it is
    } else if (was == LaneMode.hidden || _spot == target || layoutJustChanged) {
      // Appearing (or already in place): no journey, show it as it is.
      _spot = target;
      _pill = mode == LaneMode.full;
    } else if (mode == LaneMode.nested) {
      _pill = false;
      _step = Timer(_fade * 0.8, () => setState(() => _spot = target));
    } else {
      _spot = target;
      _step = Timer(_move, () => setState(() => _pill = true));
    }
  }

  LaneMode get _mode =>
      _music.active || _remote != null ? widget.lane.mode : LaneMode.hidden;

  /// On a page's pod, up with its pill when its menu opens.
  // Follows the page's pod, centred on desktop split pages ([podRight]).
  // (A small desktop window is narrower than the canvas, which is centred.)
  Rect get _nestedNow => _nested.translate(
    96 - podRight(context) - (1920 - MediaQuery.sizeOf(context).width) / 2,
    -widget.lane.rise * podScale,
  );

  @override
  void initState() {
    super.initState();
    _music.addListener(_sync);
    widget.lane.addListener(_sync);
    devices.addListener(_sync);
    parties.addListener(_partiesChanged);
  }

  /// The window changed size: the page's pod moved, and the disc with it.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final at = _nestedNow; // follows the window from here on
    if (_shown != LaneMode.nested || (_step?.isActive ?? false)) return;
    _travel = Duration.zero;
    _spot = at;
  }

  @override
  void dispose() {
    _step?.cancel();
    _music.removeListener(_sync);
    widget.lane.removeListener(_sync);
    devices.removeListener(_sync);
    parties.removeListener(_partiesChanged);
    _tick?.cancel();
    _playingOn.dispose();
    _remoteMusic?.dispose();
    _spin.dispose();
    _scope.dispose();
    _disc.dispose();
    _play.dispose();
    super.dispose();
  }

  /// Parties change as Home closes (it leaves them) while the tree is
  /// being torn down: catch up just after, not then.
  void _partiesChanged() => scheduleMicrotask(() {
    if (mounted) _sync();
  });

  void _sync() {
    // Another device's song moves on between its reports.
    final remotePlaying = !_music.active && _playing;
    if (remotePlaying && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => _sync());
    } else if (!remotePlaying) {
      _tick?.cancel();
      _tick = null;
    }
    if (_menuOpen && _mode != LaneMode.full) _menuOpen = false;
    // Phones draw their own (see build): this one would turn unseen.
    if (!_playing || phoneLayout) {
      _spin.stop();
    } else if (!_spin.isAnimating && _mode != LaneMode.hidden) {
      _spin.repeat();
    }
    // The part with focus is going away: give focus back to the page.
    final mode = _mode;
    if (mode != _shown) {
      _travel = layoutJustChanged ? Duration.zero : _move;
      _choreograph(mode);
    } else if (mode == LaneMode.nested && _spot != _nestedNow) {
      // The page's pod grew or shrank: in step with it.
      _travel = HonuPod.growTime;
      _spot = _nestedNow;
    }
    // The page's pod grows a perch for the disc as it sets off.
    final perched = _shown == LaneMode.nested;
    if (perchedDisc.value != perched) {
      scheduleMicrotask(() => perchedDisc.value = _shown == LaneMode.nested);
    }
    if (_scope.hasFocus &&
        (mode == LaneMode.hidden ||
            (mode == LaneMode.nested && !_disc.hasFocus))) {
      _leave();
    }
    setState(() {});
  }

  void _jump() {
    if (_scope.hasFocus) {
      _leave();
      return;
    }
    if (_party != null) {
      _back = FocusManager.instance.primaryFocus;
      partyRejoin.requestFocus();
      return;
    }
    final mode = _mode;
    if (mode == LaneMode.hidden) return;
    _back = FocusManager.instance.primaryFocus;
    (mode == LaneMode.nested ? _disc : _play).requestFocus();
  }

  void _leave() {
    // Back with the menu open closes the menu first.
    if (_menuOpen) return _closeMenu();
    final back = _back;
    _back = null;
    if (back != null && back.context != null) {
      back.requestFocus();
    } else {
      _scope.unfocus();
    }
  }

  void _openNowPlaying() {
    // Another device's music: Now Playing shows (and controls) it.
    final music = _playingMusic;
    if (music.current == null) return;
    _back = null;
    widget.navigatorKey.currentState?.push(
      MaterialPageRoute<void>(builder: (_) => nowPlayingPage(music)),
    );
  }

  /// The music on another of your devices, to change its shuffle and
  /// repeat from here (made when first needed).
  RemoteMusic? _remoteMusic;
  MusicPlayer get _playingMusic => _music.active || _remote == null
      ? _music
      : _remoteMusic ??= RemoteMusic();

  List<PodMenuRow> _rows() => musicMenuRows(
    // The mini player sits above the app's navigator: sheets open on it.
    widget.navigatorKey.currentContext ?? context,
    music: _music,
    playing: _playingMusic,
    onClose: _closeMenu,
  );

  double get _menuHeight => PodMenuPanel.heightFor(
    _rows().length,
    headings: musicMenuHeadings(_playingMusic),
  );

  Widget _menu() => PodMenuPanel(
    title: musicMenuTitle(_playingMusic),
    rows: _rows(),
    onDownFromLast: _playingOn.requestFocus,
  );

  @override
  Widget build(BuildContext context) {
    // Phones have their own, above the tab bar (phone/phone_mini_player).
    if (phoneLayout) return widget.child;
    final party = _party;
    // The party holds the lane: the music's pod and disc stand aside.
    final mode = party != null ? LaneMode.hidden : _mode;
    final full = mode == LaneMode.full;
    return Actions(
      actions: {PodIntent: CallbackAction<PodIntent>(onInvoke: (_) => _jump())},
      child: Stack(
        children: [
          widget.child,
          FocusScope(
            node: _scope,
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): _leave,
              },
              child: Actions(
                actions: {
                  LeavePodIntent: CallbackAction<LeavePodIntent>(
                    onInvoke: (_) {
                      _leave();
                      return true;
                    },
                  ),
                },
                child: Material(
                  type: MaterialType.transparency,
                  // Laid out on the 1920×1080 canvas, held at the bottom of
                  // taller screens (16:10 desktop windows, the Deck) where
                  // the other pods sit. On shorter ones (a laptop window
                  // under its title bar) it runs off the top instead of
                  // being squashed, which dropped the disc below its pod.
                  child: OverflowBox(
                    alignment: Alignment.bottomCenter,
                    maxHeight: 1080,
                    maxWidth: 1920,
                    child: SizedBox(
                      width: 1920,
                      height: 1080,
                      child: Stack(
                        children: [
                          Positioned(
                            left: _podLeft,
                            // Held by its bottom: the pod grows upwards with
                            // its menu, its pill staying beside the disc.
                            bottom: 1080 - _podTop - podSize.height,
                            child: IgnorePointer(
                              ignoring: !full,
                              child: ExcludeFocus(
                                excluding: !full,
                                child: PodFade(
                                  shown: _pill,
                                  child: _Pod(
                                    navigator: widget.navigatorKey,
                                    music: _music,
                                    playFocus: _play,
                                    playingOnFocus: _playingOn,
                                    remote: _remote,
                                    position: _remote == null
                                        ? null
                                        : devices.positionOf(_remote!),
                                    onPlayingOn: () =>
                                        _menuOpen ? _closeMenu() : _openMenu(),
                                    menu: _menuOpen ? _menu() : null,
                                    onDismiss: _closeMenu,
                                    menuHeight: _menuHeight,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (party case (final p, final item))
                            Positioned(
                              left: _podLeft,
                              bottom: 1080 - _podTop - podSize.height,
                              child: SizedBox.fromSize(
                                size: podSize,
                                child: PartyPod(
                                  party: p,
                                  item: item,
                                  rejoinFocus: partyRejoin,
                                ),
                              ),
                            ),
                          AnimatedPositioned.fromRect(
                            rect: _spot,
                            duration: _travel,
                            curve: _travel == _move
                                ? Curves.easeInOutCubic
                                : HonuPod.growCurve,
                            child: _RideAlong(
                              scroll: _shown == LaneMode.nested
                                  ? widget.lane.scroll
                                  : null,
                              child: IgnorePointer(
                                ignoring: mode == LaneMode.hidden,
                                child: ExcludeFocus(
                                  excluding: mode == LaneMode.hidden,
                                  child: AnimatedOpacity(
                                    opacity: mode == LaneMode.hidden ? 0 : 1,
                                    duration: _fade,
                                    // Nobody sees it turn.
                                    onEnd: () {
                                      if (_mode == LaneMode.hidden) {
                                        _spin.stop();
                                      }
                                    },
                                    child: MusicDisc(
                                      music: _music,
                                      remote: _remote,
                                      spin: _spin,
                                      focusNode: _disc,
                                      nested: !full,
                                      onSelect: _openNowPlaying,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The pod without its disc (the disc is drawn on top so it can move).
/// With another device's music it shows that song, "On Desktop",
/// and its buttons control that device. The last button opens Playing on.
class _Pod extends StatelessWidget {
  const _Pod({
    required this.navigator,
    required this.music,
    required this.playFocus,
    required this.playingOnFocus,
    required this.remote,
    required this.position,
    required this.onPlayingOn,
    required this.menu,
    required this.menuHeight,
    this.onDismiss,
  });
  final GlobalKey<NavigatorState> navigator;
  final MusicPlayer music;
  final FocusNode playFocus;
  final FocusNode playingOnFocus;
  final OtherDevice? remote;
  final Duration? position;
  final VoidCallback onPlayingOn;
  final Widget? menu;
  final double menuHeight;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final r = remote;
    final track = r?.playing ?? music.current;
    final playing = r == null ? music.going : !devices.pausedOf(r);
    final at = r == null ? music.value.position : position ?? Duration.zero;
    final total =
        (r == null ? music.value.duration : track?.runtime ?? Duration.zero)
            .inMilliseconds;
    // This device's music, or the other device's (controlled from here).
    void act(String command, VoidCallback here) =>
        r == null ? here() : devices.command(command);
    return HonuPod(
      tint: blurHashColour(track?.artBlurHash),
      // In a jam: its people on the pill (Figma 11j).
      nest: JamFaces(navigator: navigator),
      nestCount: () => JamFaces.count,
      nestChanges: jams,
      menu: menu,
      onDismiss: onDismiss,
      menuHeight: menuHeight,
      circle: const SizedBox(width: 130, height: 130),
      content: Row(
        spacing: 8,
        children: [
          Expanded(
            // In from the neck, on the pill's face (Figma soft Music pod).
            child: Padding(
              padding: const EdgeInsets.only(left: 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // A long title scrolls through, as the line under it does.
                  HonuMarquee(
                    track?.name ?? '',
                    active: true,
                    // Always moving here: slower, with longer rests.
                    pace: 24,
                    hold: 3,
                    align: TextAlign.start,
                    style: HonuText.bodySmall.copyWith(
                      fontWeight: FontWeight.w500,
                      height: 1.3,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  // Scrolls through when it doesn't fit.
                  HonuMarquee(
                    HonuText.label(
                      // In a jam (Figma 11j): how many are in it.
                      switch (jams.current) {
                        final jam? =>
                          'Jam · ${jam.people} '
                              '${jam.people == 1 ? 'person' : 'people'}',
                        null =>
                          r == null ? track?.artist ?? '' : 'On ${r.name}',
                      },
                    ),
                    active: true,
                    pace: 24,
                    hold: 3,
                    align: TextAlign.start,
                    style: HonuText.labelStyle.copyWith(
                      height: 1.25,
                      color: r == null && jams.current == null
                          ? c.textOnPlastic
                          : c.accentSage,
                    ),
                  ),
                  const SizedBox(height: 2),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 230),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: total == 0
                            ? 0
                            : (at.inMilliseconds / total).clamp(0.0, 1.0),
                        minHeight: 3,
                        // The art's colour, as the playing ring.
                        color: artAccent(
                          context,
                          blurHashColour(track?.artBlurHash),
                        ),
                        backgroundColor: c.track,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          PodButton(
            icon: HonuIcons.prev,
            semanticLabel: 'Previous',
            onPressed: () => act('PreviousTrack', music.previous),
          ),
          PodButton(
            icon: playing ? HonuIcons.pause : HonuIcons.play,
            semanticLabel: playing ? 'Pause' : 'Play',
            focusNode: playFocus,
            onPressed: () => act('PlayPause', music.toggle),
          ),
          PodButton(
            icon: HonuIcons.next,
            semanticLabel: 'Next',
            onPressed: () => act('NextTrack', music.next),
          ),
          PodButton(
            icon: HonuIcons.devices,
            semanticLabel: 'Playing on',
            focusNode: playingOnFocus,
            selected: menu != null,
            onPressed: onPlayingOn,
          ),
        ],
      ),
    );
  }
}

/// The album as a CD: its art in a circle with grooves and a centre hole,
/// turning while the music plays. [nested]: the small disc on a pod's
/// perch.
class MusicDisc extends StatelessWidget {
  const MusicDisc({
    super.key,
    required this.music,
    required this.remote,
    required this.spin,
    required this.focusNode,
    required this.nested,
    required this.onSelect,
  });

  final MusicPlayer music;

  /// Another device's music (dimmed: the sound isn't here).
  final OtherDevice? remote;
  final Animation<double> spin;
  final FocusNode focusNode;
  final bool nested;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final jf = music.jellyfin ?? devices.jellyfin;
    final track = remote?.playing ?? music.current;
    final cover = track?.cover;
    return HonuFocusable(
      focusNode: focusNode,
      onSelect: onSelect,
      semanticLabel: 'Now playing: ${track?.name ?? ''}',
      builder: (context, focused) => Container(
        // On a perch it sits straight on the plastic: no rim unless focused.
        foregroundDecoration: nested && !focused
            ? null
            : BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: focused ? c.focusFill : c.borderHairline,
                  width: focused ? HonuEffects.ringWidth : 1,
                ),
              ),
        child: Opacity(
          opacity: remote == null ? 1 : 0.55,
          child: RotationTransition(
            turns: spin,
            child: ClipOval(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (jf != null && cover != null)
                    // serverImage: on a phone through the picture store,
                    // so a download's kept art shows offline.
                    Image(
                      image: ResizeImage.resizeIfNeeded(
                        260,
                        null,
                        serverImage(
                          jf.imageUrl(cover, maxWidth: 260),
                          jf.headers,
                        ),
                      ),
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) =>
                          const ColoredBox(color: Color(0xFF151615)),
                    )
                  else
                    const ColoredBox(color: Color(0xFF151615)),
                  const CustomPaint(painter: _Grooves()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Grooves extends CustomPainter {
  const _Grooves();

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x26000000);
    for (final f in [0.9, 0.75, 0.6]) {
      canvas.drawCircle(centre, r * f, groove);
    }
    // A sheen across the disc shows it turning even on flat art.
    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: r * 0.82),
      -math.pi * 0.85,
      math.pi * 0.35,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.08
        ..color = const Color(0x22FFFFFF),
    );
    canvas.drawCircle(
      centre,
      r * 0.2,
      Paint()..color = const Color(0xFF2B2F2B),
    );
    canvas.drawCircle(
      centre,
      r * 0.07,
      Paint()..color = const Color(0xFF0B0C0B),
    );
  }

  @override
  bool shouldRepaint(_Grooves old) => false;
}

/// Moves the disc up with the page's scrolling, so it stays on a pod that
/// scrolls away (a movie's cast and more-like-this below).
class _RideAlong extends StatelessWidget {
  const _RideAlong({required this.scroll, required this.child});
  final ScrollController? scroll;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scroll = this.scroll;
    if (scroll == null) return child;
    return ListenableBuilder(
      listenable: scroll,
      builder: (_, child) => Transform.translate(
        offset: Offset(0, scroll.hasClients ? -scroll.offset : 0),
        child: child,
      ),
      child: child,
    );
  }
}
