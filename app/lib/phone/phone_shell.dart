// The phone's signed-in shell (Figma M01): the five sections, one at a
// time, chosen from the ☰ menu at each one's top left (search, the
// sections, Downloads, Settings) — you mostly stay in one.
import 'dart:async';
import 'dart:io' show Directory;
import 'dart:math' show max, min;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../features/downloads/download_parts.dart';

import '../app.dart' show startPage;
import '../core/desktop_bridge.dart' show setSettingsMenu;
import '../core/downloads.dart';
import '../core/home_dir.dart';
import '../core/image_store.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/devices.dart';
import '../core/playback/music.dart';
import '../core/playback/parties.dart';
import '../core/playback/remote_film.dart';
import '../core/playback/remote_music.dart';
import '../features/home/signed_in.dart' show HomePlace;
import '../features/onboarding/services.dart';
import '../features/settings/settings_page.dart';
import '../ui/focusable.dart' show SearchIntent;
import '../ui/icons.dart';
import '../ui/layout.dart' show phoneAway, phoneWindow;
import '../ui/motion.dart';
import '../ui/plastic.dart' show PlasticFace, PlasticScope;
import '../ui/blurhash.dart';
import '../ui/pod.dart' show PodPill;
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../features/social/social.dart';
import 'phone_friend.dart' show openPhoneProfile;
import 'phone_home.dart';
import 'phone_library.dart';
import 'phone_mini_player.dart';
import 'phone_party_pod.dart';
import 'phone_music.dart';
import 'phone_downloads.dart';
import 'phone_search.dart';
import 'phone_sort_sheet.dart'
    show
        PhoneMenuDivider,
        PhoneMenuRow,
        PhoneTint,
        PhoneTrayPlastic,
        phoneSwitch,
        phoneTrayShadow;
import 'phone_ui.dart';

part 'phone_nav_tray.dart';
part 'phone_tab_bar.dart';

class PhoneShell extends StatefulWidget {
  const PhoneShell({
    super.key,
    required this.jellyfin,
    this.social,
    this.place,
  });
  final Jellyfin jellyfin;

  /// From [SignedIn] (null in single-screen tests).
  final Social? social;
  final HomePlace? place;

  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const tabs = ['Home', 'Movies', 'TV', 'Music', 'Books'];
  static const _musicTab = 3;
  late final _place = widget.place ?? HomePlace();
  int _tab = 0;

  /// Music mode (per profile, from ☰): the Music page's views are the
  /// bottom bar; [_musicView] is the one shown.
  bool _musicMode = false;
  final _musicView = ValueNotifier(0);

  /// Music mode on or off, kept for this profile. On: For you.
  void _setMusicMode(bool on) {
    HonuServices.maybeOf(context)?.settings.musicMode = on;
    setState(() {
      _musicMode = on;
      if (on) _tab = _musicTab;
    });
    if (on) _place.section = tabs[_musicTab];
    if (on) _musicView.value = 0;
  }

  /// A section chosen: any but Music ends Music mode.
  void _choose(int i) {
    if (_musicMode && i != _musicTab) _setMusicMode(false);
    _show(i);
  }

  void _show(int i) {
    _place.section = tabs[i];
    setState(() => _tab = i);
  }

