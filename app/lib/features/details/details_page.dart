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

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/session/settings.dart';
import '../../ui/blurhash.dart';
import '../../ui/back_to_top.dart';
import '../../ui/controls.dart';
import '../../ui/fitted_title.dart';
import '../../ui/focus_section.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/logo.dart';
import '../../ui/marquee.dart';
import '../../ui/media.dart';
import '../../ui/nav.dart';
import '../../ui/pod.dart';
import '../../ui/pod_lane.dart';
import '../../ui/pod_menu.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../onboarding/services.dart';
import '../library/edit_item.dart';
import '../../core/input/gamepad_input.dart';
import '../music/cover_tint.dart';
import '../playback/item_menu.dart';
import '../playback/play.dart';
import '../player/player_page.dart';
import '../player/trailer_page.dart';
import '../playback/open_item.dart';
import '../social/friend_page.dart';
import '../social/reviews.dart';
import '../social/social.dart';
import '../../ui/scroll_by_keys.dart';
import '../../ui/sheet.dart';
import '../player/find_subtitles.dart';
import 'person_page.dart';

class DetailsPage extends StatefulWidget {
  const DetailsPage({super.key, required this.jellyfin, required this.item});

  final Jellyfin jellyfin;

  /// What the opener already has; the full item loads on top of it.
  final MediaItem item;

  @override
  State<DetailsPage> createState() => _DetailsPageState();
}

