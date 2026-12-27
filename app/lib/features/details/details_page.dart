// Movie and series details (Figma 07, 07b, 08, 08b, 08c): art on the left
// half, the facts on the right and the pod (Play, favourite) at the bottom
// right. Further down: Episodes (series), Cast and More like this; moving
// into a section scrolls it under the back button.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show GestureBinding, PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart' show KeyRepeatEvent;
import 'package:material_ui/material_ui.dart';

import '../../core/downloads.dart';
import '../downloads/download_parts.dart';
import '../open_page.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/updates.dart' show storeBuild;
import '../../ui/plastic.dart';
import '../../ui/blurhash.dart';
import '../../ui/back_to_top.dart';
import '../../ui/controls.dart';
import '../../ui/fitted_title.dart';
import '../../ui/focus_section.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/logo.dart';
import '../../ui/long_text.dart';
import '../../ui/marquee.dart';
import '../../ui/media.dart';
import '../../ui/motion.dart';
import '../../ui/nav.dart';
import '../../ui/pod.dart';
import '../../ui/pod_lane.dart';
import '../../ui/pod_menu.dart';
import '../../ui/theme.dart';
import '../../ui/tile_row.dart';
import '../../ui/tokens.dart';
import '../onboarding/services.dart';
import '../../core/input/gamepad_input.dart';
import '../music/cover_tint.dart';
import '../playback/item_menu.dart';
import '../playback/play.dart';
import '../player/player_page.dart';
import '../player/trailer_page.dart';
import '../social/reviews.dart';
import '../social/social.dart';
import '../../ui/reload_on_save.dart';
import '../../ui/sheet.dart';
import 'details_settings.dart';
import 'person_page.dart';

part 'details_sections.dart';
part 'details_top.dart';

class DetailsPage extends StatefulWidget {
  const DetailsPage({super.key, required this.jellyfin, required this.item});

  final Jellyfin jellyfin;

  /// What the opener already has; the full item loads on top of it.
  final MediaItem item;

  @override
  State<DetailsPage> createState() => _DetailsPageState();
}

