// The phone's signed-in shell (Figma M01): the five sections, one at a
// time, chosen from the ☰ menu at each one's top left (search, the
// sections, Downloads, Settings) — you mostly stay in one.
import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../app.dart' show startPage;
import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/jellyfin/live.dart';
import '../core/playback/devices.dart';
import '../core/playback/jams.dart';
import '../core/playback/music.dart';
import '../core/playback/parties.dart';
import '../core/playback/remote.dart';
import '../core/playback/remote_film.dart';
import '../core/playback/remote_music.dart';
import '../features/onboarding/services.dart';
import '../features/player/player_page.dart';
import '../features/settings/settings_page.dart';
import '../ui/icons.dart';
import '../ui/plastic.dart' show PlasticPill;
import '../ui/pod.dart' show plasticBase;
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../features/social/social.dart';
import 'phone_home.dart';
import 'phone_library.dart';
import 'phone_mini_player.dart';
import 'phone_party_pod.dart';
import 'phone_music.dart';
import 'phone_downloads.dart';
import 'phone_search.dart';
import 'phone_sort_sheet.dart' show PhoneMenuDivider, PhoneMenuRow;
import 'phone_ui.dart';

class PhoneShell extends StatefulWidget {
  const PhoneShell({super.key, required this.jellyfin});
  final Jellyfin jellyfin;

  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell> with WidgetsBindingObserver {
  static const tabs = ['Home', 'Movies', 'TV', 'Music', 'Books'];
  int _tab = 0;

  /// The server's libraries; a tab shows the first of its kind.
  List<Library>? _libraries;

  /// Your other devices can hand music to this phone or control it, and
  /// it sees theirs (Playing on), as the TV's Home does.
  late final _live = JellyfinLive(widget.jellyfin);
  // Friends and your status (Home's avatars, Playing on's invites).
  late final _social = Social(widget.jellyfin);

  /// The music on another of your devices, shown and controlled when
  /// nothing plays here (made when first needed).
  RemoteMusic? _remoteMusic;

  /// A film on another of your devices (the box), its remote shown when no
  /// music plays anywhere (made when first needed).
  RemoteFilm? _remoteFilm;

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
    _loadLibraries();
    WidgetsBinding.instance.addObserver(this);
    widget.jellyfin.reachable.addListener(_reachable);
    // Notices the network going (or coming back) without a tap: a quiet
    // check when nothing's asked the server for 15 s, every 5 s offline.
    _checkIn = Timer.periodic(const Duration(seconds: 5), (_) => _check());
  }

  void _reachable() => widget.jellyfin.reachable.value ? _back() : _gone();

  void _gone() {
    if (!_offline && !_waking && mounted) setState(() => _offline = true);
  }

  /// Just back from the lock screen: the network takes a moment to come
  /// back, so the equaliser shows (not the offline page) while it's
  /// asked a few times; offline only when it never answers.
  bool _waking = false;