  /// The tab bar folded into a circle beside the mini player (scrolled
  /// down a page), 0 to 1; back out at a page's top or on a tap.
  late final _fold =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 560),
        reverseDuration: const Duration(milliseconds: 620),
      )..addStatusListener((s) {
        if (s.isCompleted) _opening = true;
        if (s.isDismissed) _opening = false;
      });

  /// Opening has an order of its own; one turned back halfway keeps the
  /// order it began with, to not jump.
  bool _opening = false;

  /// One part of the fold's move, from [begin] to [end] of it.
  double _folded(
    double begin,
    double end, [
    Curve curve = Curves.easeInOutCubic,
  ]) => phoneMiniShown.value
      ? Interval(begin, end, curve: curve).transform(_fold.value)
      : 0;

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || n is! ScrollUpdateNotification) {
      return false;
    }
    if (n.metrics.pixels - n.metrics.minScrollExtent <= 4) {
      _fold.reverse();
    } else if ((n.scrollDelta ?? 0) > 2 && phoneMiniShown.value) {
      _fold.forward();
    }
    return false;
  }

  /// The server's libraries; a tab shows the first of its kind.
  late List<Library>? _libraries = _place.libraries;

  /// They didn't load, which isn't the same as the server having none.
  bool _noLibraries = false;

  bool _started = false;

  /// No server: every section shows the offline message (one state for
  /// the app, not page by page).
  bool _offline = false;

  /// Bumped when the server's back: the sections start again, fresh,
  /// rather than showing what they had and then loading.
  int _era = 0;
  Timer? _checkIn;

  @override
  void initState() {
    super.initState();
    // Phones keep each page's last answer, to show offline.
    if (ImageStore.used && !phoneWindow) {
      widget.jellyfin.pageCache ??= Directory('$homeDir/Caches/Pages');
    }
    _loadLibraries();
    WidgetsBinding.instance.addObserver(this);
    widget.jellyfin.reachable.addListener(_reachable);
    // Notices the network going (or coming back) without a tap: a quiet
    // check when nothing's asked the server for 15 s, every 5 s offline.
    _checkIn = Timer.periodic(const Duration(seconds: 5), (_) => _check());
    _wasWatching = parties.watching;
    parties.addListener(_partyChanged);
    setSettingsMenu(
      this,
      () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SettingsPage(jellyfin: widget.jellyfin),
        ),
      ),
    );
    // (A computer's window that got narrow: where you were.)
    _tab = max(0, tabs.indexOf(_place.section));
    if (_place.search.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Not over a film or page open on top of Home.
        if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
        openPhoneSearch(context, widget.jellyfin, place: _place);
      });
    }
  }

  void _reachable() => widget.jellyfin.reachable.value ? _back() : _gone();

  void _gone() {
    if (!_offline && !_waking && mounted) setState(() => _offline = true);
  }

  /// Just back from the lock screen: the network takes a moment to come
  /// back, so nothing counts as offline while it's asked a few times;
  /// offline only when it never answers.
  bool _waking = false;

  bool _asking = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return unawaited(_wake());
    // Locked or away: requests failing now (the network going) mean
    // nothing.
    _waking = true;
  }

  Future<void> _wake() async {
    if (_asking) return;
    _asking = true;
    _waking = true;
    var answered = false;
    for (var i = 0; i < 4 && !answered && mounted; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(seconds: 1));
      try {
        await widget.jellyfin.publicInfo();
        answered = true;
      } on JellyfinException {
        // Not yet.
      }
    }
    _asking = false;
    if (!mounted) return;
    _waking = false;
    answered ? _back() : _gone();
  }

  void _back() {
    if (!_offline || !mounted) return;
    setState(() {
      _offline = false;
      _era++;
    });
    _loadLibraries();
    downloads.resume(widget.jellyfin);
  }

  bool _checking = false;

  Future<void> _check() async {
    if (phoneAway) return; // unlocking asks again
    final quiet = DateTime.now().difference(widget.jellyfin.lastAnswer);
    if (!_offline && quiet < const Duration(seconds: 15)) return;
    if (_checking) return; // the last check still trying addresses
    _checking = true;
    try {
      await widget.jellyfin.publicInfo();
      _back();
    } on JellyfinException catch (e) {
      if (!PhoneOffline.means(e)) return;
      _gone();
      // Maybe back, at the server's other address (home or away).
      if (await widget.jellyfin.moveToAnswering()) _back();
    } finally {
      _checking = false;
    }
  }

  void _loadLibraries() {
    widget.jellyfin.libraries().then(
      (l) => mounted
          ? setState(() {
              _libraries = _place.libraries = l;
              _noLibraries = false;
            })
          : null,
      onError: (Object e) => mounted
          ? setState(() {
              _noLibraries = _libraries == null; // else keep what's known
              _libraries ??= const [];
            })
          : null,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Music mode: open on For you (not when a computer's window gets narrow
    // on another section).
    if ((HonuServices.maybeOf(context)?.settings.musicMode ?? false) &&
        (_place.libraries == null || _place.section == tabs[_musicTab])) {
      _musicMode = true;
      _tab = _musicTab;
    }
  }

  /// What the player showed when last heard: closing it in a watch party
  /// comes back to Home, where the party's pod has Rejoin (Figma M20b).
  String? _wasWatching;
  void _partyChanged() {
    final now = parties.watching;
    if (_wasWatching != null &&
        now == null &&
        parties.current != null &&
        mounted) {
      final shell = ModalRoute.of(context);
      Navigator.of(context).popUntil((r) => r == shell);
      _choose(0);
    }
    _wasWatching = now;
  }

  @override
  void dispose() {
    _fold.dispose();
    _musicView.dispose();
    _checkIn?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.jellyfin.reachable.removeListener(_reachable);
    parties.removeListener(_partyChanged);
    setSettingsMenu(this, null);
    if (widget.place == null) _place.dispose();
    super.dispose();
  }

  /// The ☰ menu: from the ☰ button at [from], it grows into the tray.
  void _openNav(Rect from, Color? tint) {
    final jf = widget.jellyfin;
    void push(Widget page) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => page));
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: context.colors.overlayDim,
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (route, a, _) => QuickFade(
          child: _NavTray(
            from: from,
            tint: tint,
            grow: a,
            jellyfin: jf,
            tabs: tabs,
            chosen: _tab,
            onChoose: (i) {
              if (!(_musicMode && i == _musicTab)) _choose(i);
            },
            musicMode: _musicMode,
            onMusicMode: () => _setMusicMode(!_musicMode),
            onSearch: () => openPhoneSearch(context, jf, place: _place),
            onDownloads: () => openDownloads(context, jf),
            onSettings: () => push(SettingsPage(jellyfin: jf)),
            onProfile: () => openPhoneProfile(context, jf, jf.userId!),
            onSwitch: () {
              HonuServices.of(context).music?.stop();
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => startPage(signedOut: false)),
                (_) => false,
              );
            },
          ),
        ),
      ),
    );
  }

  /// What the mini player showed last: kept while everything's paused.
  MusicPlayer? _last;

  /// The music the mini player shows: this phone's, or another device's
  /// (its music, or the film on it with its remote). What's playing takes
  /// focus; pausing it doesn't hand the mini player to something else
  /// that's paused, so its pod and remote stay open.
  MusicPlayer _shown(MusicPlayer music) {
    final film = devices.film, other = devices.elsewhere;
    final filmPlaying = film != null && !devices.pausedOf(film);
    final otherPlaying = !music.active && other != null && !other.paused;
    final playing = music.playing
        ? music
        : filmPlaying
        ? _place.remoteFilm ??= RemoteFilm()
        : otherPlaying
        ? _place.remoteMusic ??= RemoteMusic()
        : null;
    if (playing != null) return _last = playing;
    final last = _last;
    final stillThere = last == null
        ? false
        : identical(last, music)
        ? music.active
        : identical(last, _place.remoteFilm)
        ? film != null
        : !music.active && other != null;
    if (last != null && stillThere) return last;
    return _last = music.active
        ? music
        : other != null
        ? _place.remoteMusic ??= RemoteMusic()
        : film != null
        ? _place.remoteFilm ??= RemoteFilm()
        : music;
  }

  /// The sections built: a phone's all from the start; in a computer's
  /// window, which comes and goes, each when first opened.
  final _opened = <int>{};

  /// Each section's subtree, to find its scroll (new ones each era, so
  /// the sections start fresh when the server's back).
  var _keys = (era: -1, keys: <GlobalKey>[]);
  GlobalKey _sectionKey(int i) {
    if (_keys.era != _era) {
      _keys = (era: _era, keys: [for (final _ in tabs) GlobalKey()]);
    }
    return _keys.keys[i];
  }

  /// The tab you're on, tapped again: its page to the top (as iOS).
  void _toTop(int i) {
    ScrollableState? page;
    void look(Element e) {
      if (page != null) return;
      // The first up-and-down scroll is the page's (rows inside go across).
      if (e is StatefulElement && e.state is ScrollableState) {
        final s = e.state as ScrollableState;
        if (axisDirectionToAxis(s.axisDirection) == Axis.vertical) {
          page = s;
          return;
        }
      }
      e.visitChildren(look);
    }

    _sectionKey(i).currentContext?.visitChildElements(look);
    page?.position.animateTo(
      0,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
    );
  }

  /// The sections' scroll ends above the mini player while it shows.
  void _miniShown(bool shown) {
    if (phoneMiniShown.value == shown) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => phoneMiniShown.value = shown,
    );
  }

  Widget _section(String title, String type, HonuColors c) {
    final libraries = _libraries;
    if (libraries == null) return const Center(child: PhoneLoading());
    final library = libraries
        .where((l) => l.collectionType == type)
        .firstOrNull;
    // Offline with no libraries kept from before (Figma M24d).
    if (library == null && (_offline || _noLibraries)) {
      return SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: PhoneNavButton(),
            ),
            if (_offline)
              PhoneOffline(jellyfin: widget.jellyfin)
            else
              PhoneOffline(
                jellyfin: widget.jellyfin,
                text:
                    'The server answered, but not with its libraries. It may '
                    'still be starting.',
                onRetry: () {
                  setState(() => _libraries = null); // the loader
                  _loadLibraries();
                },
              ),
          ],
        ),
      );
    }
    if (library == null) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              const PhoneNavButton(),
              const SizedBox(height: 8),
              Text(
                title,
                style: HonuPhoneText.title.copyWith(color: c.textPrimary),
              ),
              Text(
                'This server has no ${title == 'TV' ? 'TV' : title.toLowerCase()} library.',
                style: HonuPhoneText.body.copyWith(color: c.textSecondary),
              ),
            ],
          ),
        ),
      );
    }
    return type == 'music'
        ? PhoneMusic(
            jellyfin: widget.jellyfin,
            library: library,
            view: _musicView,
            musicMode: _musicMode,
          )
        : PhoneLibraryPage(
            jellyfin: widget.jellyfin,
            library: library,
            title: title,
          );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final floor = phoneFloor(context);
    _opened.addAll(phoneWindow ? [_tab] : [for (var i = 0; i < 5; i++) i]);
    final page = Scaffold(
      body: Stack(
        children: [
          // Each section keeps its place (scroll) while another is open.
          // Offline they show what they last had (Figma M24).
          NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: IndexedStack(
              key: ValueKey(_era),
              index: _tab,
              children: [
                // (Tab doesn't go into a section that's not showing.)
                ExcludeFocus(
                  excluding: _tab != 0,
                  child: PhoneHome(
                    key: _sectionKey(0),
                    jellyfin: widget.jellyfin,
                    place: _place,
                    onSection: (type) => _show(
                      1 +
                          const [
                            'movies',
                            'tvshows',
                            'music',
                            'books',
                          ].indexOf(type),
                    ),
                  ),
                ),
                for (final (t, type) in [
                  ('Movies', 'movies'),
                  ('TV', 'tvshows'),
                  ('Music', 'music'),
                  ('Books', 'books'),
                ])
                  ExcludeFocus(
                    key: _sectionKey(tabs.indexOf(t)),
                    excluding: _tab != tabs.indexOf(t),
                    child: _opened.contains(tabs.indexOf(t))
                        ? _section(t, type, c)
                        : const SizedBox(),
                  ),
              ],
            ),
          ),
          // Music playing: its pod at the bottom (Figma M06).
          // Typing: the keyboard comes up over them.
          Positioned.fill(
            bottom: -MediaQuery.viewInsetsOf(context).bottom,
            child: AnimatedBuilder(
              animation: Listenable.merge([
                _fold,
                phoneMiniShown,
                _musicView,
                parties,
              ]),
              builder: (context, _) => _bottom(context, floor),
            ),
          ),
        ],
      ),
    );
    // "/" on a computer's keyboard: Search.
    return !phoneWindow
        ? page
        : Actions(
            actions: {
              SearchIntent: CallbackAction<SearchIntent>(
                onInvoke: (_) =>
                    openPhoneSearch(context, widget.jellyfin, place: _place),
              ),
            },
            child: Focus(autofocus: true, skipTraversal: true, child: page),
          );
  }

  /// The mini player over the tab bar; scrolled down, the bar folds right
  /// into a circle as tall as itself, the player dropping to it and growing
  /// a circle round it out of its pill (as iOS's Music, mirrored). A watch
  /// party's pod, which has no such circle, sits beside it instead.
  Widget _bottom(BuildContext context, double floor) {
    final full = phonePodWidth(context);
    final h = phonePodPill(full);
    // The pod drops onto the bar, its end parts into the circle, then its
    // buttons space out.
    // Opening: the pod lifts off the icon, the icon goes to its place, then
    // the bar grows out from round it.
    final t = _opening ? _folded(0.4, 0.9) : _folded(0, 0.6);
    // Folded: a circle as tall as the bar, the pod centred on it.
    final pod = phonePodHeight(context);
    // The mini player grows a circle round the folded bar; a watch party's
    // pod doesn't, so the bar keeps plastic of its own beside it.
    final inPod =
        parties.current == null ||
        parties.playing == null ||
        parties.watching != null;
    // Folding, the icon goes ahead of the pod, to not cross its buttons.
    final glide = !inPod
        ? t
        : _opening
        ? _folded(0.3, 0.7)
        : (t * 2.5).clamp(0.0, 1.0);
    final shrink = inPod && _opening ? _folded(0, 0.45) : 0.0;
    return Stack(
      children: [
        if (HonuServices.maybeOf(context)?.music case final music?)
          Positioned(
            left: phonePodSide(context),
            right: phonePodSide(context),
            bottom: lerpDouble(floor + h + 8, floor + (h - pod) / 2, t)!,
            // Which music shows changes as it plays, pauses or moves.
            child: ListenableBuilder(
              listenable: Listenable.merge([
                music.changes, // not its clock
                devices, parties,
              ]),
              builder: (_, _) {
                // In a watch party with the player closed: the party
                // holds this place (Figma M20b), Rejoin on it.
                if ((parties.current, parties.playing)
                    case (final party?, final item?)
                    when parties.watching == null) {
                  _miniShown(true);
                  return Padding(
                    // As far from the folded bar as from the screen's edge.
                    padding: EdgeInsets.only(right: (h + 24) * t),
                    child: PhonePartyPod(party: party, item: item),
                  );
                }
                final shown = _shown(music);
                _miniShown(shown.current != null);
                // The disc on other pages' pods shows the same.
                if (phoneMiniMusic.value != shown) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => phoneMiniMusic.value = shown,
                  );
                }
                return PhoneMiniPlayer(
                  music: shown,
                  fold: _opening ? _folded(0.4, 0.85) : _folded(0.15, 0.75),
                  spread: _folded(
                    _opening ? 0.75 : 0.65,
                    1,
                    Curves.easeOutCubic,
                  ),
                );
              },
            ),
          ),
        Positioned(
          right: phonePodSide(context),
          bottom: floor,
          width: lerpDouble(full, h, t)!,
          height: h,
          // Laid out whole, right-aligned: only the circle takes taps.
          child: OverflowBox(
            alignment: Alignment.centerRight,
            minWidth: full,
            maxWidth: full,
            // Music mode: Music's views in place of the sections.
            child: _musicMode
                ? PhoneTabBar(
                    tabs: [for (final (label, _) in phoneMusicTabs) label],
                    icons: [for (final (_, icon) in phoneMusicTabs) icon],
                    chosen: _musicView.value,
                    fold: t,
                    glide: glide,
                    shrink: shrink,
                    inPod: inPod,
                    onUnfold: _fold.reverse,
                    onChoose: (i) => i == _musicView.value
                        ? _toTop(_musicTab)
                        : _musicView.value = i,
                  )
                : PhoneTabBar(
                    tabs: tabs,
                    chosen: _tab,
                    fold: t,
                    glide: glide,
                    shrink: shrink,
                    inPod: inPod,
                    onUnfold: _fold.reverse,
                    onChoose: (i) => i == _tab ? _toTop(i) : _choose(i),
                  ),
          ),
        ),
      ],
    );
  }
}