class _DetailsPageState extends State<DetailsPage>
    with SingleTickerProviderStateMixin, ReloadOnSave, DetailsSettings {
  @override
  void reloadSaved() => _load();
  @override
  VoidCallback get reloadWatched => _load;

  @override
  Jellyfin get settingsServer => _jf;
  @override
  MediaItem get settingsItem => _item;
  @override
  void settingsReload() => _load();

  bool _overArt = false; // the back button shows (desktop)

  /// Where a section's box lands when focused: its label (56 px down) then
  /// sits at y 180, and the first screen is fully behind the header band.
  static const _sectionTop = 124.0;

  Jellyfin get _jf => widget.jellyfin;
  final _scroll = ScrollController();
  final _nextTile = FocusNode(); // the next episode's tile, if shown
  final _firstTile = FocusNode(); // the first episode's tile otherwise
  final _playNode = FocusNode(); // the pod's Play, top of the page
  final _overviewNode = FocusNode(); // the description, when it scrolls
  final _episodesSection = GlobalKey<FocusSectionState>();
  final _topSection = GlobalKey<FocusSectionState>();
  final _filmsSection = GlobalKey<FocusSectionState>();
  final _friendsSection = GlobalKey<FocusSectionState>();
  final _castSection = GlobalKey<FocusSectionState>();
  final _similarSection = GlobalKey<FocusSectionState>();

  /// Space after the last section, so that it (or Cast and More like this
  /// together) can scroll up to the top cleanly: without it a short page
  /// stopped early, the pod's section still showing above.
  double _tail = 0;

  void _measureTail() {
    if (!mounted || !_scroll.hasClients) return;
    double height(GlobalKey<FocusSectionState> k) =>
        k.currentContext?.size?.height ?? 0;
    // The last screen: Cast and More like this when there; else the last
    // section there is.
    final cast = height(_castSection), similar = height(_similarSection);
    final below = [
      _episodesSection,
      _filmsSection,
      _friendsSection,
    ].map(height).fold(cast + similar, (a, b) => a + b);
    final last = cast + similar > 0
        ? cast + similar
        : [
            _friendsSection,
            _filmsSection,
            _episodesSection,
          ].map(height).firstWhere((h) => h > 0, orElse: () => 0);
    if (last <= 0) return;
    final view = _scroll.position.viewportDimension;
    // Also enough for the second screen to fill the window, the first one
    // wholly scrolled away (a short page used to stop with it peeking).
    // And always enough that the page can scroll the art wholly away, so
    // the glide to the second screen never stops short (a film with no
    // reviews was a little too short and stopped with half its art).
    final fullyAway = desktopLayout
        ? splitHeight(context) - (_scroll.position.maxScrollExtent - _tail)
        : 0.0;
    final tail = [
      view - _sectionTop - last - 48,
      view - _sectionTop - below - 48,
      fullyAway,
    ].reduce(math.max).clamp(0.0, double.infinity);
    if ((tail - _tail).abs() > 1) setState(() => _tail = tail);
  }

  /// Two screens: the first (art, text, pod) and the rest below it. A
  /// scroll (wheel, trackpad) that starts between them glides on to the one
  /// it heads for; below the first, the page scrolls freely.
  bool _glide(ScrollNotification n) {
    // Where a trackpad drag began: on desktop, one that comes up from the
    // second screen stops at its top; only a new one goes on up.
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _dragFrom = n.metrics.pixels;
    }
    if (n is! ScrollUpdateNotification) return false;
    final p = _scroll.position;
    final heading = p.userScrollDirection;
    final second = splitHeight(context);
    // Only the user's own scrolling (not a glide or a focus move), and only
    // between the two screens, when there is a second one.
    if (heading == ScrollDirection.idle ||
        p.pixels <= 0 ||
        p.pixels >= second ||
        p.maxScrollExtent < second) {
      return false;
    }
    final up = heading == ScrollDirection.forward;
    final to = !up || (desktopLayout && _dragFrom > second + 1) ? second : 0.0;
    // After this scroll step settles (it would cancel a glide begun now).
    Future.microtask(() => _glideTo(to));
    return false;
  }

  double _dragFrom = 0;

  /// The arrow key now is held (repeating): see the Down handler.
  bool _keyRepeat = false;

  /// A glide under way: on desktop, wheel notches during it are swallowed,
  /// so each one doesn't restart it (that made it crawl).
  bool _gliding = false;

  /// Desktop glides step the scroll themselves (jumpTo per frame): an
  /// animateTo blocks pointers to the page, so the wheel went to the scroll
  /// view and broke the glide.
  late final _snap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  void _glideTo(double to) {
    if (!mounted || !_scroll.hasClients || _gliding) return;
    if (!desktopLayout) {
      _scroll.animateTo(
        to,
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeInOutCubic,
      );
      return;
    }
    _gliding = true;
    final from = _scroll.offset;
    void step() {
      if (!_scroll.hasClients) return;
      final t = Curves.easeOutCubic.transform(_snap.value);
      _scroll.jumpTo(from + (to - from) * t);
    }

    _snap
      ..addListener(step)
      ..forward(from: 0).whenCompleteOrCancel(() {
        _snap.removeListener(step);
        _gliding = false;
      });
  }

  /// Desktop wheel between the two screens: one notch glides the whole way,
  /// and notches during a glide are swallowed.
  void _wheel(PointerSignalEvent e) {
    if (!desktopLayout || e is! PointerScrollEvent || !_scroll.hasClients) {
      return;
    }
    final p = _scroll.position, dy = e.scrollDelta.dy;
    final second = splitHeight(context);
    if (dy == 0 || p.maxScrollExtent < second) return;
    // A pause in the wheel: a new scroll, not the same one still going.
    final fresh = e.timeStamp - _lastWheel > const Duration(milliseconds: 300);
    _lastWheel = e.timeStamp;
    final up = dy < 0, atSecond = (p.pixels - second).abs() <= 1;
    final double? to = _gliding
        ? null
        : !up && p.pixels < second - 1
        ? second
        // Coming up from the second screen: stop at its top first...
        : up && p.pixels > second + 1 && p.pixels + dy < second
        ? second
        // ...and only a new scroll from there goes on up.
        : up && atSecond
        ? (fresh ? 0 : null)
        : up && p.pixels > 0 && p.pixels < second - 1
        ? 0
        : -1;
    if (to == -1) return; // below the first screen: scroll freely
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      if (to != null) _glideTo(to);
    });
  }

  Duration _lastWheel = Duration.zero;

  /// The page's sections, top to bottom: Up and Down go one to the next.
  late final _sections = [
    _topSection,
    _friendsSection,
    _episodesSection,
    _filmsSection,
    _castSection,
    _similarSection,
  ];

  final _settingsNode = FocusNode();
  final _versionNode = FocusNode();
  late MediaItem _item = widget.item;
  MediaItem? _next; // series: the episode Play starts
  List<MediaItem> _similar = [];
  List<MediaItem> _films = []; // a collection's films
  List<MediaItem> _seasons = [];
  String? _seasonId;
  List<MediaItem> _episodes = [];

  /// The season [_episodes] are from: while another loads, its tiles stay
  /// (one may have the focus) but don't play.
  String? _episodesOf;

  /// Episodes chosen to download, as on the phone; null: not choosing.
  Picks? _picks;

  /// Starts choosing: down to the episodes.
  Future<void> _pick() async {
    if (_seasons.isEmpty) await _load();
    if (!mounted) return;
    if (_seasons.isEmpty) return couldNotDownload(context);
    setState(() => _picks = {});
    _toEpisodes();
  }

  /// Done choosing, or not after all.
  void _picked() {
    setState(() => _picks = null);
    _toEpisodes();
  }

  void _toEpisodes() => WidgetsBinding.instance.addPostFrameCallback(
    (_) => _episodesSection.currentState?.focusIn(),
  );

  /// Friends' reviews (Honu Social); null: none to show (no plugin, or
  /// not a film or show).
  Reviews? _reviews;

  /// The details and reviews are in: until then the text column waits (it
  /// would show the opener's text, then jump as the next film, friends'
  /// line and a shorter description arrive).
  bool _loaded = false, _reviewsTried = false;

  @override
  void initState() {
    super.initState();
    _load();
    _loadReviews();
    // Friends' line: worth a short wait (no jump when it arrives), not more.
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (mounted && !_reviewsTried) setState(() => _reviewsTried = true);
    });
    askSettingsRights();
  }

  double? _split; // the first screen's height, to notice a resize

  /// The window changed size below the first screen, which grew or shrank
  /// above: stay with the same sections.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final was = _split, now = _split = splitHeight(context);
    if (was == null || was == now || !_scroll.hasClients) return;
    // Long enough to scroll there; measured again once it's laid out.
    _tail = math.max(0, _tail + now - was);
    if (_scroll.offset < was - 1) return;
    final to = _scroll.offset + now - was;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final p = _scroll.position;
      // A jump: the music's disc follows the page's scrolling.
      p.jumpTo(to.clamp(0, p.maxScrollExtent));
    });
  }

  Future<void> _loadReviews() async {
    try {
      // Reviews are for films and shows, not single episodes.
      if (_item.isCollection || _item.isEpisode) return;
      if (storeBuild) await Social.current?.ready;
      if (Social.current?.tooOld ?? false) return;
      final r = await _jf.socialReviews(_item.id);
      if (mounted) setState(() => _reviews = r);
    } on JellyfinException {
      // No Honu Social on this server: no Friends section.
    } finally {
      if (mounted && !_reviewsTried) setState(() => _reviewsTried = true);
    }
  }

  @override
  void dispose() {
    _snap.dispose();
    _scroll.dispose();
    _nextTile.dispose();
    _firstTile.dispose();
    _playNode.dispose();
    _versionNode.dispose();
    _overviewNode.dispose();
    _settingsNode.dispose();
    super.dispose();
  }

  /// The item first: its text and the pod show as soon as it's in. A
  /// show's seasons and episodes, then More like this (the server's
  /// slowest ask, asked at once), follow.
  /// A poster changed here: its own colour (see [repainted]).
  Color? _repaint;
  Color? get _tint => _repaint ?? blurHashColour(_item.artBlurHash);

  Future<void> _load() async {
    final id = widget.item.id;
    final similar = _jf.similar(id);
    similar.ignore(); // awaited below; an early failure isn't unhandled
    // A show's seasons come after its first page (its Play, the next
    // episode, comes with it).
    final seasons = widget.item.isSeries ? _jf.seasons(id) : null;
    seasons?.ignore();
    try {
      final item = await _jf.item(id);
      if (item.isCollection) {
        _films = await _jf.collectionItems(id);
        _next = nextInCollection(_films);
      }
      if (item.isSeries) _next = await nextEpisodeOf(_jf, id);
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _item = item;
      });
      repaintedTint(_jf, item).then((tint) {
        if (tint != null && mounted) setState(() => _repaint = tint);
      });
      if (item.isSeries) {
        final all = await (seasons ?? _jf.seasons(id));
        if (!mounted) return;
        setState(() {
          _seasons = all;
          // Open on the season of the next episode.
          _seasonId ??=
              all
                  .where((s) => s.indexNumber == _next?.parentIndexNumber)
                  .firstOrNull
                  ?.id ??
              all.firstOrNull?.id;
        });
      }
      if (item.isSeries && _seasonId != null) {
        final season = _seasonId!;
        final episodes = await _jf.episodes(id, season);
        if (mounted && _seasonId == season) {
          setState(() {
            _episodes = episodes;
            _episodesOf = season;
          });
        }
      }
      // A collection lists its own films instead; an episode has none.
      if (item.isCollection || item.isEpisode) return;
      final more = await similar;
      if (mounted) setState(() => _similar = more);
    } on Object {
      // Keep what the opener gave us; the page still plays.
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _pickSeason(String id) async {
    setState(() => _seasonId = id);
    List<MediaItem>? episodes;
    try {
      episodes = await _jf.episodes(_item.id, id);
    } on JellyfinException {
      // Back to the season whose episodes still show.
    }
    if (!mounted || _seasonId != id) return;
    setState(() {
      if (episodes != null) {
        _episodes = episodes;
        _episodesOf = id;
      } else {
        _seasonId = _episodesOf ?? id;
      }
    });
  }

  /// Bumpers in Episodes: previous or next season. Focus moves to the first
  /// episode first (that tile stays when the list changes; the one you were
  /// on may not exist in a shorter season).
  void _stepSeason(int step) {
    final i = _seasons.indexWhere((s) => s.id == _seasonId) + step;
    if (i < 0 || i >= _seasons.length) return;
    _firstTile.requestFocus();
    _pickSeason(_seasons[i].id);
    _episodesSection.currentState?.reveal(); // season tabs back in view
  }

  Future<void> _play(MediaItem item) async {
    if (menuLevel != null) openMenu(null);
    final id = sourceId;
    await playItem(
      context,
      _jf,
      item,
      tracks: id == null
          ? null
          : (id: id, audio: audioTrack, subtitle: subtitleTrack ?? -1),
      version: versionId,
    );
  }

  /// What Play starts: the film, or a series' or collection's next one.
  @override
  MediaItem? get playTarget =>
      _item.isSeries || _item.isCollection ? _next : _item;

  @override
  void openMenu(DetailsLevel? menu) {
    if (menu != null) menuWas = menu;
    setState(() {
      menuFrom = menu == DetailsLevel.root && menuLevel != DetailsLevel.root
          ? menuLevel
          : null;
      menuLevel = menu;
    });
    // The mini player's disc on the pod hides under the open panel.
    final route = ModalRoute.of(context);
    if (route != null) {
      HonuServices.maybeOf(context)?.lane?.set(
        route,
        menu == null ? LaneMode.nested : LaneMode.hidden,
        _scroll,
      );
    }
    if (menu == null) {
      // Back to the button that opened it: Settings, or the version line.
      final back = menuWas == DetailsLevel.version
          ? _versionNode
          : _settingsNode;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) back.requestFocus();
      });
    }
  }

  /// Its own trailer file in the normal player; else the web trailer
  /// through yt-dlp.
  Future<void> _trailer() async {
    final item = _item;
    if (item.hasLocalTrailer) {
      try {
        final own = await _jf.localTrailers(item.id);
        if (own.isNotEmpty && mounted) {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PlayerPage(jellyfin: _jf, item: own.first),
            ),
          );
          return;
        }
      } on JellyfinException {
        // Fall back to the web trailer.
      }
    }
    final url = item.remoteTrailer;
    if (url == null || !mounted) return;
    if (storeBuild) return openTrailerLink(context, url);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TrailerPage(title: item.title, url: url, tint: _tint),
      ),
    );
  }

  Future<void> _toggleFavorite() async {
    final on = !_item.isFavorite;
    setState(() => _item.setUserData(favorite: on));
    try {
      await _jf.setFavorite(_item.id, on);
    } on JellyfinException {
      _item.setUserData(favorite: !on);
      if (mounted) setState(() {});
      return;
    }
    // The page that opened this one (a library grid) holds the same item:
    // its menu says the same now. Home's rows follow too.
    widget.item.setUserData(favorite: on);
    userDataChanged.value++; // this page too
  }

  // Replaces this page, so Back from a "More like this" chain returns to
  // where details was first opened (Home), not through every title.
  void _open(MediaItem item) => Navigator.of(context)
      .pushReplacement(MaterialPageRoute(builder: (_) => itemPage(_jf, item)));

  // The page's ground in the art's colour (dark, so text keeps its
  // contrast): the background, the band under the back button, the fades.
  @override
  Widget build(BuildContext context) => ArtGround(tint: _tint, builder: _page);

  Widget _page(BuildContext context) {
    final c = context.colors;
    final item = _item;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureTail());
    return PodPage(
      lane: HonuServices.maybeOf(context)?.lane,
      // The music disc rides on the pod, scrolling away with it (hidden
      // under the settings panel).
      mode: menuLevel == null ? LaneMode.nested : LaneMode.hidden,
      scroll: _scroll,
      child: BackToTop(
        controller: _scroll,
        top: _playNode,
        // B with the pod's menu open goes back a level, then closes it.
        first: () {
          if (menuLevel == null && _picks != null) {
            _picked();
            return true;
          }
          if (menuLevel == null) return false;
          openMenu(menuLevel == DetailsLevel.root ? null : DetailsLevel.root);
          return true;
        },
        child: PodJump(
          play: _playNode,
          child: PanelHost(
            covered: menuLevel != null,
            child: Scaffold(
              key: panelBody,
              body: Stack(
                fit: StackFit.expand,
                children: [
                  // Up and Down go section by section (Friends sits on the
                  // left, so Down from the pod used to skip it for Cast).
                  // Notes whether an arrow key is repeating (held), on its
                  // way up to the app's arrow shortcuts.
                  Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: (_, e) {
                      _keyRepeat = e is KeyRepeatEvent;
                      return KeyEventResult.ignored;
                    },
                    child: Actions(
                      actions: {
                        DirectionalFocusIntent:
                            CallbackAction<DirectionalFocusIntent>(
                              onInvoke: (i) {
                                // Down from the description: Play (not the
                                // heart beside it).
                                if (i.direction == TraversalDirection.down &&
                                    _overviewNode.hasPrimaryFocus) {
                                  _playNode.requestFocus();
                                  return null;
                                }
                                // A held Down (or Up) stops at Friends, as
                                // the desktop wheel does; a fresh press goes
                                // on.
                                final friends = _friendsSection.currentState;
                                if ((padRepeating || _keyRepeat) &&
                                    friends != null &&
                                    friends.holds(
                                      FocusManager.instance.primaryFocus,
                                    ) &&
                                    !friends.hasBeyond(
                                      FocusManager.instance.primaryFocus!,
                                      i.direction,
                                    )) {
                                  return null;
                                }
                                if (stepSection(_sections, i.direction)) {
                                  return null;
                                }
                                FocusManager.instance.primaryFocus
                                    ?.focusInDirection(i.direction);
                                return null;
                              },
                            ),
                      },
                      // The settings panel covers the details: only it takes focus.
                      child: ExcludeFocus(
                        excluding: menuLevel != null,
                        child: NotificationListener<ScrollNotification>(
                          onNotification: _glide,
                          child: SingleChildScrollView(
                            controller: _scroll,
                            // 48 at the end: Cast and More like this both fit on the
                            // last screen, under the header band.
                            padding: const EdgeInsets.only(bottom: 48),
                            child: Listener(
                              behavior: HitTestBehavior.translucent,
                              onPointerSignal: _wheel,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  FocusSection(
                                    key: _topSection,
                                    controller: _scroll,
                                    top: 0,
                                    // Up from below always lands on Play.
                                    entry: _playNode,
                                    alwaysEntry: true,
                                    child: SizedBox(
                                      height: splitHeight(context),
                                      child: _Top(
                                        onArtHover: (on) =>
                                            setState(() => _overArt = on),
                                        tint: _tint,
                                        playNode: _playNode,
                                        jellyfin: _jf,
                                        item: item,
                                        next: _next,
                                        onPlay: () => _play(item),
                                        onFavorite: _toggleFavorite,
                                        onDownload: _pick,
                                        onTrailer:
                                            item.hasLocalTrailer ||
                                                item.remoteTrailer != null
                                            ? _trailer
                                            : null,
                                        settingsNode: _settingsNode,
                                        overviewNode: _overviewNode,
                                        ready: _loaded && _reviewsTried,
                                        versionNode: _versionNode,
                                        onVersions: item.versions.length < 2
                                            ? null
                                            : () => openMenu(
                                                menuLevel ==
                                                        DetailsLevel.version
                                                    ? null
                                                    : DetailsLevel.version,
                                              ),
                                        versionLabel: item.versions
                                            .where((v) => v.id == versionId)
                                            .firstOrNull
                                            ?.label,
                                        onSettings:
                                            playTarget == null && !canEdit
                                            ? null
                                            : openSettings,
                                        menuOpen: menuLevel != null,
                                      ),
                                    ),
                                  ),
                                  // The second screen starts under the header band,
                                  // the first wholly gone above it.
                                  const SizedBox(height: _sectionTop),
                                  // With reviews on: your card (to write in)
                                  // and friends'.
                                  if (_reviews case final reviews?)
                                    FocusSection(
                                      key: _friendsSection,
                                      controller: _scroll,
                                      top: _sectionTop,
                                      child: _Section(
                                        title: reviewsTitle(reviews),
                                        child: ReviewCards(
                                          jellyfin: _jf,
                                          item: item,
                                          reviews: reviews,
                                          onChanged: _loadReviews,
                                          tint: _tint,
                                          onFriend: Social.current == null
                                              ? null
                                              : (id) => Navigator.of(context)
                                                    .push(
                                                      MaterialPageRoute(
                                                        builder: (_) =>
                                                            profilePage(
                                                              Social.current!,
                                                              id,
                                                            ),
                                                      ),
                                                    ),
                                        ),
                                      ),
                                    ),
                                  if (item.isSeries && _seasons.isNotEmpty)
                                    FocusSection(
                                      key: _episodesSection,
                                      controller: _scroll,
                                      top: _sectionTop,
                                      entry: _nextTile,
                                      child: TabSwitcher(
                                        onStep: _stepSeason,
                                        child: _Episodes(
                                          jellyfin: _jf,
                                          seasons: _seasons,
                                          seasonId: _seasonId,
                                          episodes: _episodes,
                                          onSeason: _pickSeason,
                                          onPlay: (e) async {
                                            if (_episodesOf == _seasonId) {
                                              await _play(e);
                                            }
                                          },
                                          // Pushed: Back returns to the show.
                                          onOpen: (e) => Navigator.of(context)
                                              .push(
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      itemPage(_jf, e),
                                                ),
                                              ),
                                          nextId: _next?.id,
                                          tint: _tint,
                                          nextNode: _nextTile,
                                          firstNode: _firstTile,
                                          onChanged: _load,
                                          picks: _picks,
                                          onPicks: (change) =>
                                              setState(() => change(_picks!)),
                                          onCancel: _picked,
                                        ),
                                      ),
                                    ),
                                  if (item.isCollection && _films.isNotEmpty)
                                    FocusSection(
                                      key: _filmsSection,
                                      controller: _scroll,
                                      top: _sectionTop,
                                      entry: _nextTile,
                                      child: _Section(
                                        title: 'Movies',
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 96,
                                          ),
                                          child: Wrap(
                                            // 6 posters 240 wide across the 1728 px between
                                            // the margins, as on the Movies tab.
                                            spacing: tilesAcross(
                                              context,
                                              6,
                                              240,
                                            ).gap,
                                            runSpacing: 40,
                                            children: [
                                              for (final f in _films)
                                                ItemMenu(
                                                  jellyfin: _jf,
                                                  item: f,
                                                  onOpen: (f) =>
                                                      Navigator.of(
                                                        context,
                                                      ).push(
                                                        MaterialPageRoute(
                                                          builder: (_) =>
                                                              itemPage(_jf, f),
                                                        ),
                                                      ),
                                                  onChanged: _load,
                                                  child: HonuPoster(
                                                    title: f.title,
                                                    subtitle: f.played
                                                        ? '${f.years} · watched'
                                                        : f.years,
                                                    art: _art(
                                                      _jf,
                                                      f.poster,
                                                      480,
                                                      c,
                                                      of: f,
                                                    ),
                                                    focusNode: f.id == _next?.id
                                                        ? _nextTile
                                                        : null,
                                                    // Pushed (not replacing), so Back returns
                                                    // to the collection.
                                                    onSelect: () =>
                                                        Navigator.of(context)
                                                            .push(
                                                              MaterialPageRoute(
                                                                builder: (_) =>
                                                                    itemPage(
                                                                      _jf,
                                                                      f,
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
                                  if (item.cast.isNotEmpty)
                                    FocusSection(
                                      key: _castSection,
                                      controller: _scroll,
                                      top: _sectionTop,
                                      // Cast and More like this: one last screen.
                                      toEnd: true,
                                      child: _Section(
                                        title: 'Cast',
                                        child: _CastRow(
                                          jellyfin: _jf,
                                          item: item,
                                        ),
                                      ),
                                    ),
                                  if (_similar.isNotEmpty)
                                    FocusSection(
                                      key: _similarSection,
                                      controller: _scroll,
                                      top: _sectionTop,
                                      // Cast and More like this: one last screen.
                                      toEnd: true,
                                      child: _Section(
                                        title: 'More like this',
                                        child: TileRow(
                                          children: [
                                            for (final s in _similar)
                                              ItemMenu(
                                                jellyfin: _jf,
                                                item: s,
                                                onOpen: _open,
                                                child: HonuPoster(
                                                  width: 200,
                                                  title: s.title,
                                                  subtitle: s.years,
                                                  art: _art(
                                                    _jf,
                                                    s.poster,
                                                    400,
                                                    c,
                                                    of: s,
                                                  ),
                                                  onSelect: () => _open(s),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  // Room for the last section(s) to sit at the top.
                                  SizedBox(height: _tail),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // On the left: the music's pod is on the right.
                  if (_picks case final picks?)
                    Positioned(
                      left: 96,
                      bottom: 50,
                      // Off, it's see-through: the page's colour behind it.
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: c.ground,
                          shape: const StadiumBorder(),
                        ),
                        child: HonuButton(
                          lit: true,
                          label: picks.label,
                          icon: HonuIcons.download,
                          onPressed: picks.isEmpty
                              ? null
                              : () {
                                  picks.download(_jf);
                                  _picked();
                                },
                        ),
                      ),
                    ),
                  PagePanel(
                    onDismiss: () => openMenu(null),
                    child: menuLevel == null
                        ? null
                        : PodMenuPanel(
                            key: ValueKey(menuLevel),
                            eyebrow: switch (menuLevel) {
                              DetailsLevel.root ||
                              DetailsLevel.version => _item.title,
                              _ => 'Options',
                            },
                            title: switch (menuLevel) {
                              DetailsLevel.root => 'Options',
                              DetailsLevel.version => 'Version',
                              _ => menuLevel!.label,
                            },
                            rows: menuRows(menuLevel),
                            // As B: back a level, then closed.
                            onBack: () => openMenu(
                              menuLevel == DetailsLevel.root
                                  ? null
                                  : DetailsLevel.root,
                            ),
                            onDownFromLast: () {},
                          ),
                  ),
                  // Back button and, once scrolled, the title beside it on a fade.
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 180,
                    // Over the open panel's heading: let its clicks through.
                    child: IgnorePointer(
                      ignoring: menuLevel != null,
                      child: AnimatedBuilder(
                        animation: _scroll,
                        builder: (context, _) {
                          final scrolled =
                              _scroll.hasClients && _scroll.offset > 200;
                          // Desktop: the back button over the art on hover,
                          // and once the art is half scrolled away (cast,
                          // episodes).
                          final backShown =
                              _overArt ||
                              (_scroll.hasClients &&
                                  _scroll.offset > splitHeight(context) / 2);
                          // Once scrolled, a solid band then a short fade, so the
                          // first screen (art, pod) and the sections never show
                          // under the back button. Desktop grows it in over the
                          // first 200 of scrolling.
                          final band = [
                            Positioned(
                              left: 0,
                              right: 0,
                              top: 0,
                              height: 150,
                              child: ColoredBox(color: c.ground),
                            ),
                            // Two stops only: longer gradients misdraw on the box.
                            Positioned(
                              left: 0,
                              right: 0,
                              top: 150,
                              height: 30,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      c.ground,
                                      c.ground.withValues(alpha: 0),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ];
                          return Stack(
                            children: [
                              if (desktopLayout)
                                Positioned.fill(
                                  child: Opacity(
                                    opacity: _scroll.hasClients
                                        ? (_scroll.offset / 200).clamp(0.0, 1.0)
                                        : 0,
                                    child: Stack(children: band),
                                  ),
                                )
                              else if (scrolled)
                                ...band,
                              Padding(
                                padding: EdgeInsets.only(
                                  left: backLeft,
                                  top: 60,
                                ),
                                child: Row(
                                  // The title level with the back button's
                                  // middle.
                                  spacing: 24,
                                  children: [
                                    Actions(
                                      // Down from the back button: the description when it
                                      // scrolls, else Play (not whatever is nearest).
                                      actions: {
                                        DirectionalFocusIntent:
                                            CallbackAction<
                                              DirectionalFocusIntent
                                            >(
                                              onInvoke: (i) {
                                                if (i.direction !=
                                                    TraversalDirection.down) {
                                                  FocusManager
                                                      .instance
                                                      .primaryFocus
                                                      ?.focusInDirection(
                                                        i.direction,
                                                      );
                                                  return null;
                                                }
                                                (_overviewNode.context != null
                                                        ? _overviewNode
                                                        : _playNode)
                                                    .requestFocus();
                                                return null;
                                              },
                                            ),
                                      },
                                      child: HoverReveal(
                                        shown: backShown,
                                        child: HonuIconButton(
                                          icon: HonuIcons.back,
                                          // Takes the art's colour, as the pod does.
                                          tint: _tint,
                                          semanticLabel: 'Back',
                                          onPressed: () =>
                                              Navigator.of(context).maybePop(),
                                        ),
                                      ),
                                    ),
                                    if (scrolled)
                                      Text(
                                        HonuText.label(item.title),
                                        style: HonuText.labelStyle.copyWith(
                                          color: c.textTertiary,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// [width] null: the picture in full (the big art beside the details).
Widget _art(
  Jellyfin jf,
  (String, String, String)? image,
  int? width,
  HonuColors c, {
  MediaItem? of,
}) => image == null
    ? ColoredBox(color: c.surfaceGlass)
    : HonuImage(
        url: width == null
            ? jf.fullImageUrl(image)
            : jf.imageUrl(image, maxWidth: width),
        headers: jf.headers,
        width: width,
        blurHash: of?.blurHash(image),
        // The big art fades in slowly, with the text beside it.
        fade: width == null ? _reveal : const Duration(milliseconds: 200),
      );