class _DetailsPageState extends State<DetailsPage>
    with SingleTickerProviderStateMixin {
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
        ? artSide(context) - (_scroll.position.maxScrollExtent - _tail)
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
    final second = artSide(context);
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
    final second = artSide(context);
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

  // The pod's settings: the player's, before it starts. The tracks are
  // the film's (or next episode's) that Play starts, read from the server
  // when the menu first opens, and go to the player on Play.
  final _settingsNode = FocusNode();
  _Settings? _menu;

  /// The film's version to play (Figma 07d), when it has several; null:
  /// its first. The pod's middle line opens the Version menu.
  String? _versionId;
  final _versionNode = FocusNode();
  _Settings? _menuFrom; // the level Back returned from (focus starts on it)
  PlaybackSource? _source;
  String? _sourceId;
  int? _audio;
  int? _subtitle;

  late MediaItem _item = widget.item;
  MediaItem? _next; // series: the episode Play starts
  List<MediaItem> _similar = [];
  List<MediaItem> _films = []; // a collection's films
  List<MediaItem> _seasons = [];
  String? _seasonId;
  List<MediaItem> _episodes = [];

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
    refreshPages.addListener(_load);
    _load();
    _loadReviews();
    // Friends' line: worth a short wait (no jump when it arrives), not more.
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (mounted && !_reviewsTried) setState(() => _reviewsTried = true);
    });
    canEditLibrary(_jf).then((ok) {
      if (ok && mounted) setState(() => _library = true);
    });
    canFindSubtitles(_jf).then((ok) {
      if (ok && mounted) setState(() => _canFind = true);
    });
  }

  /// This user may download subtitles (PRD PL-4b).
  bool _canFind = false;

  /// Find subtitles: once one is downloaded the server lists it a moment
  /// later; then it's chosen, with its check in the Subtitles menu.
  Future<void> _findSubtitles() async {
    final target = _target;
    if (target == null) return;
    String key(MediaTrack t) => '${t.external}|${t.title}|${t.codec}';
    final before = [
      for (final t in _source?.subtitles ?? <MediaTrack>[]) key(t),
    ];
    if (!await findSubtitles(_inner, _jf, target)) return;
    for (var i = 0; i < 10 && mounted; i++) {
      try {
        final now = await _jf.playbackSource(target, version: _versionId);
        final left = [...before];
        final added = now.subtitles
            .where((t) => !left.remove(key(t)))
            .firstOrNull;
        if (added != null) {
          _source = now;
          _sourceId = target.id;
          _subtitle = added.index;
          if (mounted) _openMenu(_Settings.subtitles);
          return;
        }
      } on JellyfinException {
        // Try again in a moment.
      }
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    }
  }

  Future<void> _loadReviews() async {
    try {
      // Reviews are for films and shows, not single episodes.
      if (_item.isCollection || _item.isEpisode) return;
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
    refreshPages.removeListener(_load);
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

  /// The item first: its text and the pod show as soon as it's in. More
  /// like this (the server's slowest ask) and a show's episodes follow.
  /// A poster changed here: its own colour (see [repainted]).
  Color? _repaint;
  Color? get _tint => _repaint ?? blurHashColour(_item.artBlurHash);

  Future<void> _load() async {
    final id = widget.item.id;
    final similar = _jf.similar(id);
    similar.ignore(); // awaited below; an early failure isn't unhandled
    try {
      final item = await _jf.item(id);
      if (item.isCollection) {
        _films = await _jf.collectionItems(id);
        _next = nextInCollection(_films);
      }
      if (item.isSeries) {
        final (next, seasons) = await (
          nextEpisodeOf(_jf, id),
          _jf.seasons(id),
        ).wait;
        _next = next;
        _seasons = seasons;
        // Open on the season of the next episode.
        _seasonId ??=
            seasons
                .where((s) => s.indexNumber == next?.parentIndexNumber)
                .firstOrNull
                ?.id ??
            seasons.firstOrNull?.id;
      }
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _item = item;
      });
      repaintedTint(_jf, item).then((tint) {
        if (tint != null && mounted) setState(() => _repaint = tint);
      });
      if (item.isSeries && _seasonId != null) {
        final episodes = await _jf.episodes(id, _seasonId!);
        if (mounted) setState(() => _episodes = episodes);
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
    final episodes = await _jf.episodes(_item.id, id);
    if (mounted && _seasonId == id) setState(() => _episodes = episodes);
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
    if (_menu != null) _openMenu(null);
    final id = _sourceId;
    await playItem(
      context,
      _jf,
      item,
      tracks: id == null
          ? null
          : (id: id, audio: _audio, subtitle: _subtitle ?? -1),
      version: _versionId,
    );
    _load(); // positions and "next episode" changed
  }

  /// What Play starts: the film, or a series' or collection's next one.
  MediaItem? get _target =>
      _item.isSeries || _item.isCollection ? _next : _item;

  Future<void> _settings() async {
    if (_menu != null) return _openMenu(null);
    final target = _target;
    // Nothing to play: an admin still has the Library group.
    if (target == null) {
      if (_library) _openMenu(_Settings.root);
      return;
    }
    if (_sourceId != target.id) {
      try {
        final s = await _jf.playbackSource(target, version: _versionId);
        _source = s;
        _sourceId = target.id;
        _audio = s.audioIndex;
        _subtitle = s.subtitleIndex;
      } on JellyfinException {
        return;
      }
    }
    if (mounted) _openMenu(_Settings.root);
  }

  /// An admin: Settings ends with the Library group (D12).
  bool _library = false;

  /// Inside the page's [PanelHost]: sheets opened from here are side panels.
  final _body = GlobalKey();
  BuildContext get _inner => _body.currentContext ?? context;

  List<PodMenuRow> _libraryRows() =>
      _library ? libraryRows(_inner, _jf, _item, changed: _load) : const [];

  /// The menu last open (where focus goes back to when it closes).
  _Settings? _menuWas;

  void _openMenu(_Settings? menu) {
    if (menu != null) _menuWas = menu;
    setState(() {
      _menuFrom = menu == _Settings.root && _menu != _Settings.root
          ? _menu
          : null;
      _menu = menu;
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
      final back = _menuWas == _Settings.version ? _versionNode : _settingsNode;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) back.requestFocus();
      });
    }
  }

  List<PodMenuRow> _menuRows() {
    // Versions don't need the tracks (Settings' levels do).
    if (_menu == _Settings.version) {
      final versions = _item.versions;
      final now = _versionId ?? versions.firstOrNull?.id;
      return [
        for (final v in versions)
          PodMenuRow(
            label: v.label,
            value: v.size ?? '',
            checked: v.id == now,
            start: v.id == now,
            onSelect: () {
              if (v.id != now) {
                setState(() {
                  _versionId = v.id;
                  // Its own tracks: Settings asks again for this file.
                  _sourceId = null;
                });
              }
              _openMenu(null);
            },
          ),
      ];
    }
    final s = _source;
    final settings = HonuServices.maybeOf(context)?.settings;
    if (_menu == _Settings.root && s == null) return _libraryRows();
    if (s == null || _menu == null) return const [];
    String? name(List<MediaTrack> tracks, int? i) =>
        tracks.where((t) => t.index == i).firstOrNull?.name;
    final bitrate = settings?.maxBitrate(_jf.baseUrl);
    switch (_menu!) {
      case _Settings.version:
        return const []; // above
      case _Settings.root:
        final levels = [
          if (s.subtitles.isNotEmpty || _canFind) _Settings.subtitles,
          if (s.audio.length > 1) _Settings.audio,
          if (s.subtitles.any(honuDrawsSubtitle)) _Settings.subtitleStyle,
          _Settings.quality,
        ];
        return [
          for (final l in levels)
            PodMenuRow(
              label: l.label,
              value: switch (l) {
                _Settings.subtitles => name(s.subtitles, _subtitle) ?? 'Off',
                _Settings.audio => name(s.audio, _audio) ?? '',
                _Settings.subtitleStyle =>
                  settings?.subtitleStyle.size.label ?? '',
                _ => videoQualities[bitrate] ?? '',
              },
              heading: _library && l == levels.first ? 'Playback' : null,
              more: true,
              start: l == (_menuFrom ?? levels.first),
              onSelect: () => _openMenu(l),
            ),
          ..._libraryRows(),
        ];
      case _Settings.subtitles:
        void pick(int? i) {
          _subtitle = i;
          _openMenu(_Settings.root);
        }
        return [
          if (_canFind)
            PodMenuRow(
              label: 'Find subtitles',
              more: true,
              onSelect: _findSubtitles,
            ),
          PodMenuRow(
            label: 'Off',
            checked: _subtitle == null,
            start: _subtitle == null,
            onSelect: () => pick(null),
          ),
          for (final t in s.subtitles)
            PodMenuRow(
              label: t.name,
              value: t.detail,
              checked: t.index == _subtitle,
              start: t.index == _subtitle,
              onSelect: () => pick(t.index),
            ),
        ];
      case _Settings.audio:
        return [
          for (final t in s.audio)
            PodMenuRow(
              label: t.name,
              value: t.detail,
              checked: t.index == _audio,
              start: t.index == _audio,
              onSelect: () {
                _audio = t.index;
                _openMenu(_Settings.root);
              },
            ),
        ];
      case _Settings.subtitleStyle:
        final now = settings?.subtitleStyle.size;
        return [
          for (final size in SubtitleSize.values)
            PodMenuRow(
              label: size.label,
              checked: size == now,
              start: size == now,
              onSelect: () {
                settings?.subtitleSize = size;
                _openMenu(_Settings.root);
              },
            ),
        ];
      case _Settings.quality:
        return [
          for (final e in videoQualities.entries)
            PodMenuRow(
              label: e.value,
              checked: e.key == bitrate,
              start: e.key == bitrate,
              onSelect: () {
                settings?.setMaxBitrate(_jf.baseUrl, e.key);
                _openMenu(_Settings.root);
              },
            ),
        ];
    }
  }

  /// Its own trailer file in the normal player; else the web trailer
  /// through yt-dlp (PRD DT-4).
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
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TrailerPage(title: item.title, url: url, tint: _tint),
      ),
    );
  }

  Future<void> _toggleFavorite() async {
    final on = !_item.isFavorite;
    await _jf.setFavorite(_item.id, on);
    // The page that opened this one (a library grid) holds the same item:
    // its menu says the same now. Home's rows follow too.
    widget.item.setUserData(favorite: on);
    userDataChanged.value++;
    _load();
  }

  // Replaces this page, so Back from a "More like this" chain returns to
  // where details was first opened (Home), not through every title.
  void _open(MediaItem item) => Navigator.of(context).pushReplacement(
    MaterialPageRoute(
      builder: (_) => DetailsPage(jellyfin: _jf, item: item),
    ),
  );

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
      mode: _menu == null ? LaneMode.nested : LaneMode.hidden,
      scroll: _scroll,
      child: BackToTop(
        controller: _scroll,
        top: _playNode,
        // B with the pod's menu open goes back a level, then closes it.
        first: () {
          if (_menu == null) return false;
          _openMenu(_menu == _Settings.root ? null : _Settings.root);
          return true;
        },
        child: PodJump(
          play: _playNode,
          child: PanelHost(
            covered: _menu != null,
            child: Scaffold(
              key: _body,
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
                        excluding: _menu != null,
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
                                      height: artSide(context),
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
                                            : () => _openMenu(
                                                _menu == _Settings.version
                                                    ? null
                                                    : _Settings.version,
                                              ),
                                        versionLabel: item.versions
                                            .where((v) => v.id == _versionId)
                                            .firstOrNull
                                            ?.label,
                                        onSettings: _target == null && !_library
                                            ? null
                                            : _settings,
                                        menuOpen: _menu != null,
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
                                              : (
                                                  id,
                                                ) => Navigator.of(context).push(
                                                  MaterialPageRoute(
                                                    builder: (_) => FriendPage(
                                                      social: Social.current!,
                                                      friendId: id,
                                                      onOpen: (item) =>
                                                          openItem(
                                                            context,
                                                            _jf,
                                                            item,
                                                          ),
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
                                          onPlay: _play,
                                          // Pushed: Back returns to the show.
                                          onOpen: (e) => Navigator.of(context)
                                              .push(
                                                MaterialPageRoute(
                                                  builder: (_) => DetailsPage(
                                                    jellyfin: _jf,
                                                    item: e,
                                                  ),
                                                ),
                                              ),
                                          nextId: _next?.id,
                                          tint: _tint,
                                          nextNode: _nextTile,
                                          firstNode: _firstTile,
                                          onChanged: _load,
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
                                        title: 'Films',
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 96,
                                          ),
                                          child: Wrap(
                                            // 6 posters 240 wide across the 1728 px between
                                            // the margins, as on the Movies tab.
                                            spacing: (1728 - 6 * 240) / 5,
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
                                                              DetailsPage(
                                                                jellyfin: _jf,
                                                                item: f,
                                                              ),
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
                                                        Navigator.of(
                                                          context,
                                                        ).push(
                                                          MaterialPageRoute(
                                                            builder: (_) =>
                                                                DetailsPage(
                                                                  jellyfin: _jf,
                                                                  item: f,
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
                                        child: _HorizontalRow(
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
                  PagePanel(
                    onDismiss: () => _openMenu(null),
                    child: _menu == null
                        ? null
                        : PodMenuPanel(
                            key: ValueKey(_menu),
                            eyebrow: switch (_menu) {
                              _Settings.root ||
                              _Settings.version => _item.title,
                              _ => 'Settings',
                            },
                            title: switch (_menu) {
                              _Settings.root => 'Settings',
                              _Settings.version => 'Version',
                              _ => _menu!.label,
                            },
                            rows: _menuRows(),
                            // As B: back a level, then closed.
                            onBack: () => _openMenu(
                              _menu == _Settings.root ? null : _Settings.root,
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
                      ignoring: _menu != null,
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
                                  _scroll.offset > artSide(context) / 2);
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

/// The page's art and text fade in together, slowly: on the box drawing
/// the page can lag a moment, and a slow fade makes that look meant.
const _reveal = Duration(milliseconds: 700);

/// Several backdrops take turns, 10 s each, fading into one another.
class _Backdrops extends StatefulWidget {
  const _Backdrops({required this.jellyfin, required this.item});
  final Jellyfin jellyfin;
  final MediaItem item;

  @override
  State<_Backdrops> createState() => _BackdropsState();
}

class _BackdropsState extends State<_Backdrops> {
  int _at = 0;
  late final Timer _turn = Timer.periodic(
    const Duration(seconds: 10),
    (_) => setState(() => _at = (_at + 1) % widget.item.backdrops.length),
  );

  @override
  void initState() {
    super.initState();
    _turn; // starts it
  }

  @override
  void dispose() {
    _turn.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.item.backdrops;
    final image = all[_at % all.length];
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 900),
      // Filling the space, as the single picture does.
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: KeyedSubtree(
        key: ValueKey(image),
        child: _art(
          widget.jellyfin,
          image,
          null,
          context.colors,
          of: widget.item,
        ),
      ),
    );
  }
}

/// First screen: art (left 1080 px), facts and the pod.
class _Top extends StatelessWidget {
  const _Top({
    required this.tint,
    required this.jellyfin,
    required this.item,
    required this.next,
    required this.onPlay,
    required this.onFavorite,
    this.onTrailer,
    required this.playNode,
    required this.settingsNode,
    required this.overviewNode,
    required this.ready,
    required this.versionNode,
    this.onVersions,
    this.versionLabel,
    this.onSettings,
    this.menuOpen = false,
    this.onArtHover,
  });

  /// The pointer over the art or off it (the back button shows over it).
  final ValueChanged<bool>? onArtHover;

  final FocusNode playNode;
  final FocusNode settingsNode;
  final FocusNode overviewNode;

  /// Several versions: the pod line opens their menu; [versionLabel] is
  /// the chosen one's ("4K HDR", "Director's cut").
  final VoidCallback? onVersions;
  final FocusNode versionNode;
  final String? versionLabel;

  /// Everything the text column shows has loaded: it fades in then.
  final bool ready;

  /// The settings button (null: nothing to play yet); its menu is open.
  final VoidCallback? onSettings;
  final bool menuOpen;
  final Jellyfin jellyfin;
  final MediaItem item;

  /// The pod's colour (the art's).
  final Color? tint;
  final MediaItem? next;
  final VoidCallback onPlay;
  final VoidCallback onFavorite;

  /// The trailer (PRD DT-4), when there is one.
  final VoidCallback? onTrailer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = c.textSecondary;
    final runtime = item.runtime;
    String length(Duration d) => d.inHours > 0
        ? '${d.inHours}h ${d.inMinutes % 60}m'
        : '${d.inMinutes} min';
    final seasons = item.childCount;
    // One line (about 50 characters fit; the length is in the pod), then
    // who directed it.
    final meta = [
      ?item.years,
      ?item.officialRating,
      if (item.rating != null) '★ ${item.rating!.toStringAsFixed(1)}',
      ?item.genres.firstOrNull,
    ];
    final made = [
      if (item.directors.isNotEmpty) 'Directed by ${item.directors.first}',
    ];
    Widget line(List<String> parts, Color colour) => Text(
      HonuText.label(parts.join('  ·  ')),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: HonuText.labelStyle.copyWith(color: colour),
    );
    final left = runtime - item.position;
    final podLine = item.isCollection
        ? next == null
              ? ''
              : '${next!.progress != null ? 'Resume' : 'Play'} · ${next!.title}'
        : item.isSeries
        ? next == null
              ? ''
              : 'S${next!.parentIndexNumber} · E${next!.indexNumber}'
                    '${next!.runtime > Duration.zero ? ' · ${next!.runtime.inMinutes} min' : ''}'
        : [
            if (item.progress != null && left > Duration.zero)
              '${length(left)} left'
            else if (runtime > Duration.zero)
              length(runtime),
            ?(versionLabel ?? item.videoLabel),
          ].join(' · ');
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: artSide(context),
          // An episode's own still, else the backdrops (taking turns when
          // there are several), else the poster. Full quality: it fills
          // half the screen.
          child: MouseRegion(
            onEnter: (_) => onArtHover?.call(true),
            onExit: (_) => onArtHover?.call(false),
            child: switch ((item.isEpisode ? item.wideImage : null)) {
              final still? => _art(jellyfin, still, null, c, of: item),
              null when item.backdrops.length > 1 => _Backdrops(
                jellyfin: jellyfin,
                item: item,
              ),
              null => _art(
                jellyfin,
                item.backdrop ?? item.poster,
                null,
                c,
                of: item,
              ),
            },
          ),
        ),
        Positioned(
          left: besideArt(context),
          right: podRight(context),
          top: HonuSpace.besideBack,
          // 40 above the pod: the description gives way (fewer lines) so
          // what's below it never runs into the pod.
          bottom: podTopFromBottom + 40,
          child: AnimatedOpacity(
            opacity: ready ? 1 : 0,
            duration: _reveal,
            curve: Curves.easeOut,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  HonuText.label(
                    item.isEpisode
                        ? 'Episode — S${item.parentIndexNumber ?? '?'} · E${item.indexNumber ?? '?'}'
                        : item.isSeries
                        ? 'Series${seasons == null ? '' : ' — $seasons season${seasons == 1 ? '' : 's'}'}'
                        : item.isCollection
                        ? 'Collection${seasons == null ? '' : ' — $seasons film${seasons == 1 ? '' : 's'}'}'
                        : 'Film',
                  ),
                  style: HonuText.labelStyle.copyWith(color: label),
                ),
                const SizedBox(height: 20),
                _TitleOrLogo(jellyfin: jellyfin, item: item),
                // An episode: the show's name or logo, then its own name.
                if (item.isEpisode) ...[
                  const SizedBox(height: 16),
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: HonuText.section.copyWith(color: c.textPrimary),
                  ),
                ],
                const SizedBox(height: 24),
                if (meta.isNotEmpty) line(meta, label),
                if (made.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  line(made, c.textTertiary),
                ],
                const SizedBox(height: 32),
                if (item.overview case final overview?)
                  Flexible(child: _Overview(overview, focusNode: overviewNode)),
                const SizedBox(height: 40),
                if ((item.isSeries || item.isCollection) && next != null) ...[
                  Text(
                    HonuText.label(
                      item.isSeries ? 'Next episode' : 'Next film',
                    ),
                    style: HonuText.labelStyle.copyWith(color: c.textTertiary),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.isSeries
                        ? 'S${next!.parentIndexNumber} · E${next!.indexNumber}  ${next!.name}'
                        : [next!.title, ?next!.years].join('  ·  '),
                    style: HonuText.body.copyWith(color: c.textPrimary),
                  ),
                ],
              ],
            ),
          ),
        ),
        Positioned(
          right: podRight(context),
          bottom: 50,
          child: HonuPod(
            tint: tint,
            circle: PodCircleButton(
              icon: HonuIcons.play,
              semanticLabel: item.progress != null ? 'Resume' : 'Play',
              onPressed: onPlay,
              autofocus: true,
              focusNode: playNode,
            ),
            content: Row(
              spacing: 8,
              children: [
                if (onTrailer case final play?)
                  PodButton(
                    icon: HonuIcons.film,
                    semanticLabel: 'Trailer',
                    onPressed: play,
                  ),
                PodButton(
                  icon: HonuIcons.heart,
                  semanticLabel: item.isFavorite
                      ? 'Remove from favourites'
                      : 'Add to favourites',
                  selected: item.isFavorite,
                  onPressed: onFavorite,
                ),
                Expanded(
                  // Long lines ("Play · Fantastic Beasts and Where to Find
                  // Them") scroll gently instead of cutting off, with room
                  // to breathe beside the buttons.
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Center(
                      // Several versions (Figma 07d): the line is a button
                      // that opens the Version menu out of the pod.
                      child: onVersions == null
                          ? HonuMarquee(
                              podLine,
                              active: true,
                              style: HonuText.labelStyle.copyWith(
                                color: c.textSecondary,
                              ),
                            )
                          : HonuFocusable(
                              focusNode: versionNode,
                              semanticLabel: 'Version, $podLine',
                              onSelect: onVersions,
                              builder: (context, focused) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: focused
                                      ? c.focusFill
                                      : c.surfaceGlassStrong,
                                  borderRadius: BorderRadius.circular(
                                    HonuRadius.pill,
                                  ),
                                ),
                                child: Text(
                                  podLine,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: HonuText.labelStyle.copyWith(
                                    color: focused ? c.focusOn : c.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
                if (onSettings case final open?)
                  PodButton(
                    icon: HonuIcons.settings,
                    semanticLabel: 'Settings',
                    selected: menuOpen,
                    focusNode: settingsNode,
                    onPressed: open,
                  )
                else
                  // Balances the favourite button so the line sits centred.
                  const SizedBox(width: 52),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The title's logo artwork when the server has one (as on the Home hero),
/// otherwise the title as text.
class _TitleOrLogo extends StatelessWidget {
  const _TitleOrLogo({required this.jellyfin, required this.item});
  final Jellyfin jellyfin;
  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final text = FittedTitle(item.title, color: context.colors.textPrimary);
    final logo = item.logo;
    if (logo == null) return text;
    return Semantics(
      label: item.title,
      // At most the column's width and about two lines of title tall.
      child: HonuLogo(
        url: jellyfin.imageUrl(logo, maxWidth: 1300),
        headers: jellyfin.headers,
        width: 648,
        height: 180,
        alignment: Alignment.centerLeft,
        fallback: text,
      ),
    );
  }
}

/// A labelled section below the first screen.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 56),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 20,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 96),
          child: Text(
            HonuText.label(title),
            style: HonuText.labelStyle.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ),
        child,
      ],
    ),
  );
}

class _HorizontalRow extends StatelessWidget {
  const _HorizontalRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 96, vertical: 6),
    clipBehavior: Clip.none,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 20,
      children: children,
    ),
  );
}

class _CastRow extends StatelessWidget {
  const _CastRow({required this.jellyfin, required this.item});
  final Jellyfin jellyfin;
  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    return _HorizontalRow(
      children: [
        for (final p in item.cast.take(20))
          HonuPoster(
            width: 150,
            title: p.name,
            subtitle: p.role,
            art: p.imageTag == null
                ? ProfileTone(name: p.name)
                : Image.network(
                    jellyfin.personImageUrl(p.id, p.imageTag!, maxWidth: 300),
                    headers: jellyfin.headers,
                    fit: BoxFit.cover,
                    cacheWidth: 300,
                    errorBuilder: (_, _, _) => ProfileTone(name: p.name),
                  ),
            onSelect: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => PersonPage(
                  jellyfin: jellyfin,
                  id: p.id,
                  name: p.name,
                  imageTag: p.imageTag,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Season tabs and a grid of episodes (Figma 08b).
class _Episodes extends StatelessWidget {
  const _Episodes({
    required this.jellyfin,
    required this.seasons,
    required this.seasonId,
    required this.episodes,
    required this.onSeason,
    required this.onPlay,
    required this.onOpen,
    required this.nextId,
    required this.nextNode,
    required this.firstNode,
    required this.onChanged,
    required this.tint,
  });

  /// The art's colour: the season pills take it, as the pod does.
  final Color? tint;
  final FocusNode firstNode;

  /// An episode marked watched (or not) from its menu.
  final VoidCallback onChanged;

  /// The next episode to watch: its tile gets [nextNode], where focus lands
  /// on entering Episodes.
  final String? nextId;
  final FocusNode nextNode;

  final Jellyfin jellyfin;
  final List<MediaItem> seasons;
  final String? seasonId;
  final List<MediaItem> episodes;
  final ValueChanged<String> onSeason;
  final ValueChanged<MediaItem> onPlay;

  /// Square → Episode details (or the show's).
  final ValueChanged<MediaItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return _Section(
      title: 'Episodes',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 28,
          children: [
            if (seasons.length > 1 && seasonId != null)
              // No wider than the episode grid, margin to margin.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1728),
                child: HonuSegmented<String>(
                  options: {for (final s in seasons) s.id: s.name},
                  selected: seasonId!,
                  onChanged: onSeason,
                  tint: tint,
                ),
              ),
            // 5 across the 1728 between the margins (5 × 328 + 4 × 22).
            Wrap(
              spacing: 22,
              runSpacing: 32,
              children: [
                for (final (i, e) in episodes.indexed)
                  ItemMenu(
                    jellyfin: jellyfin,
                    item: e,
                    onChanged: onChanged,
                    onOpen: onOpen,
                    onShowPage: true,
                    child: HonuWideTile(
                      width: 328,
                      title: 'E${e.indexNumber ?? '?'} · ${e.name}',
                      subtitle: _episodeLine(e),
                      progress: e.played ? 1 : e.progress,
                      // The first tile always has [firstNode] (bumpers focus it);
                      // the next episode's has [nextNode] (entering lands there).
                      focusNode: i == 0
                          ? firstNode
                          : e.id == nextId
                          ? nextNode
                          : null,
                      art: _art(jellyfin, e.wideImage, 656, c, of: e),
                      onSelect: () => onPlay(e),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// "48 min · watched", "32 min left" or "49 min".
  static String _episodeLine(MediaItem e) {
    final total = e.runtime.inMinutes;
    if (e.played) return '$total min · watched';
    if (e.progress != null) {
      return '${(e.runtime - e.position).inMinutes} min left';
    }
    return '$total min';
  }
}

enum _Settings {
  root('Settings'),
  version('Version'),
  subtitles('Subtitles'),
  audio('Audio'),
  subtitleStyle('Subtitle style'),
  quality('Quality');

  const _Settings(this.label);
  final String label;
}

/// The description: as much as fits in six lines. Longer: it ends in "…",
/// is focusable (up from the pod), and up and down scroll it a few lines at
/// a time before moving on; on desktop the wheel scrolls it under the mouse.
class _Overview extends StatefulWidget {
  const _Overview(this.text, {required this.focusNode});
  final String text;
  final FocusNode focusNode;

  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  final _scroll = ScrollController();
  static const _lines = 6;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _more(double step) {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    _scroll.animateTo(
      p.pixels >= p.maxScrollExtent - 1 ? 0 : p.pixels + step,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = HonuText.body.copyWith(color: c.textSecondary);
    return LayoutBuilder(
      builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        final one = TextPainter(
          text: TextSpan(text: 'A', style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )..layout();
        // As many lines as the room allows, up to six (the box adds 24).
        final lines = box.maxHeight.isFinite
            ? ((box.maxHeight - 24) / one.height).floor().clamp(2, _lines)
            : _lines;
        one.dispose();
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: lines,
        )..layout(maxWidth: box.maxWidth);
        final long = painter.didExceedMaxLines;
        final height = painter.height;
        final line = height / lines;
        painter.dispose();
        if (!long) return Text(widget.text, style: style);
        return ScrollByKeys(
          controller: _scroll,
          step: line * 3,
          child: HonuFocusable(
            focusNode: widget.focusNode,
            semanticLabel: 'Description',
            reveal: false,
            // A: on a few lines (back to the top from the end).
            onSelect: () => _more(line * 3),
            builder: (context, focused) => Container(
              height: height + 24,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              // Out to the sides so the text stays where it was.
              transform: Matrix4.translationValues(-16, -12, 0),
              decoration: BoxDecoration(
                color: focused ? c.surfaceGlass : null,
                borderRadius: BorderRadius.circular(HonuRadius.card),
              ),
              // At rest it ends in "…" so it reads as more; focused (or
              // under the mouse) it scrolls: keys, A, or the wheel.
              child: focused
                  ? SingleChildScrollView(
                      controller: _scroll,
                      physics: desktopLayout
                          ? const ClampingScrollPhysics()
                          : const NeverScrollableScrollPhysics(),
                      child: Text(widget.text, style: style),
                    )
                  : Text(
                      widget.text,
                      style: style,
                      maxLines: lines,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
          ),
        );
      },
    );
  }
}