/// The ☰ menu (Figma M-nav): search, the sections (yours marked),
/// Downloads and Settings, in the phone's sheet.
void openPhoneNav(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null) return;
  context.findAncestorStateOfType<_PhoneShellState>()?._openNav(
    box.localToGlobal(Offset.zero) & box.size,
    // The page's art, else what's playing, as the folded tab bar.
    PhoneTint.of(context) ??
        blurHashColour(phoneMiniMusic.value?.current?.artBlurHash),
  );
}

/// A section's top row: ☰, then [child] (its title, and Sort, Explore and
/// search in one pill).
class PhoneSectionTop extends StatelessWidget {
  const PhoneSectionTop({
    super.key,
    required this.child,
    this.jellyfin,
    this.title,
  });
  final Widget child;

  /// Given: offline, the Offline pill in place of Sort, Explore and search,
  /// as wide as the three (Figma M25a), beside [title].
  final Jellyfin? jellyfin;

  /// The page's name, shown offline instead of [child] (its search).
  final Widget? title;

  @override
  Widget build(BuildContext context) => switch (jellyfin) {
    final jf? => ValueListenableBuilder(
      valueListenable: jf.reachable,
      builder: (context, online, row) => online
          ? row!
          : PhoneFixedText(
              child: SizedBox(
                height: PhoneSearchBar.height,
                child: Row(
                  children: [
                    const PhoneNavButton(),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: title ?? const SizedBox(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 3 * phoneControl,
                      child: PhoneOfflineChip(jellyfin: jf),
                    ),
                  ],
                ),
              ),
            ),
      child: _row(),
    ),
    null => _row(),
  };

