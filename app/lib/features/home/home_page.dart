// Home (Figma 04 and 04e): a full-bleed hero of suggestions, then rows of
// Continue Watching, Next Up and the newest in each library. Moving down
// into the rows scrolls the hero away; the nav bar stays on top.
import 'dart:async';

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart'
    show Drag, GestureBinding, PointerScrollEvent;
import 'package:material_ui/material_ui.dart';

import '../../app.dart' show startPage;
import '../downloads/download_parts.dart';
import '../open_page.dart';
import 'signed_in.dart';
import '../../core/image_store.dart' show serverImage;
import '../../core/desktop_bridge.dart';
import '../../core/downloads.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/parties.dart';
import '../../ui/blurhash.dart';
import '../../ui/focus_section.dart';
import '../library/library_view.dart';
import '../books/books_view.dart';
import '../music/album_menu.dart';
import '../music/music_view.dart';
import 'update_pod.dart';
import '../search/search_view.dart';
import '../playback/play.dart';
import '../player/party_pod.dart';
import '../../ui/back_to_top.dart';
import '../../ui/controls.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/logo.dart';
import '../../ui/media.dart';
import '../../ui/motion.dart';
import '../../ui/nav.dart';
import '../../ui/pod.dart';
import '../../ui/pod_lane.dart';
import '../../ui/reload_on_save.dart' show userDataChanged;
import '../../ui/theme.dart';
import '../../ui/tile_row.dart';
import '../../ui/tokens.dart';
import '../../ui/tv_canvas.dart';
import '../../ui/user_face.dart';
import '../../ui/message.dart';
import '../onboarding/services.dart';
import '../onboarding/server_address.dart';
import '../playback/item_menu.dart';
import '../settings/settings_page.dart';
import '../social/friend_page.dart';
import '../social/presence.dart';
import '../social/social.dart';