  bool _asking = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return unawaited(_wake());
    // Locked or away: requests failing now (the network going) mean
    // nothing, and on the way back the equaliser shows, not offline.
    if (!_waking && mounted) setState(() => _waking = true);
  }

  Future<void> _wake() async {
    if (_asking) return;
    _asking = true;
    setState(() => _waking = true);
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
    setState(() => _waking = false);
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

  Future<void> _check({bool now = false}) async {
    final quiet = DateTime.now().difference(widget.jellyfin.lastAnswer);
    if (!now && !_offline && quiet < const Duration(seconds: 15)) return;
    try {
      await widget.jellyfin.publicInfo();
      _back();
    } on JellyfinException catch (e) {
      if (PhoneOffline.means(e)) _gone();
    }
  }

  void _loadLibraries() {
    widget.jellyfin.libraries().then(
      (l) => mounted ? setState(() => _libraries = l) : null,
      onError: (Object e) =>
          mounted ? setState(() => _libraries = const []) : null,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Not in single-screen tests (no app around): it polls the server.
    final music = HonuServices.maybeOf(context)?.music;
    if (music == null) return;
    _live.start();
    devices.attach(widget.jellyfin);
    // Songs started here go to the device with the music, if another.
    music.elsewhere = devices.sendSongs;
    _live.commands
        .where((c) => remoteCommands.contains(c.type))
        .listen((c) => applyRemote(music, widget.jellyfin, c));
    jams.attach(widget.jellyfin, music); // MU-8
    // Watch parties (SO-13), as the TV's Home: joining opens the player
    // in step.
    parties
      ..attach(widget.jellyfin, _live.commands)
      ..openPlayer = (item, at) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              PlayerPage(jellyfin: widget.jellyfin, item: item, startAt: at),
        ),
      );
    parties.addListener(_partyChanged);
    _social.start();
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
      setState(() => _tab = 0);
    }
    _wasWatching = now;
  }

  @override
  void dispose() {
    _checkIn?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.jellyfin.reachable.removeListener(_reachable);
    _live.close();
    _social.dispose();
    devices.detach();
    jams.detach();
    parties
      ..removeListener(_partyChanged)
      ..detach();
    _remoteMusic?.dispose();
    _remoteFilm?.dispose();
    super.dispose();
  }

  /// The ☰ menu: from the ☰ button at [from], it grows into the tray.
  void _openNav(Rect from) {
    final jf = widget.jellyfin;
    void push(Widget page) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => page));
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        barrierColor: context.colors.overlayDim,
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (route, a, _) => _NavTray(
          from: from,
          grow: a,
          jellyfin: jf,
          tabs: tabs,
          chosen: _tab,
          onChoose: (i) => setState(() => _tab = i),
          onSearch: () => openPhoneSearch(context, jf),
          onDownloads: () => openPhoneDownloads(context, jf),
          onSettings: () => push(SettingsPage(jellyfin: jf)),
          onSwitch: () {
            HonuServices.of(context).music?.stop();
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => startPage(signedOut: false)),
              (_) => false,
            );
          },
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
        ? _remoteFilm ??= RemoteFilm()
        : otherPlaying
        ? _remoteMusic ??= RemoteMusic()
        : null;
    if (playing != null) return _last = playing;
    final last = _last;
    final stillThere = last == null
        ? false
        : identical(last, music)
        ? music.active
        : identical(last, _remoteFilm)
        ? film != null
        : !music.active && other != null;
    if (last != null && stillThere) return last;
    return _last = music.active
        ? music
        : other != null
        ? _remoteMusic ??= RemoteMusic()
        : film != null
        ? _remoteFilm ??= RemoteFilm()
        : music;
  }

  Widget _section(String title, String type, HonuColors c) {
    final libraries = _libraries;
    if (libraries == null) return const Center(child: PhoneLoading());
    final library = libraries
        .where((l) => l.collectionType == type)
        .firstOrNull;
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
        ? PhoneMusic(jellyfin: widget.jellyfin, library: library)
        : PhoneLibraryPage(
            jellyfin: widget.jellyfin,
            library: library,
            title: title,
          );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final double floor = bottom > 0 ? bottom : 16;
    return Scaffold(
      body: Stack(
        children: [
          // Each section keeps its place (scroll) while another is open.
          if (_offline && _waking)
            const Center(child: PhoneLoading())
          else if (_offline)
            SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
                    child: PhoneNavButton(),
                  ),
                  PhoneOffline(
                    jellyfin: widget.jellyfin,
                    onRetry: () => _check(now: true),
                  ),
                ],
              ),
            )
          else
            IndexedStack(
              key: ValueKey(_era),
              index: _tab,
              children: [
                PhoneHome(
                  jellyfin: widget.jellyfin,
                  onSection: (type) => setState(
                    () => _tab =
                        1 +
                        const [
                          'movies',
                          'tvshows',
                          'music',
                          'books',
                        ].indexOf(type),
                  ),
                ),
                for (final (t, type) in [
                  ('Movies', 'movies'),
                  ('TV', 'tvshows'),
                  ('Music', 'music'),
                  ('Books', 'books'),
                ])
                  _section(t, type, c),
              ],
            ),
          // Music playing: its pod at the bottom (Figma M06).
          if (HonuServices.maybeOf(context)?.music case final music?)
            Positioned(
              left: 24,
              right: 24,
              bottom:
                  floor +
                  phonePodPill(MediaQuery.sizeOf(context).width - 48) +
                  8,
              // Which music shows changes as it plays, pauses or moves.
              child: ListenableBuilder(
                listenable: Listenable.merge([music, devices, parties]),
                builder: (_, _) {
                  // In a watch party with the player closed: the party
                  // holds this place (Figma M20b), Rejoin on it.
                  if ((parties.current, parties.playing)
                      case (final party?, final item?)
                      when parties.watching == null) {
                    return PhonePartyPod(party: party, item: item);
                  }
                  final shown = _shown(music);
                  // The disc on other pages' pods shows the same.
                  if (phoneMiniMusic.value != shown) {
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => phoneMiniMusic.value = shown,
                    );
                  }
                  return PhoneMiniPlayer(music: shown);
                },
              ),
            ),
          Positioned(
            left: 24,
            right: 24,
            bottom: floor,
            child: PhoneTabBar(
              tabs: tabs,
              chosen: _tab,
              onChoose: (i) => setState(() => _tab = i),
            ),
          ),
        ],
      ),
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
  );
}