  Widget _row() => PhoneFixedText(
    child: SizedBox(
      height: PhoneSearchBar.height,
      child: Row(
        children: [
          const PhoneNavButton(),
          const SizedBox(width: 12),
          Expanded(child: child),
        ],
      ),
    ),
  );
}

/// Sort and filter, as an icon by search; a sage dot while filters are on.
class PhoneFilterButton extends StatelessWidget {
  const PhoneFilterButton({
    super.key,
    required this.on,
    required this.onPressed,
  });
  final int on; // filters on
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      PhoneIconButton(
        icon: HonuIcons.filter,
        semanticLabel: on > 0 ? 'Sort and filter, $on on' : 'Sort and filter',
        onPressed: onPressed,
      ),
      if (on > 0)
        Positioned(
          right: 4,
          top: 4,
          child: IgnorePointer(
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: context.colors.accentSage,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
    ],
  );
}

/// Explore, as an icon by search.
class PhoneExploreButton extends StatelessWidget {
  const PhoneExploreButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => PhoneIconButton(
    icon: HonuIcons.grid,
    semanticLabel: 'Explore',
    onPressed: onPressed,
  );
}

/// The ☰ button, top left of every section.
class PhoneNavButton extends StatelessWidget {
  const PhoneNavButton({super.key});

  @override
  Widget build(BuildContext context) => PhoneIconButton(
    icon: HonuIcons.menu,
    semanticLabel: 'Menu',
    onPressed: () => openPhoneNav(context),
  );
}