/// Nav tab names for the library types Honu shows (films and series
/// first; Music and Books tabs follow their libraries).
const _tabNames = {
  'movies': 'Movies',
  'tvshows': 'TV',
  'music': 'Music',
  'books': 'Books',
};

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.jellyfin, this.social, this.place});
  final Jellyfin jellyfin;

  /// From [SignedIn] (null in single-screen tests).
  final Social? social;
  final HomePlace? place;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Jellyfin get _jf => widget.jellyfin;
  final _scroll = ScrollController();

  /// A trackpad swipe over the hero, moving the page.
  Drag? _heroDrag;

  /// Honu Social: friends' presence and your status (top right).
  late final _social = widget.social ?? Social(widget.jellyfin);
  late final _place = widget.place ?? HomePlace();

  /// Someone's pod is open.
  bool _podOpen = false;
  bool get _navAway => _podOpen && narrowDesktop(context);

  final _presence = GlobalKey<PresenceState>();
  final _dots = FocusNode();

  List<MediaItem> _hero = [];
  int _heroIndex = 0;
  Timer? _rotate;
  List<Library> _libraries = [];
  List<(String, List<MediaItem>, bool wide)> _rows = [];

  /// Friends are watching: shows and films friends started
  /// lately, and who (user ids) watched each.
  List<MediaItem> _friendsWatching = const [];
  Map<String, List<String>> _watchers = const {};
  bool _socialSeen = false;
  bool _loaded = false;

  /// Recently added is still on its way (not "Nothing to watch" yet).
  bool _more = false;

  /// Why Home couldn't load (null when it did).
  JellyfinError? _problem;

  /// Seconds until the next automatic try while the server is unreachable.
  int _retryIn = 0;
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    _wasWatching = parties.watching;
    FocusManager.instance.addListener(_toOwnTab);
    // Watched or favourite changed from a menu anywhere (a library tab):
    // Continue watching and Next up follow.
    userDataChanged.addListener(_refreshRows);
    refreshPages.addListener(_load); // Cmd+R: everything, the hero too
    setSettingsMenu(this, _openSettings);
    _social.addListener(_socialArrived);
    parties.addListener(_partyChanged);
    // A window that got wide on another tab than Home shows it at once.
    if (_place.libraries case final known?
        when _place.section != 'Home' || _place.search.isNotEmpty) {
      _libraries = known;
      _loaded = _more = true;
      _toPlace();
    }
    _load();
    _startRotating();
  }

  // Up from anywhere on a tab's page into the nav bar lands on that tab's
  // pill, not whichever pill happened to be above.
  FocusNode? _lastFocus;
  void _toOwnTab() {
    final now = FocusManager.instance.primaryFocus;
    final from = _lastFocus;
    _lastFocus = now;
    if (now == null || from == null || !mounted) return;
    if (!_tabNodes.contains(now) ||
        _tabNodes.contains(from) ||
        from == _downloadsNode) {
      return;
    }
    // Clicking into the desktop search field is meant: it stays there.
    if (desktopLayout && _tabNodes.indexOf(now) == _searchTab) return;
    if (_tab < _tabNodes.length && now != _tabNodes[_tab]) {
      // After this focus change has settled (a request made while it's
      // being announced would be dropped).
      scheduleMicrotask(() {
        if (mounted && _tabNodes[_tab] != FocusManager.instance.primaryFocus) {
          _tabNodes[_tab].requestFocus();
        }
      });
    }
  }

  static const _friendsTitle = 'Friends are watching';

  /// Home's rows, with Friends are watching after Next up (or
  /// Continue watching, or first).
  List<(String, List<MediaItem>, bool)> get _shownRows {
    if (_friendsWatching.isEmpty) return _rows;
    final after = _rows.lastIndexWhere(
      (r) => r.$1 == 'Next up' || r.$1 == 'Continue watching',
    );
    return [..._rows]
      ..insert(after + 1, (_friendsTitle, _friendsWatching, false));
  }

  /// The first answer from Honu Social brings Friends are watching.
  void _socialArrived() {
    if (_socialSeen || !_social.available) return;
    _socialSeen = true;
    _loadFriendsWatching();
  }

  Future<void> _loadFriendsWatching() async {
    if (!_social.available) return;
    try {
      final recent = await _jf.socialRecent();
      final items = await _jf.itemsById([for (final r in recent) r.itemId]);
      if (!mounted) return;
      setState(() {
        _friendsWatching = items;
        _watchers = {for (final r in recent) r.itemId: r.userIds};
      });
    } on JellyfinException {
      // Keep what's there.
    }
  }

  /// Home on top, its hero at least partly on screen: else the next picture
  /// would be fetched and faded in for nobody (under a film, say).
  bool get _heroSeen =>
      _tab == 0 &&
      WidgetsBinding.instance.lifecycleState != AppLifecycleState.hidden &&
      (ModalRoute.of(context)?.isCurrent ?? true) &&
      (!_scroll.hasClients ||
          _scroll.offset < _scroll.position.viewportDimension);

  void _startRotating() {
    _rotate?.cancel();
    _rotate = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_heroSeen && !reduceMotion) _step(1);
    });
  }

  /// The suggestion asked for last (browsing can run ahead of loading).
  int _wanted = 0;

  /// Moves the hero on once the next picture and logo are loaded, so the
  /// art, logo and text all fade in together.
  Future<void> _step(int by) async {
    if (_hero.length < 2) return;
    final next = (_wanted + by) % _hero.length;
    _wanted = next;
    final item = _hero[next];
    await Future.wait([
      for (final art in [item.backdrop, item.logo])
        if (art != null)
          precacheImage(
            serverImage(
              art == item.logo
                  ? _jf.imageUrl(art, maxWidth: 1100)
                  : _jf.fullImageUrl(art), // the hero: full quality
              _jf.headers,
            ),
            context,
            onError: (_, _) {},
          ),
    ]).timeout(const Duration(seconds: 4), onTimeout: () => []);
    if (!mounted || _wanted != next) return;
    _place.hero = item.id;
    setState(() => _heroIndex = next);
  }

  /// Browsing by hand restarts the 10 s clock.
  void _browse(int by) {
    _step(by);
    _startRotating();
  }

  @override
  void dispose() {
    setSettingsMenu(this, null);
    _social.removeListener(_socialArrived);
    parties.removeListener(_partyChanged);
    FocusManager.instance.removeListener(_toOwnTab);
    refreshPages.removeListener(_load);
    userDataChanged.removeListener(_refreshRows);
    _rotate?.cancel();
    _retry?.cancel();
    _scroll.dispose();
    _dots.dispose();
    _searchText.dispose();
    _libraryEntry.dispose();
    _tabScroll.dispose();
    _heroNode.dispose();
    _downloadsNode.dispose();
    for (final n in _tabNodes) {
      n.dispose();
    }
    super.dispose();
  }

  /// Next up without what's already in Continue watching: Jellyfin lists a
  /// show's started episode in both.
  static List<MediaItem> _notResumed(
    List<MediaItem> next,
    List<MediaItem> resume,
  ) {
    final ids = {for (final i in resume) i.id};
    final shows = {for (final i in resume) ?i.seriesId};
    return [
      for (final i in next)
        if (!ids.contains(i.id) && !shows.contains(i.seriesId)) i,
    ];
  }

  /// Recently added: a row for each library, as on the phone.
  Future<List<(String, List<MediaItem>, bool)>> _latest(
    List<Library> libraries,
  ) async {
    final shown = shownLibraries(libraries);
    final items = await Future.wait([
      for (final l in shown)
        l.collectionType == 'music'
            ? _jf.latestAlbums(l.id)
            : _jf.latest(l.id, people: l.collectionType == 'books'),
    ]);
    return [
      for (final (i, l) in shown.indexed)
        ('Recently added · ${l.name}', items[i], false),
    ];
  }

  /// Just the rows (the hero stays as it is): after a title was marked
  /// watched or favourite from a menu, here or on a library tab.
  Future<void> _refreshRows() async {
    try {
      final (resume, next, latest) = await (
        _jf.continueWatching(),
        _jf.nextUp(),
        _latest(_libraries),
      ).wait;
      if (!mounted) return;
      setState(() {
        _rows = [
          ('Continue watching', resume, true),
          ('Next up', _notResumed(next, resume), true),
          ...latest,
        ].where((r) => r.$2.isNotEmpty).toList();
      });
    } on Object {
      // (Three at once fail as a ParallelWaitError, not a JellyfinException.)
      // Keep the rows as they are; the next full load catches up.
    }
  }

  /// Once the tabs are known: the one you were on before a computer's window
  /// got wide.
  bool _placed = false;
  void _toPlace() {
    if (_placed) return;
    _placed = true;
    final at = _tabLibraries.indexWhere((t) => t.$1 == _place.section);
    if (at >= 0) _tab = at + 1;
    if (_place.search case final typed when typed.isNotEmpty) {
      _tab = _searchTab;
      _searchText.text = typed;
    }
  }

  /// On its way ("Try again" pressed, or the countdown's end).
  bool _trying = false;

  Future<void> _load() async {
    if (_trying) return;
    _retry?.cancel();
    setState(() => _trying = true);
    try {
      await _loadPage();
    } finally {
      if (mounted) setState(() => _trying = false);
    }
  }

  Future<void> _loadPage() async {
    // What's seen first (the hero, Continue watching, Next up) shows as
    // soon as it's here, so the first row takes focus at once; Recently
    // added follows as it comes.
    final libraries = _jf.libraries();
    final latest = libraries.then(_latest);
    latest.ignore(); // its failure is caught below, after the first rows
    final List<(String, List<MediaItem>, bool)> first;
    try {
      final results = await Future.wait([
        _jf.suggestions(),
        _jf.continueWatching(),
        _jf.nextUp(),
      ]);
      final all = await libraries;
      if (!mounted) return;
      first = [
        ('Continue watching', results[1], true),
        ('Next up', _notResumed(results[2], results[1]), true),
      ];
      setState(() {
        _libraries = _place.libraries = all;
        _hero = results[0];
        // (A window that got wide: the one that was showing.)
        _heroIndex = _wanted = math.max(
          0,
          layoutJustChanged ? _hero.indexWhere((i) => i.id == _place.hero) : 0,
        );
        _rows = first.where((r) => r.$2.isNotEmpty).toList();
        _more = true;
        _loaded = true;
        _problem = null;
        _toPlace();
      });
      _loadFriendsWatching();
      // The server answers: downloads cut off carry on.
      if (canDownload) downloads.resume(_jf);
    } on JellyfinException catch (e) {
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _problem = e.error;
      });
      if (e.error == JellyfinError.unreachable) _countDown();
      return;
    }
    List<(String, List<MediaItem>, bool)> rest = const [];
    try {
      rest = await latest;
    } on JellyfinException {
      // Home stays with what it has; the next load catches up.
    }
    if (!mounted) return;
    setState(() {
      _rows = [...first, ...rest].where((r) => r.$2.isNotEmpty).toList();
      _more = false;
    });
  }

  /// Figma 18a: the server can't be reached (or Home failed to load).
  Widget _problemScreen(HonuColors c) {
    // The sign-in ended (replaced by signing in again elsewhere on this
    // device, or signed out): sign in again, not a dead end.
    if (_problem == JellyfinError.unauthorized) {
      return Scaffold(
        body: HonuMessage(
          icon: HonuIcons.user,
          iconColor: c.error,
          title: 'Sign in again',
          body: 'Your sign-in to $_serverName has ended.',
          actions: [
            HonuButton(
              label: 'Sign in',
              autofocus: true,
              onPressed: () {
                final p = profileOf(context, widget.jellyfin);
                if (p != null) signInAgain(context, p);
              },
            ),
            HonuButton(
              label: 'Switch profile',
              onPressed: () => Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => startPage(signedOut: false)),
                (_) => false,
              ),
            ),
          ],
        ),
      );
    }
    final offline = _problem == JellyfinError.unreachable;
    return Scaffold(
      body: HonuMessage(
        icon: offline ? HonuIcons.wifiOff : HonuIcons.alert,
        iconColor: c.error,
        title: offline ? 'Can’t reach $_serverName' : 'Home didn’t load',
        body: offline
            ? 'It might be off or restarting. Honu will keep trying.'
            : 'Something went wrong talking to $_serverName.',
        actions: [
          HonuButton(label: 'Try again', autofocus: true, onPressed: _load),
          // What's saved here plays without the server.
          if (offline && canDownload && downloads.all.isNotEmpty)
            HonuButton(
              label: 'Downloads',
              onPressed: () => openDownloads(context, _jf),
            ),
          HonuButton(
            label: 'Switch profile',
            onPressed: () => Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => startPage(signedOut: false)),
              (_) => false,
            ),
          ),
        ],
        footnote: offline
            ? Text(
                HonuText.label(
                  _trying ? 'Trying now' : 'Trying again in $_retryIn',
                ),
                style: HonuText.labelStyle.copyWith(color: c.textTertiary),
              )
            : null,
      ),
    );
  }

  /// Unreachable server: try again every 10 s, showing the countdown.
  void _countDown() {
    _retry?.cancel();
    setState(() => _retryIn = 10);
    _retry = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (_retryIn <= 1) {
        t.cancel();
        _load();
      } else {
        setState(() => _retryIn--);
      }
    });
  }

  /// The server's name as saved with this profile ("Living Room").
  String get _serverName =>
      profileOf(context, widget.jellyfin)?.serverName ??
      Uri.parse(_jf.baseUrl).host;

  Future<void> _openSettings() => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => SettingsPage(jellyfin: _jf)));

  Future<void> _open(MediaItem item) async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => itemPage(_jf, item)));
    _refreshRows(); // something may have been watched
  }

  /// Any item a friend has: a book or album on its own page, else details.
  Future<void> _openAny(MediaItem item) async {
    if (!item.isBook && !item.isAlbum && !item.isArtist) return _open(item);
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => itemPage(_jf, item)));
  }

  Future<void> _play(MediaItem item) async {
    await playItem(context, _jf, item); // (the rows follow userDataChanged)
  }

  /// 0 is Home; then one tab per library type in [_tabNames].
  int _tab = 0;
  final _tabNodes = <FocusNode>[];

  /// The nav's Downloads button, after the tabs (there once something's
  /// saved).
  final _downloadsNode = FocusNode();

  /// Desktop: what's typed in the nav's search field. Typing opens the
  /// search tab; leaving the tab clears it.
  late final TextEditingController _searchText = TextEditingController()
    ..addListener(() {
      if (_searchText.text.isNotEmpty) _selectTab(_searchTab);
      if (_tab == _searchTab) setState(() {});
    });

  /// A library tab's first control (Movies' Sort chip, Music's view chip),
  /// for Down from the nav bar, whichever tab is above it.
  final _libraryEntry = FocusNode();

  /// A library tab's scrolling (Back first goes back to its top).
  final _tabScroll = ScrollController();

  /// The hero's Play: Up from the first row comes back to it.
  final _heroNode = FocusNode();

  /// Libraries behind the tabs after Home (the first of each type).
  List<(String, Library)> get _tabLibraries => [
    for (final e in _tabNames.entries)
      if (_libraries.where((l) => l.collectionType == e.key).firstOrNull
          case final l?)
        (e.value, l),
  ];

  /// Search comes after the library tabs.
  int get _searchTab => _tabLibraries.length + 1;

  /// On from Search to the avatars: Home shows behind them (as it does
  /// coming round from Home), not the search page.
  void _toAvatars() {
    final first = _presence.currentState?.order.firstOrNull;
    if (first == null) return;
    if (_tab == _searchTab) setState(() => _tab = 0);
    first.requestFocus();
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
      final home = ModalRoute.of(context);
      Navigator.of(context).popUntil((r) => r == home);
      if (_tab != 0) _selectTab(0);
      // The pod appears a frame later; Rejoin takes focus (the TV's remote).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (partyRejoin.context != null) partyRejoin.requestFocus();
      });
    }
    _wasWatching = now;
  }

  void _toHomeTab() => _tab == 0 ? _tabNodes[0].requestFocus() : _selectTab(0);

  /// Bumpers: along the nav bar's tabs, then on past Search to online
  /// friends and your avatar (and back).
  void _bump(int step) {
    final p = _presence.currentState;
    final stops = p?.order ?? const <FocusNode>[];
    final at = stops.indexWhere((n) => n.hasPrimaryFocus);
    if (at >= 0) {
      final to = at + step;
      // Past your avatar, round to Home.
      if (to >= stops.length) return _toHomeTab();
      if (to >= 0) return stops[to].requestFocus();
      return _tab == _searchTab
          ? _tabNodes[_searchTab].requestFocus()
          : _selectTab(_searchTab);
    }
    if (step > 0 && _tab == _searchTab && stops.isNotEmpty) {
      return _toAvatars();
    }
    // Before Home, round to your avatar.
    if (step < 0 && _tab == 0 && stops.isNotEmpty) {
      return stops.last.requestFocus();
    }
    _selectTab(_tab + step);
  }

  /// Shows a tab (nav bar or bumpers) and puts focus on its nav pill, since
  /// whatever was focused in the old tab is gone.
  void _selectTab(int index) {
    if (index == _tab || index < 0 || index > _searchTab) return;
    if (index != _searchTab) _searchText.clear();
    setState(() => _tab = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (index < _tabNodes.length) _tabNodes[index].requestFocus();
    });
  }

  /// Back to the top when focus returns to the hero from the rows (not when
  /// the page on top closes and gives focus back: Home stays where it was).
  void _scrollTop() {
    if (ModalRoute.of(context)?.secondaryAnimation?.isDismissed == false) {
      return;
    }
    if (_scroll.hasClients && _scroll.offset != 0) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// A full-width layer that moves up with the page as it scrolls.
  Widget _withScroll(Widget child, {required double height}) => Positioned.fill(
    child: AnimatedBuilder(
      animation: _scroll,
      builder: (context, child) => Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: _scroll.hasClients ? -_scroll.offset : 0,
            height: height,
            child: child!,
          ),
        ],
      ),
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hero = _hero.isEmpty ? null : _hero[_heroIndex % _hero.length];
    final libraries = _tabLibraries;
    final tabs = ['Home', for (final (name, _) in libraries) name];
    while (_tabNodes.length < tabs.length + 1) {
      _tabNodes.add(FocusNode());
    }
    final library = _tab == 0 || _tab == _searchTab
        ? null
        : libraries[_tab - 1].$2;
    if (_placed) {
      _place
        ..section = tabs.elementAtOrNull(_tab) ?? 'Home'
        ..search = _tab == _searchTab ? _searchText.text : '';
    }
    if (_problem != null) return _problemScreen(c);
    // How much taller than 16:9 the screen is (16:10 windows, the Deck): the
    // hero grows by it, so the first row stays half under the mini player,
    // which sits at the bottom.
    final taller = MediaQuery.sizeOf(context).height - 1080;
    // Bumpers anywhere on Home switch the nav tabs; Back on a library tab
    // returns to Home.
    // "/" on a keyboard: Search.
    return Actions(
      actions: {
        SearchIntent: CallbackAction<SearchIntent>(
          onInvoke: (_) => _selectTab(_searchTab),
        ),
      },
      child: TabSwitcher(
        onStep: _bump,
        child: PopScope(
          // Home is the app's first page: Back never leaves it. Scrolled
          // down, Back goes to the top (focus to the nav bar); then from a
          // library tab back to Home.
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop || (_presence.currentState?.back() ?? false)) return;
            final top = _tab < _tabNodes.length ? _tabNodes[_tab] : null;
            if (scrollToTop(_tab == 0 ? _scroll : _tabScroll, top)) return;
            // On a library tab's own bar (Books, Music): first up to the main
            // nav bar on this tab; from there, Home.
            if (_tab != 0 && top != null && !top.hasPrimaryFocus) {
              return top.requestFocus();
            }
            if (_tab != 0) _selectTab(0);
          },
          child: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                if (_tab == _searchTab)
                  SearchView(
                    jellyfin: _jf,
                    onOpen: _openAny,
                    query: desktopLayout ? _searchText.text : null,
                  )
                else if (library != null && library.collectionType == 'books')
                  BooksView(
                    key: ValueKey(library.id),
                    jellyfin: _jf,
                    library: library,
                    entry: _libraryEntry,
                    scroll: _tabScroll,
                  )
                else if (library != null && library.collectionType == 'music')
                  MusicView(
                    key: ValueKey(library.id),
                    jellyfin: _jf,
                    library: library,
                    entry: _libraryEntry,
                    scroll: _tabScroll,
                  )
                else if (library != null)
                  LibraryView(
                    key: ValueKey(library.id),
                    jellyfin: _jf,
                    library: library,
                    onOpen: _open,
                    onHome: () => _selectTab(0),
                    serverName: _serverName,
                    entry: _libraryEntry,
                    scroll: _tabScroll,
                  )
                else ...[
                  _withScroll(
                    height: 1080 + taller,
                    _Backdrop(jellyfin: _jf, item: hero),
                  ),
                  if (!_loaded)
                    const _HomeSkeleton()
                  else if (hero == null && _rows.isEmpty && !_more)
                    HonuMessage(
                      icon: HonuIcons.film,
                      title: 'Nothing to watch yet',
                      body:
                          'Movies and TV shows added to $_serverName show up '
                          'here. If you run the server, add a library in the '
                          'Jellyfin dashboard.',
                    )
                  else if (_loaded)
                    SingleChildScrollView(
                      controller: _scroll,
                      // Room for the last row to sit clear of the mini player.
                      padding: const EdgeInsets.only(bottom: laneRoom),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // The hero sits outside the scroll view (below), so
                          // moving between its buttons never scrolls the page.
                          // The first row's pictures start at the mini
                          // player's middle line (it sits half over them).
                          SizedBox(height: 951 - 49 + taller),
                          for (final (i, row) in _shownRows.indexed)
                            Padding(
                              padding: EdgeInsets.only(top: i == 0 ? 0 : 44),
                              // Up from the first row goes back to the hero's
                              // Play (not the nav bar, which is nearer once the
                              // hero has scrolled away).
                              child: Actions(
                                actions: {
                                  if (i == 0 && hero != null)
                                    DirectionalFocusIntent:
                                        CallbackAction<DirectionalFocusIntent>(
                                          onInvoke: (d) =>
                                              d.direction ==
                                                  TraversalDirection.up
                                              ? _heroNode.requestFocus()
                                              : FocusManager
                                                    .instance
                                                    .primaryFocus
                                                    ?.focusInDirection(
                                                      d.direction,
                                                    ),
                                        ),
                                },
                                child: FocusSection(
                                  controller: _scroll,
                                  child: _Row(
                                    title: row.$1,
                                    items: row.$2,
                                    wide: row.$3,
                                    watchers: row.$1 == _friendsTitle
                                        ? _watchers
                                        : null,
                                    names: {
                                      for (final f in _social.friends)
                                        f.id: f.name,
                                    },
                                    jellyfin: _jf,
                                    autofocus: hero == null && i == 0,
                                    onSelect: _play,
                                    onOpen: _openAny,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (_loaded && hero != null)
                    _withScroll(
                      height: 860 + taller,
                      // Faded out as it scrolls (never under the nav bar); still
                      // focusable, so up from the first row comes back to it.
                      AnimatedBuilder(
                        animation: _scroll,
                        // It fades as it scrolls up with the page (gone
                        // before it reaches the nav bar), not at the first
                        // touch of a trackpad.
                        builder: (context, child) => Opacity(
                          opacity: _scroll.hasClients
                              ? (1 - (_scroll.offset - 80) / 360).clamp(
                                  0.0,
                                  1.0,
                                )
                              : 1,
                          child: child,
                        ),
                        child: Focus(
                          canRequestFocus: false,
                          skipTraversal: true,
                          onFocusChange: (v) => v ? _scrollTop() : null,
                          // The hero sits above the page: the wheel or a
                          // trackpad over its text still scrolls the page.
                          child: Listener(
                            onPointerSignal: (e) {
                              if (e is! PointerScrollEvent ||
                                  !_scroll.hasClients) {
                                return;
                              }
                              GestureBinding.instance.pointerSignalResolver
                                  .register(
                                    e,
                                    (_) => _scroll.position.pointerScroll(
                                      e.scrollDelta.dy,
                                    ),
                                  );
                            },
                            // A trackpad swipe drags the page as it does
                            // over the rows, gliding on after the fingers
                            // lift (moved by hand, it stopped dead).
                            child: GestureDetector(
                              supportedDevices: ScrollConfiguration.of(context)
                                  .dragDevices,
                              onVerticalDragStart: (d) => _heroDrag = _scroll
                                  .position
                                  .drag(d, () => _heroDrag = null),
                              onVerticalDragUpdate: (d) => _heroDrag?.update(d),
                              onVerticalDragEnd: (d) => _heroDrag?.end(d),
                              onVerticalDragCancel: () => _heroDrag?.cancel(),
                              child: _HeroInfo(
                                item: hero,
                                count: _hero.length,
                                index: _heroIndex % _hero.length,
                                onOpen: () => _open(hero),
                                onBrowse: _browse,
                                dotsNode: _dots,
                                focusNode: _heroNode,
                                logoUrl: hero.logo == null
                                    ? null
                                    : _jf.imageUrl(hero.logo!, maxWidth: 1100),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Exactly where the mini player sits (held by its bottom,
                  // so it stays put on taller screens).
                  Positioned(
                    left:
                        (MediaQuery.sizeOf(context).width - podSize.width) / 2,
                    bottom: 54,
                    child: UpdatePod(
                      music: HonuServices.maybeOf(context)?.music,
                    ),
                  ),
                ],
                // Fade under the nav bar so rows scrolling up don't clash with
                // it. Not over Home's hero: the art runs to the top edge.
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 180,
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _scroll,
                      builder: (context, child) => AnimatedOpacity(
                        opacity:
                            _tab != 0 ||
                                (_scroll.hasClients && _scroll.offset > 120)
                            ? 1
                            : 0,
                        duration: const Duration(milliseconds: 200),
                        child: child,
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [c.ground, c.ground.withValues(alpha: 0)],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 96,
                  top: 54,
                  child: Actions(
                    actions: {
                      DirectionalFocusIntent:
                          CallbackAction<DirectionalFocusIntent>(
                            onInvoke: (i) =>
                                // Right from Search: on to the avatars, Home
                                // behind them.
                                i.direction == TraversalDirection.right &&
                                    _searchTab < _tabNodes.length &&
                                    _tabNodes[_searchTab].hasPrimaryFocus &&
                                    (_presence.currentState?.order.isNotEmpty ??
                                        false)
                                ? _toAvatars()
                                // Left from Home goes round to your avatar.
                                : i.direction == TraversalDirection.left &&
                                      _tabNodes[0].hasPrimaryFocus &&
                                      (_presence
                                              .currentState
                                              ?.order
                                              .isNotEmpty ??
                                          false)
                                ? _presence.currentState!.order.last
                                      .requestFocus()
                                : i.direction == TraversalDirection.down &&
                                      // Still on screen (a node keeps its old
                                      // context after its tab is gone).
                                      (_libraryEntry.context?.mounted ?? false)
                                ? _libraryEntry.requestFocus()
                                : FocusManager.instance.primaryFocus
                                      ?.focusInDirection(i.direction),
                          ),
                    },
                    // A narrow window: a friend's pod opens over the nav. Until
                    // the server's libraries are known, its shape alone
                    // ([_HomeSkeleton]): tabs would jump in one by one.
                    child: _Away(
                      away: _navAway || (!_loaded && _tab == 0),
                      child: HonuNavBar(
                        tabs: tabs,
                        selected: _tab,
                        onSelect: _selectTab,
                        tabNodes: _tabNodes,
                        onSearch: () => _selectTab(_searchTab),
                        extra: canDownload
                            ? _DownloadsTab(jellyfin: _jf, node: _downloadsNode)
                            : null,
                        // Its focus node is the search tab's: "/" and the
                        // bumpers reach it like the TV's search button.
                        searchField: desktopLayout
                            ? HonuSearchField(
                                controller: _searchText,
                                focusNode: _tabNodes[tabs.length],
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
                // Placed on the whole canvas: its avatars move into the pod.
                Positioned.fill(
                  child: Actions(
                    actions: {
                      DirectionalFocusIntent:
                          CallbackAction<DirectionalFocusIntent>(
                            onInvoke: (i) =>
                                // Right from your avatar goes round to Home.
                                i.direction == TraversalDirection.right &&
                                    (_presence
                                            .currentState
                                            ?.order
                                            .last
                                            .hasPrimaryFocus ??
                                        false)
                                ? _toHomeTab()
                                : FocusManager.instance.primaryFocus
                                      ?.focusInDirection(i.direction),
                          ),
                    },
                    // Its places are on the 1920 canvas: in a narrower
                    // window, from the right edge.
                    child: OverflowBox(
                      alignment: Alignment.topRight,
                      minWidth: designWidth,
                      maxWidth: designWidth,
                      child: Presence(
                        key: _presence,
                        social: _social,
                        onSettings: _openSettings,
                        onPodChanged: (open) => setState(() => _podOpen = open),
                        onProfile: (id) => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => profilePage(_social, id),
                          ),
                        ),
                        onOpen: (id) async {
                          try {
                            final item = await _jf.item(id);
                            if (mounted) await _openAny(item);
                          } on JellyfinException {
                            // Gone or not yours to see: nothing to open.
                          }
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [child] faded out, and out of reach, while [away].
class _Away extends StatelessWidget {
  const _Away({required this.away, required this.child});
  final bool away;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: away,
    child: ExcludeFocus(
      excluding: away,
      child: AnimatedOpacity(
        opacity: away ? 0 : 1,
        duration: const Duration(milliseconds: 150),
        child: child,
      ),
    ),
  );
}

/// The nav's way to Downloads, once something's saved here: a tab like the
/// others, with the ring of what's on its way before the word.
class _DownloadsTab extends StatelessWidget {
  const _DownloadsTab({required this.jellyfin, required this.node});
  final Jellyfin jellyfin;
  final FocusNode node;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: downloads,
    builder: (context, _) {
      final all = downloads.all;
      if (all.isEmpty) return const SizedBox.shrink();
      final coming = all.where((d) => !d.done).toList();
      return HonuNavTab(
        label: 'Downloads',
        semanticLabel: coming.isEmpty
            ? null
            : 'Downloads, ${coming.length} on the way',
        node: node,
        onSelect: () => openDownloads(context, jellyfin),
        mark: coming.isEmpty
            ? null
            : (ink) => SizedBox.square(
                dimension: 22,
                child: DownloadMark(
                  progress: coming.map((d) => d.progress ?? 0).reduce(math.max),
                  color: ink,
                  arrow: true,
                ),
              ),
      );
    },
  );
}

/// Figma 18d: Home's shape in placeholders while it loads.
class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget bar(double w, double h, {double radius = 999}) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: c.surfaceGlass,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
    // Placed as in Figma; the tile row runs off the edges like the real one.
    Widget at(double x, double y, double w, double h, {double radius = 999}) =>
        Positioned(
          left: x,
          top: y,
          child: bar(w, h, radius: radius),
        );
    return Stack(
      children: [
        at(96, 54, 560, 82), // the nav bar
        at(96, 530, 260, 16),
        at(96, 568, 620, 90, radius: 20),
        at(96, 680, 420, 16),
        at(96, 718, 760, 22),
        at(96, 760, 560, 22),
        at(96, 906, 240, 14),
        for (var i = 0; i < 5; i++)
          at(96 + i * 388.0, 951, 368, 207, radius: 0),
      ],
    );
  }
}

/// "2024 · 1h 48m · Documentary · ★ 8.2"
List<String> itemMeta(MediaItem item) {
  final runtime = item.runtime;
  return [
    if (item.year != null) '${item.year}',
    if (runtime > Duration.zero) shortLength(runtime),
    if (item.genres.isNotEmpty) item.genres.first,
    if (item.rating != null) '★ ${item.rating!.toStringAsFixed(1)}',
  ];
}

/// Full-bleed art fading into the ground at the left and bottom.
class _Backdrop extends StatefulWidget {
  const _Backdrop({required this.jellyfin, required this.item});
  final Jellyfin jellyfin;
  final MediaItem? item;

  @override
  State<_Backdrop> createState() => _BackdropState();
}

class _BackdropState extends State<_Backdrop>
    with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  ImageInfo? _current;
  ImageInfo? _previous;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_Backdrop old) {
    super.didUpdateWidget(old);
    if (old.item?.backdrop != widget.item?.backdrop) _load();
  }

  void _load() {
    if (_listener != null) _stream?.removeListener(_listener!);
    final art = widget.item?.backdrop;
    if (art == null) return;
    final url = widget.jellyfin.fullImageUrl(art); // full quality
    final image = serverImage(url, widget.jellyfin.headers);
    _stream = image.resolve(ImageConfiguration.empty);
    // An already-loaded (preloaded) picture reports straight away, while
    // this widget is updating: apply it just after.
    _listener = ImageStreamListener(
      (info, _) => scheduleMicrotask(() {
        if (!mounted) return info.dispose();
        setState(() {
          _previous?.dispose();
          _previous = _current;
          _current = info;
        });
        PictureMeanwhile.seen(url, image);
        _fade.forward(from: 0);
      }),
      onError: (_, _) {},
    );
    _stream!.addListener(_listener!);
  }

  @override
  void dispose() {
    if (_listener != null) _stream?.removeListener(_listener!);
    _current?.dispose();
    _previous?.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Stack(
      fit: StackFit.expand,
      children: [
        // The phone layout's copy, until this one's here and faded in.
        if (widget.item?.backdrop case final art? when _previous == null)
          PictureMeanwhile(
            url: widget.jellyfin.fullImageUrl(art),
            image: serverImage(
              widget.jellyfin.fullImageUrl(art),
              widget.jellyfin.headers,
            ),
            otherwise: const SizedBox.expand(),
          ),
        CustomPaint(
          painter: _ArtPainter(
            _current?.image,
            _previous?.image,
            _fade,
            c.ground,
          ),
        ),
      ],
    );
  }
}

/// Paints [image] cover-fitted (fading in) over [previous], then
/// [paintHeroShade] in the [ground] colour.
class _ArtPainter extends CustomPainter {
  _ArtPainter(this.image, this.previous, this.fade, this.ground)
    : super(repaint: fade);
  final ui.Image? image;
  final ui.Image? previous;
  final Animation<double> fade;
  final Color ground;

  void _cover(Canvas canvas, Size size, ui.Image img, double opacity) {
    final s = math.max(size.width / img.width, size.height / img.height);
    final matrix = Matrix4.identity()
      ..translateByDouble(
        (size.width - img.width * s) / 2,
        (size.height - img.height * s) / 2,
        0,
        1,
      )
      ..scaleByDouble(s, s, 1, 1);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, opacity)
        ..shader = ImageShader(
          img,
          TileMode.clamp,
          TileMode.clamp,
          matrix.storage,
          filterQuality: FilterQuality.medium,
        ),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (previous != null) _cover(canvas, size, previous!, 1);
    if (image != null) _cover(canvas, size, image!, fade.value);
    paintHeroShade(canvas, size, ground);
  }

  @override
  bool shouldRepaint(_ArtPainter old) =>
      old.image != image || old.previous != previous || old.ground != ground;
}

/// The hero's shade over its art: a soft patch behind the logo and text, and
/// a fade at the bottom into the rows.
@visibleForTesting
void paintHeroShade(Canvas canvas, Size size, Color ground) {
  // Only as tall and wide as the text needs, feathered on every side, so the
  // art above and beside it stays clear and no straight edge shows. The text
  // on it passes 4.5:1 over a white picture. Placed from the bottom, as the
  // text is; it runs on down behind the first row's heading.
  const feather = 120.0;
  canvas
    ..save()
    ..clipRect(Offset.zero & size)
    ..drawRect(
      Rect.fromLTRB(
        -3 * feather,
        size.height - 720,
        1060,
        size.height + 3 * feather,
      ),
      Paint()
        ..color = ground.withValues(alpha: .82)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, feather),
    )
    ..restore();
  // Starts low: the art runs on behind the top of the first row (depth),
  // turning solid only at the very bottom. The last 28 px are solid and
  // run 6 px past the edge: on the box a gradient's end left a seam of
  // art showing there.
  const solid = 28.0, bleed = 6.0;
  canvas.drawRect(
    Rect.fromLTRB(0, size.height - solid, size.width, size.height + bleed),
    Paint()..color = ground,
  );
  // Drawn as bands of two-colour gradients: on the box's GPU (Skia GL, Mesa)
  // gradients with more than two stops came out squashed into a strip at
  // their start, so the art showed through.
  const alphas = [1.0, .85, .5, .2, 0.0], stops = [0, .06, .14, .24, .36];
  final foot = size.height - solid + 1;
  for (var i = 0; i + 1 < stops.length; i++) {
    final from = foot * (1 - stops[i]), to = foot * (1 - stops[i + 1]);
    canvas.drawRect(
      Rect.fromLTRB(0, to, size.width, from),
      Paint()
        // Bands meet exactly; no edge blending, so no seams between them.
        ..isAntiAlias = false
        ..shader = ui.Gradient.linear(Offset(0, from), Offset(0, to), [
          ground.withValues(alpha: alphas[i]),
          ground.withValues(alpha: alphas[i + 1]),
        ]),
    );
  }
}

class _HeroInfo extends StatelessWidget {
  const _HeroInfo({
    required this.item,
    required this.count,
    required this.index,
    required this.onOpen,
    required this.onBrowse,
    required this.dotsNode,
    required this.focusNode,
    this.logoUrl,
  });

  final MediaItem item;
  final int count;
  final int index;

  /// Its details page: the logo, the text or the art, clicked or selected.
  final VoidCallback onOpen;
  final ValueChanged<int> onBrowse;
  final FocusNode dotsNode;
  final FocusNode focusNode;

  /// The title's logo artwork, when the server has one.
  final String? logoUrl;

  /// The description shows this many lines.
  static const _lines = 4;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final meta = itemMeta(item);
    // Anchored at the bottom: the dots at the foot, as in Figma. The text
    // column is 760 wide; only the title may run wider.
    return Align(
      alignment: Alignment.bottomLeft,
      child: Container(
        width: 96 + _HeroTitle.maxWidth,
        padding: const EdgeInsets.only(left: 96, bottom: 38),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Down goes to the dots (when there are several), not past
            // them to the rows.
            Actions(
              actions: {
                DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
                  onInvoke: (i) =>
                      i.direction == TraversalDirection.down && count > 1
                      ? dotsNode.requestFocus()
                      : FocusManager.instance.primaryFocus?.focusInDirection(
                          i.direction,
                        ),
                ),
              },
              child: HonuFocusable(
                autofocus: true,
                focusNode: focusNode,
                semanticLabel: '${item.title}, details',
                onSelect: onOpen,
                // Lit: its text at full strength.
                builder: (context, lit) => Stack(
                  children: [
                    // Cross-fades with the art (same 600 ms) when the
                    // hero moves on.
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 600),
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.bottomLeft,
                        children: [...previous, ?current],
                      ),
                      child: Column(
                        key: ValueKey(item.id),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _HeroTitle(item.title, logo: logoUrl),
                          const SizedBox(height: 16),
                          Text(
                            HonuText.label(meta.join(' · ')),
                            style: HonuText.labelStyle.copyWith(
                              // At rest 80%, still 4.5:1 over a white picture.
                              color: lit ? c.textPrimary : c.textOnPlastic,
                            ),
                          ),
                          const SizedBox(height: 16),
                          // At least four lines tall, so the dots don't move
                          // with a shorter description; never a fixed height,
                          // which cut the last line in half when the system
                          // text size is above 100%.
                          ConstrainedBox(
                            constraints: BoxConstraints.tightFor(width: 760)
                                .copyWith(
                                  minHeight:
                                      MediaQuery.textScalerOf(context)
                                          .scale(26) *
                                      1.45 *
                                      _lines,
                                ),
                            child: Text(
                              item.overview ?? '',
                              maxLines: _lines,
                              overflow: TextOverflow.ellipsis,
                              style: HonuText.body.copyWith(
                                color: lit ? c.textPrimary : c.textOnPlastic,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 32),
            if (count > 1)
              // Pulled left by its padding so the dots line up with the
              // text.
              Transform.translate(
                offset: const Offset(-14, 0),
                child: _Dots(
                  count: count,
                  index: index,
                  onBrowse: onBrowse,
                  focusNode: dotsNode,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One line, always, so the label above and buttons below never move.
/// Long titles step down from 104 to 64 px; past that they end in "…".
/// Allowed wider than the text column (1100 px): the right side is art.
class _HeroTitle extends StatelessWidget {
  const _HeroTitle(this.title, {this.logo});
  final String title;

  /// Logo artwork shown instead of the text, like other TV apps do; long
  /// titles then never need shrinking or "…". Text is the fallback.
  final String? logo;

  static const maxWidth = 1100.0;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    double lineHeight(TextStyle style) {
      final p = TextPainter(
        text: TextSpan(text: 'Hg', style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final h = p.height;
      p.dispose();
      return h;
    }

    var style = HonuText.display.copyWith(color: context.colors.textPrimary);
    // A full 104 px line, descenders included, whatever size is used, so
    // nothing shifts and "g" or "p" are never clipped.
    final boxHeight = lineHeight(style);
    for (var size = 104.0; size >= 64; size -= 8) {
      style = style.copyWith(fontSize: size);
      final painter = TextPainter(
        text: TextSpan(text: title, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final fits = painter.width <= maxWidth;
      painter.dispose();
      if (fits) break;
    }
    final text = Text(
      title,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    return SizedBox(
      width: maxWidth,
      height: boxHeight,
      child: Align(
        alignment: Alignment.bottomLeft,
        child: logo == null
            ? text
            : Semantics(
                label: title,
                // Logos are wide: at most 760 wide, never taller than a
                // line of title text, sitting where the text would.
                child: HonuLogo(
                  url: logo!,
                  width: 760,
                  height: boxHeight,
                  fallback: text,
                ),
              ),
      ),
    );
  }
}

/// Which suggestion is showing. Focusable: left and right (or select)
/// browse the suggestions; up and down move focus as usual.
class _Dots extends StatelessWidget {
  const _Dots({
    required this.count,
    required this.index,
    required this.onBrowse,
    required this.focusNode,
  });

  final int count;
  final int index;
  final ValueChanged<int> onBrowse;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Actions(
      actions: {
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (i) => switch (i.direction) {
            TraversalDirection.left => onBrowse(-1),
            TraversalDirection.right => onBrowse(1),
            _ => FocusManager.instance.primaryFocus?.focusInDirection(
              i.direction,
            ),
          },
        ),
      },
      child: HonuFocusable(
        focusNode: focusNode,
        semanticLabel: 'Suggestion ${index + 1} of $count',
        onSelect: () => onBrowse(1),
        builder: (context, focused) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          foregroundDecoration: focusRing(context, focused),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              for (var i = 0; i < count; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: i == index ? 40 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: i == index ? c.textPrimary : c.textTertiary,
                    borderRadius: BorderRadius.circular(HonuRadius.pill),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    required this.items,
    required this.wide,
    required this.jellyfin,
    required this.onSelect,
    required this.onOpen,
    this.autofocus = false,
    this.watchers,
    this.names = const {},
  });

  /// Friends are watching: who (user ids) watched each item, shown
  /// with their [names] under its poster.
  final Map<String, List<String>>? watchers;
  final Map<String, String> names;

  final String title;
  final List<MediaItem> items;
  final bool wide;
  final Jellyfin jellyfin;

  /// Wide tiles (Continue watching, Next up) play; posters open details.
  final ValueChanged<MediaItem> onSelect;
  final ValueChanged<MediaItem> onOpen;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget art(MediaItem item, (String, String, String)? image, int width) =>
        image == null
        ? ColoredBox(color: c.surfaceGlass)
        : HonuImage(
            url: jellyfin.imageUrl(image, maxWidth: width),
            headers: jellyfin.headers,
            width: width,
            blurHash: item.blurHash(image),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 20,
      children: [
        RowLabel(title),
        TileRow(
          children: [
            for (final (i, item) in items.indexed)
              if (item.isAlbum)
                // As in search: no CD sliding out, no widening.
                AlbumMenu(
                  jellyfin: jellyfin,
                  album: item,
                  child: HonuAlbum(
                    width: 200,
                    slideDisc: false,
                    widen: false,
                    title: item.name,
                    subtitle: item.artist,
                    art: art(item, item.cover, 400),
                    onSelect: () => onOpen(item),
                  ),
                )
              else if (item.isBook)
                HonuPoster(
                  width: 200,
                  title: item.title,
                  subtitle: item.author,
                  art: art(item, item.cover, 400),
                  onSelect: () => onOpen(item),
                )
              else
                ItemMenu(
                  jellyfin: jellyfin,
                  item: item,
                  onOpen: onOpen,
                  people: [
                    for (final id in watchers?[item.id] ?? const <String>[])
                      (id: id, name: names[id] ?? 'Friend'),
                  ],
                  onProfile: (id) => openProfile(context, jellyfin, id),
                  child: wide
                      ? HonuWideTile(
                          width: 368,
                          title: item.title,
                          subtitle:
                              item.episodeLine ??
                              (item.year == null ? null : '${item.year}'),
                          progress: item.progress,
                          art: art(item, item.wideImage, 736),
                          autofocus: autofocus && i == 0,
                          onSelect: () => onSelect(item),
                        )
                      : HonuPoster(
                          width: 200,
                          title: item.title,
                          subtitle: item.year == null ? null : '${item.year}',
                          under: switch (watchers?[item.id]) {
                            final ids? when ids.isNotEmpty => WatchedBy(
                              people: [
                                for (final id in ids)
                                  (
                                    name: names[id] ?? 'Friend',
                                    url: jellyfin.userImageUrl(
                                      id,
                                      maxWidth: 240,
                                    ),
                                  ),
                              ],
                              headers: jellyfin.headers,
                              diameter: 32,
                              style: HonuText.bodySmall.copyWith(
                                fontSize: 18,
                                color: c.textSecondary,
                              ),
                              onOpen: (k) => openProfile(
                                context,
                                jellyfin,
                                ids.elementAt(k),
                              ),
                            ),
                            _ => null,
                          },
                          art: art(item, item.poster, 400),
                          autofocus: autofocus && i == 0,
                          onSelect: () => onOpen(item),
                        ),
                ),
          ],
        ),
      ],
    );
  }
}