/// A section's top row: ☰, then [child] (its title and search button),
/// with [tools] (Sort, Explore) just left of the search button, fading
/// while the search bar is open over them.
class PhoneSectionTop extends StatelessWidget {
  const PhoneSectionTop({
    super.key,
    required this.child,
    this.tools = const [],
    this.searching = false,
  });
  final Widget child;
  final List<Widget> tools;
  final bool searching;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: PhoneSearchBar.height,
    child: Row(
      children: [
        const PhoneNavButton(),
        const SizedBox(width: 12),
        Expanded(
          child: Stack(
            alignment: Alignment.centerRight,
            children: [
              child,
              Positioned(
                right: phoneControl + 10,
                child: IgnorePointer(
                  ignoring: searching,
                  child: AnimatedOpacity(
                    opacity: searching ? 0 : 1,
                    duration: const Duration(milliseconds: 150),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 10,
                      children: tools,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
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
        icon: HonuIcons.layers,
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

/// The ☰ menu (Figma M21c): the ☰ button grows into a plastic tray as the
/// hold menu's, down to the bottom of the screen; ✕ takes ☰'s place.
/// Search (the search bar, as elsewhere), the sections (yours raised),
/// Downloads, Settings and Switch profile.
class _NavTray extends StatefulWidget {
  const _NavTray({
    required this.from,
    required this.grow,
    required this.jellyfin,
    required this.tabs,
    required this.chosen,
    required this.onChoose,
    required this.onSearch,
    required this.onDownloads,
    required this.onSettings,
    required this.onSwitch,
  });
  final Rect from; // the ☰ button, on the screen
  final Animation<double> grow;
  final Jellyfin jellyfin;
  final List<String> tabs;
  final int chosen;
  final ValueChanged<int> onChoose;
  final VoidCallback onSearch, onDownloads, onSettings, onSwitch;

  @override
  State<_NavTray> createState() => _NavTrayState();
}

class _NavTrayState extends State<_NavTray> {
  static const _icons = [
    HonuIcons.home,
    HonuIcons.film,
    HonuIcons.tv,
    HonuIcons.music,
    HonuIcons.book,
  ];
  static const _countKeys = [
    null,
    'MovieCount',
    'SeriesCount',
    'AlbumCount',
    'BookCount',
  ];
  Map<String, int> _counts = const {};
  final _field = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.jellyfin.itemCounts().then(
      (c) => mounted ? setState(() => _counts = c) : null,
      onError: (Object _) {}, // no counts: the rows without them
    );
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  // Lined up with ✕ (its icon centred in the ☰ button): every icon under
  // its icon, every word where the heading starts. The tray's list starts
  // as far in from the screen as the button.
  static const _iconAt = (phoneControl - 20) / 2; // from the list's edge
  static const _wordsAt = phoneControl + 12; // the heading, beside ✕
  static const _gap = _wordsAt - _iconAt - 20; // icon to words

  /// A row in from the tray's edges, its count as far in from the right as
  /// its icon from the left (the raised pill's edges).
  static Widget _inset(Widget row) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: _iconAt),
    child: row,
  );

  /// Closes the tray, then [then] (a page opens over the section).
  void _go(VoidCallback then) {
    Navigator.of(context).pop();
    then();
  }

  String? _count(int i) => switch (_countKeys[i]) {
    final key? => switch (_counts[key]) {
      final n? => _thousands(n),
      null => null,
    },
    null => null,
  };

  static String _thousands(int n) => n.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final size = MediaQuery.sizeOf(context);
    final from = widget.from;
    // Its ✕ where ☰ was: 4 from the screen's sides, 16 above the button.
    final tray = Rect.fromLTRB(4, from.top - 16, size.width - 4, size.height);
    final users = HonuServices.maybeOf(context)?.store;
    final me = users?.profiles
        .where((p) => p.userId == widget.jellyfin.userId)
        .firstOrNull;
    final saving = downloads.all.where((d) => !d.done).length;
    final menu = <Widget>[
      const PhoneMenuDivider(),
      const SizedBox(height: 8),
      // Search as it looks elsewhere: tapped, the search page opens.
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _go(widget.onSearch),
        child: AbsorbPointer(
          child: PhoneSearchBar(
            controller: _field,
            open: true,
            autofocus: false,
            closable: false,
            // The bar's face sits inset in its plastic.
            leading: _iconAt - (phoneControl - phoneControlFace) / 2,
            gap: _gap,
            onOpen: () {},
            onClose: () {},
          ),
        ),
      ),
      const SizedBox(height: 8),
      for (final (i, t) in widget.tabs.indexed)
        Stack(
          clipBehavior: Clip.none,
          children: [
            if (i == widget.chosen)
              Positioned(
                left: 0,
                right: 0,
                top: 4,
                bottom: 4,
                child: LayoutBuilder(
                  builder: (_, box) => PhonePlastic(size: box.biggest),
                ),
              ),
            _inset(
              PhoneMenuRow(
                gap: _gap,
                icon: _icons[i],
                label: t,
                value: _count(i),
                onTap: () => _go(() => widget.onChoose(i)),
              ),
            ),
          ],
        ),
      const PhoneMenuDivider(),
      _inset(
        PhoneMenuRow(
          gap: _gap,
          icon: HonuIcons.download,
          label: 'Downloads',
          value: [
            if (downloads.usedBytes > 0) byteSize(downloads.usedBytes),
            if (saving > 0) '$saving saving',
          ].join(' · '),
          onTap: () => _go(widget.onDownloads),
        ),
      ),
      _inset(
        PhoneMenuRow(
          gap: _gap,
          icon: HonuIcons.settings,
          label: 'Settings',
          onTap: () => _go(widget.onSettings),
        ),
      ),
      const PhoneMenuDivider(),
      _inset(
        PhoneMenuRow(
          gap: _gap,
          icon: HonuIcons.users,
          label: 'Switch profile',
          onTap: () => _go(widget.onSwitch),
        ),
      ),
    ];
    return AnimatedBuilder(
      animation: widget.grow,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(widget.grow.value);
        final shown = Rect.lerp(from, tray, t)!;
        // The words come in once the tray has mostly grown.
        final words = ((t - 0.55) / 0.45).clamp(0.0, 1.0);
        return Material(
          type: MaterialType.transparency,
          child: Stack(
            children: [
              Positioned.fromRect(
                rect: shown,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    lerpDouble(from.height / 2, 28, t)!,
                  ),
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: tray.width,
                    maxWidth: tray.width,
                    minHeight: tray.height,
                    maxHeight: tray.height,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: PlasticPill(
                            base: plasticBase(context, null),
                            radius: 28,
                            child: const SizedBox.expand(),
                          ),
                        ),
                        Opacity(
                          opacity: words,
                          child: ListView(
                            // In line with the ☰ button (the tray is 4 in).
                            padding: EdgeInsets.fromLTRB(
                              from.left - 4,
                              16 + from.height + 12,
                              from.left - 4,
                              24 + MediaQuery.paddingOf(context).bottom,
                            ),
                            children: menu,
                          ),
                        ),
                        // Beside ✕: whose Honu this is, as the hold menu's
                        // heading.
                        Positioned(
                          left: from.left - 4 + from.width + 12,
                          top: 16,
                          height: from.height,
                          child: Opacity(
                            opacity: words,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  HonuText.label('Honu'),
                                  style: HonuPhoneText.label.copyWith(
                                    color: c.textTertiary,
                                  ),
                                ),
                                if (me != null)
                                  Text(
                                    me.userName,
                                    style: HonuPhoneText.title.copyWith(
                                      fontSize: 24,
                                      color: c.textPrimary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // ☰ turns into ✕, in its place.
              Positioned.fromRect(
                rect: from,
                child: PhoneIconButton(
                  icon: t < 0.5 ? HonuIcons.menu : HonuIcons.close,
                  semanticLabel: 'Close menu',
                  size: from.width,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The tab bar (Figma M21d, Glass A): the sections' icons in a plastic
/// pill [phoneControl] tall, the one you're on in a raised face; ☰ has the
/// rest.
class PhoneTabBar extends StatelessWidget {
  const PhoneTabBar({
    super.key,
    required this.tabs,
    required this.chosen,
    required this.onChoose,
  });

  static const icons = _NavTrayState._icons;
  final List<String> tabs;
  final int chosen;
  final ValueChanged<int> onChoose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        // As tall as a pod's long part; the chosen tab's face 48/64 of it.
        final h = phonePodPill(box.maxWidth), face = h * 48 / 64;
        return PhonePlastic(
          size: Size(box.maxWidth, h),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: (h - face) / 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final (i, t) in tabs.indexed)
                  Semantics(
                    button: true,
                    selected: i == chosen,
                    label: t,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChoose(i),
                      child: SizedBox(
                        height: h,
                        child: Center(
                          child: () {
                            final icon = SizedBox(
                              width: 64,
                              height: face,
                              child: Center(
                                child: HonuIcon(
                                  icons[i],
                                  size: 22,
                                  color: i == chosen
                                      ? c.textPrimary
                                      : c.textSecondary,
                                ),
                              ),
                            );
                            return i == chosen ? PhoneFace(child: icon) : icon;
                          }(),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
