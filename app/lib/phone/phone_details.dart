// Movie and series details on a phone (Figma M03, M04): the art across the
// top, then title, meta, who made it and the description; below the pod,
// friends, a series' season tabs and episodes, cast and More like this. The pod
// floats at the bottom: Play in the circle, favourite and the line
// ("2h 1m · 4K HDR", "S2 · E4 · 32 min") in the pill, tinted by the art.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../features/downloads/download_parts.dart';

import '../core/updates.dart' show storeBuild;
import '../features/open_page.dart';
import '../features/details/details_settings.dart';
import '../ui/focusable.dart';
import '../ui/reload_on_save.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../features/music/cover_tint.dart';
import '../features/playback/play.dart';
import '../features/player/trailer_page.dart' show openTrailerLink;
import '../ui/blurhash.dart';
import '../ui/logo.dart';
import '../ui/icons.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_friend.dart';
import '../core/downloads.dart';

import 'package:flutter/rendering.dart' show RenderAbstractViewport;

import 'phone_menu.dart';
import 'phone_settings_panel.dart';
import '../ui/sheet.dart' show PanelHost, PickMark, SidePanel;
import '../features/social/reviews.dart';
import '../features/social/social.dart';
import 'phone_person.dart';
import '../core/layout_mode.dart' show isTablet;
import 'phone_ui.dart';
import '../ui/media.dart';

part 'phone_tabs.dart';

/// Opens [item]'s page: a book's, or a film's, series' or episode's.
void openPhoneItem(BuildContext context, Jellyfin jf, MediaItem item) =>
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => itemPage(jf, item)));

class PhoneDetails extends StatefulWidget {
  const PhoneDetails({super.key, required this.jellyfin, required this.item});
  final Jellyfin jellyfin;
  final MediaItem item;

  @override
  State<PhoneDetails> createState() => _PhoneDetailsState();
}

class _PhoneDetailsState extends State<PhoneDetails>
    with ReloadOnSave, DetailsSettings {
  @override
  Jellyfin get settingsServer => _jf;
  @override
  MediaItem get settingsItem => _item;
  @override
  void settingsReload() => _load();

  @override
  void reloadSaved() => _load();
  @override
  VoidCallback get reloadWatched => _load;

  Jellyfin get _jf => widget.jellyfin;
  late MediaItem _item = widget.item;
  MediaItem? _next; // a series' next episode
  List<MediaItem> _seasons = [];
  String? _seasonId;

  /// The episodes that came last and their season; none show under another
  /// season while its own are on their way.
  List<MediaItem> _came = const [];
  String? _cameFor;
  List<MediaItem> get _episodes => _cameFor == _seasonId ? _came : const [];
  List<MediaItem> _similar = [];
  Color? _repaint;

  final _seasonsAt = GlobalKey();

  Color? get _tint => _repaint ?? blurHashColour(_item.artBlurHash);

  @override
  void initState() {
    super.initState();
    _load();
    askSettingsRights();
  }

  Future<void> _load() async {
    final id = widget.item.id;
    // The first page (art, title, buttons, overview) first; a show's Play
    // is its next episode.
    final upNext = widget.item.isSeries ? nextEpisodeOf(_jf, id) : null;
    upNext?.then(
      (n) => mounted ? setState(() => _next = n) : null,
      onError: (Object _) => null,
    );
    // The slowest ask: at once, as the desktop's page does.
    final similar = widget.item.isEpisode ? null : _jf.similar(id);
    similar?.ignore();
    final asked = widget.item.isSeries ? _jf.seasons(id) : null;
    asked?.ignore();
    try {
      final item = await _jf.item(id);
      if (!mounted) return;
      setState(() => _item = item);
      repaintedTint(_jf, item).then((tint) {
        if (tint != null && mounted) setState(() => _repaint = tint);
      });
    } on Object {
      // Keep what the opener gave; the page still plays.
    }
    if (!mounted) return;
    // Then Friends and what's below it: seasons, More like this.
    _loadReviews();
    final item = _item;
    try {
      if (item.isSeries) {
        final seasons = await (asked ?? _jf.seasons(id));
        final next = await upNext?.catchError((Object _) => null);
        if (!mounted) return;
        // Open on the season of the next episode.
        final seasonId =
            _seasonId ??
            seasons
                .where((s) => s.indexNumber == next?.parentIndexNumber)
                .firstOrNull
                ?.id ??
            seasons.firstOrNull?.id;
        setState(() {
          _seasons = seasons;
          _seasonId = seasonId;
        });
        if (seasonId != null) {
          final episodes = await _jf.episodes(id, seasonId);
          if (mounted && _seasonId == seasonId) {
            setState(() {
              _came = episodes;
              _cameFor = seasonId;
            });
          }
        }
      }
      if (item.isEpisode) return;
      final more = await (similar ?? _jf.similar(id));
      if (mounted) setState(() => _similar = more);
    } on Object {
      // Below the first page: what came stays.
    }
  }

  Future<void> _pickSeason(String id) async {
    setState(() => _seasonId = id);
    List<MediaItem>? episodes;
    try {
      episodes = await _jf.episodes(_item.id, id);
    } on JellyfinException {
      // Offline and never opened: back to the season that was here.
    }
    if (!mounted || _seasonId != id) return;
    setState(() {
      if (episodes != null) {
        _came = episodes;
        _cameFor = id;
      } else {
        _seasonId = _cameFor ?? id;
      }
    });
  }

  /// Friends' reviews (Honu Social); null: none (no plugin, an episode).
  Reviews? _reviews;

  Future<void> _loadReviews() async {
    if (_item.isEpisode || _item.isCollection) return;
    try {
      if (storeBuild) await Social.current?.ready;
      if (Social.current?.tooOld ?? false) return;
      final r = await _jf.socialReviews(widget.item.id);
      if (mounted) setState(() => _reviews = r);
    } on JellyfinException {
      // No Honu Social on this server: no Friends section.
    }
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

  /// Its own trailer file, in the player (as the desktop's); else the web
  /// trailer in the YouTube app (the desktop's yt-dlp can't run on a
  /// phone), or the browser without it.
  Future<void> _trailer() async {
    if (_item.hasLocalTrailer) {
      try {
        final own = await _jf.localTrailers(_item.id);
        if (own.isNotEmpty && mounted) {
          await playItem(context, _jf, own.first);
          return;
        }
      } on JellyfinException {
        // Fall back to the web trailer.
      }
    }
    if (_item.remoteTrailer case final url? when mounted) {
      await openTrailerLink(context, url);
    }
  }

  final _scroll = ScrollController();

  /// The first screen's height (art to episodes), once laid out: where
  /// Friends starts. A swipe goes between the top and there.
  final _first = GlobalKey();
  double? _firstHeight;

  /// [scrolled]: where the page was scrolled to before it was laid out again (a
  /// short page turned sideways is cut to its new end).
  void _measureFirst([double? scrolled]) {
    if (!mounted) return;
    final screen = MediaQuery.sizeOf(context).height;
    final beside = PhoneArtPage.side(context) > 0;
    final first = _first.currentContext?.findRenderObject() as RenderBox?;
    final about = _about.currentContext?.findRenderObject() as RenderBox?;
    // Far down the page the first screen is gone: sideways it's known.
    final h = beside ? screen : first?.size.height;
    if (h == null) return;
    // Turned while at Friends or below: still there.
    if (_firstHeight case final was? when was != h && _scroll.hasClients) {
      final below = (scrolled ?? _scroll.offset) - was;
      if (below > -1) _scroll.jumpTo(h + below);
    }
    var read = 0.0;
    if (!beside && first != null && about != null) {
      final end = about
          .localToGlobal(about.size.bottomLeft(Offset.zero), ancestor: first)
          .dy;
      // How far to scroll until the description's end is clear of the pod.
      final over = end - (screen - phoneBottomRoom(context));
      if (over > phoneGap) read = over;
    }
    if (h != _firstHeight || read != _read) {
      setState(() {
        _firstHeight = h;
        _read = read;
      });
    }
  }

  /// Title and description, and how far an opened, long one scrolls before
  /// a swipe goes to Friends (0: it's all there).
  final _about = GlobalKey();
  double _read = 0;

  /// Where the finger's scroll began.
  double _from = 0;

  /// The art's height, under the clock.
  double get _artHeight => phoneWide(context)
      ? PhoneArtPage.topArt(context) - MediaQuery.paddingOf(context).top
      : phoneArtHeight(context);

  /// The description opened: scrolled until all of it shows (a very long one:
  /// its title at the top). Folded: back up to the page's top.
  void _aboutToggled(bool open) {
    setState(() {}); // measured again
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _measureFirst();
      final to = open ? math.min(_read, _artHeight) : 0.0;
      if (to == _scroll.offset || (open && to < _scroll.offset)) return;
      if (MediaQuery.disableAnimationsOf(context)) return _scroll.jumpTo(to);
      _scroll.animateTo(
        to,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// What Play starts: the film, or a series' next episode.
  @override
  MediaItem? get playTarget => _item.isSeries ? _next : _item;

  @override
  void openMenu(DetailsLevel? menu) {
    if (menu != null) menuWas = menu;
    // The art whole above the panel.
    if (menu != null && _scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
    setState(() => menuLevel = menu);
  }

  void _menuBack() =>
      openMenu(menuLevel == DetailsLevel.root ? null : DetailsLevel.root);

  Future<void> _favourite() => toggleFavourite(_jf, _item, () {
    if (mounted) setState(() {});
  });

  String get _podLine {
    final item = _item;
    if (item.isSeries) {
      final next = _next;
      // Season and episode alone: with the length it didn't fit.
      return next == null
          ? ''
          : 'S${next.parentIndexNumber ?? '?'} · E${next.indexNumber ?? '?'}';
    }
    final left = item.runtime - item.position;
    return [
      if (item.progress != null && left > Duration.zero)
        '${shortLength(left)} left'
      else if (item.runtime > Duration.zero)
        shortLength(item.runtime),
      ?item.videoLabel,
    ].join(' · ');
  }

  // The page's ground in the art's colour, as the desktop's details page
  // (the settings panel takes it too).
  @override
  Widget build(BuildContext context) => ArtGround(tint: _tint, builder: _page);

  Widget _art(BuildContext context) {
    final width = isTablet ? 2600 : 1600;
    return switch (_item.backdrop ?? _item.poster) {
      final art? => HonuImage(
        url: _jf.imageUrl(art, maxWidth: width),
        headers: _jf.headers,
        width: width,
        blurHash: _item.blurHash(art),
      ),
      null => ColoredBox(color: _tint ?? context.colors.surfaceGlass),
    };
  }

  Widget _page(BuildContext context) {
    final scrolled = _scroll.hasClients ? _scroll.offset : null;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _measureFirst(scrolled),
    );
    final c = context.colors;
    final item = _item;
    final top = MediaQuery.paddingOf(context).top;
    // Sideways the first screen is the desktop's: the art on the left, the
    // description and the pod right of it. Friends start a second screen,
    // the page's whole width.
    final left = PhoneArtPage.side(context);
    final beside = left > 0;
    final meta = [
      ?item.years,
      ?item.officialRating,
      if (item.rating != null) '★ ${item.rating!.toStringAsFixed(1)}',
      ?item.genres.firstOrNull,
    ];
    final cast = item.cast.take(12).toList();
    final screen = MediaQuery.sizeOf(context).height;
    final artBottom = beside ? top + 8 : _artHeight + top;
    // Settings comes up to the art's edge; on a short phone (an SE) over
    // some of it, so there's room for its rows.
    final menuTop = math.min(artBottom, math.max(0.0, screen - 375));
    final shown = menuLevel ?? menuWas;
    // Under the last row: the pod, unless it went with the first screen.
    final bottom = phoneBottomRoom(context, pod: !beside || picks != null);
    final about = Padding(
      key: _about,
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Its logo artwork, as the desktop's page (an
          // episode keeps its name); the title without one.
          switch (item.logo) {
            final logo? when !item.isEpisode => Semantics(
              label: item.title,
              child: HonuLogo(
                url: _jf.imageUrl(logo, maxWidth: 900),
                headers: _jf.headers,
                width: phoneWide(context) ? 380 : 280,
                height: phoneWide(context) ? 100 : 88,
                alignment: Alignment.centerLeft,
                fallback: Text(
                  item.title,
                  style: HonuPhoneText.title.copyWith(color: c.textPrimary),
                ),
              ),
            ),
            _ => Text(
              item.title,
              style: HonuPhoneText.title.copyWith(color: c.textPrimary),
            ),
          },
          if (item.isEpisode)
            Text(
              '${item.episodeLine}',
              style: HonuPhoneText.body.copyWith(color: c.textSecondary),
            ),
          const SizedBox(height: 6),
          if (meta.isNotEmpty)
            Text(
              HonuText.label(meta.join(' · ')),
              style: HonuPhoneText.meta.copyWith(color: c.textSecondary),
            ),
          if (item.directors.isNotEmpty) _DirectedBy(jellyfin: _jf, item: item),
          if (item.overview case final overview?) ...[
            const SizedBox(height: 16),
            PhoneLongText(
              overview,
              onToggle: _aboutToggled,
              // Beside tall art there's room for most of them whole.
              lines: beside && screen >= 700 ? 12 : 4,
            ),
          ],
        ],
      ),
    );
    final pod = LayoutBuilder(
      builder: (context, box) => PhonePod(
        width: box.maxWidth,
        nest: true,
        pod: HonuPod(
          tint: _tint,
          circle: PodCircleButton(
            icon: HonuIcons.play,
            semanticLabel: item.progress != null ? 'Resume' : 'Play',
            onPressed: () => _play(item),
          ),
          content: Row(
            spacing: 8,
            children: [
              if (item.hasLocalTrailer || item.remoteTrailer != null)
                PodButton(
                  icon: HonuIcons.trailer,
                  semanticLabel: 'Trailer',
                  onPressed: _trailer,
                ),
              PodButton(
                icon: HonuIcons.heart,
                semanticLabel: item.isFavorite
                    ? 'Remove from favourites'
                    : 'Add to favourites',
                selected: item.isFavorite,
                onPressed: _favourite,
              ),
              Expanded(
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      HonuText.label(_podLine),
                      maxLines: 1,
                      style: podLabel(context),
                    ),
                  ),
                ),
              ),
              if (!item.isCollection)
                DownloadButton(
                  jellyfin: _jf,
                  items: item.isSeries ? const [] : [item],
                  from: item.isSeries ? item : null,
                  // A series: choose the episodes first.
                  onPressed: item.isSeries ? _pick : null,
                ),
              PodButton(
                icon: HonuIcons.settings,
                semanticLabel: 'Options',
                selected: menuLevel != null,
                onPressed: openSettings,
              ),
            ],
          ),
        ),
      ),
    );
    // Back (the system's) goes back a level first, as the panel's chevron.
    final page = PopScope(
      canPop: menuLevel == null && picks == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (menuLevel != null) return _menuBack();
        setState(() => picks = null);
      },
      // The desktop's own panels (Find subtitles, Library) rise from the
      // art's edge, as Settings does.
      child: PanelHost(
        covered: menuLevel != null,
        top: artBottom,
        child: Scaffold(
          key: panelBody,
          body: Stack(
            children: [
              NotificationListener<ScrollStartNotification>(
                onNotification: (n) {
                  if (n.depth == 0 && n.dragDetails != null) {
                    _from = n.metrics.pixels;
                  }
                  return false;
                },
                child: ListView(
                  controller: _scroll,
                  // Settings open: the page behind stays put.
                  physics: menuLevel != null
                      ? const NeverScrollableScrollPhysics()
                      : _FriendsStop(
                          // Friends' heading just under the clock.
                          stop: _firstHeight,
                          read: _read,
                          from: () => _from,
                          parent: ScrollConfiguration.of(context)
                              .getScrollPhysics(context),
                        ),
                  padding: EdgeInsets.only(bottom: bottom),
                  children: [
                    // The first screen: art, title and about (a film and a show alike);
                    // Friends and the rest start below the pod.
                    ConstrainedBox(
                      key: _first,
                      constraints: BoxConstraints(
                        // Opened, a long description scrolls by [_read]:
                        // Friends stays under the screen's edge then too.
                        minHeight: beside
                            ? screen
                            : screen - phoneFloor(context) + _read,
                      ),
                      child: beside
                          ? _besideArt(
                              context,
                              left,
                              about,
                              // Under the picking's own button.
                              IgnorePointer(
                                ignoring: picks != null,
                                child: pod,
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  height: artBottom, // with a hard edge
                                  child: _art(context),
                                ),
                                about,
                              ],
                            ),
                    ),
                    // The second screen: at least as tall as the phone,
                    // so Friends can reach the top.
                    ConstrainedBox(
                      constraints: BoxConstraints(minHeight: screen - bottom),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Under the clock at Friends' stop: the page's
                          // ground, none of the first screen.
                          // (Under a window's Back button too: the heading has
                          // 28 of its own.)
                          SizedBox(
                            height: top + math.max(8, phoneBackRoom - 28),
                          ),
                          if (_reviews case final reviews?) ...[
                            PhoneHeading(reviewsTitle(reviews)),
                            // The desktop's cards, at a phone's size.
                            FittedBox(
                              fit: BoxFit.fitWidth,
                              child: SizedBox(
                                width:
                                    MediaQuery.sizeOf(context).width /
                                    SidePanel.phoneScale,
                                child: ReviewCards(
                                  jellyfin: _jf,
                                  item: item,
                                  reviews: reviews,
                                  tint: _tint,
                                  inset: 24 / SidePanel.phoneScale,
                                  onChanged: _loadReviews,
                                  onFriend: (id) =>
                                      openPhoneProfile(context, _jf, id),
                                ),
                              ),
                            ),
                          ],
                          if (item.isSeries && _seasons.isNotEmpty) ...[
                            const SizedBox(height: 28),
                            PhoneTabsPill(
                              key: _seasonsAt,
                              tabs: [for (final s in _seasons) (s.id, s.name)],
                              chosen: _seasonId,
                              onChoose: _pickSeason,
                            ),
                            if (picks case final picked?)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  12,
                                  24,
                                  0,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    if (_episodes.any(canPick))
                                      PhoneChip(
                                        label: picked.hasAll(_episodes)
                                            ? 'Select none'
                                            : 'Select all',
                                        control: true,
                                        onPressed: () => setState(
                                          () => picked.toggleAll(_episodes),
                                        ),
                                      )
                                    else
                                      const SizedBox(),
                                    PhoneChip(
                                      label: 'Cancel',
                                      control: true,
                                      onPressed: () =>
                                          setState(() => picks = null),
                                    ),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 16),
                            for (final e in _episodes)
                              _EpisodeRow(
                                jellyfin: _jf,
                                episode: e,
                                picked: picks?.containsKey(e.id),
                                onHold: picks == null
                                    ? () => showPhoneItemMenu(
                                        context,
                                        _jf,
                                        e,
                                        onChanged: () => setState(() {}),
                                      )
                                    : null,
                                onTap: picks == null
                                    ? () => _play(e)
                                    : () => setState(() => picks!.toggle(e)),
                              ),
                          ],
                          if (cast.isNotEmpty) ...[
                            const PhoneHeading('Cast'),
                            SizedBox(
                              height: PhoneCastTile.height(context),
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                ),
                                itemCount: cast.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 12),
                                itemBuilder: (_, i) => PhoneTap(
                                  look: PhoneLook.art,
                                  label: [
                                    cast[i].name,
                                    ?cast[i].role,
                                  ].join(', '),
                                  onTap: () =>
                                      openPhonePerson(context, _jf, cast[i]),
                                  child: PhoneCastTile(
                                    jellyfin: _jf,
                                    person: cast[i],
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (_similar.isNotEmpty) ...[
                            const PhoneHeading('More like this'),
                            SizedBox(
                              height:
                                  phoneTile(context, 165) +
                                  8 +
                                  textRoom(context, 49 + phoneTitleLine),
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                ),
                                itemCount: _similar.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 12),
                                itemBuilder: (_, i) {
                                  final s = _similar[i];
                                  return PhoneTap(
                                    look: PhoneLook.art,
                                    label: spokenItem(s, s.years),
                                    onTap: () => openPhoneItem(context, _jf, s),
                                    onHold: () =>
                                        showPhoneHoldMenu(context, _jf, s),
                                    child: PhonePoster(
                                      jellyfin: _jf,
                                      item: s,
                                      width: phoneTile(context, 110),
                                      under: s.years,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const PhoneClockShade(),
              if (picks case final picked?) ...[
                PickFade(height: phoneFloor(context) + 140),
                Positioned(
                  left: phonePodSide(context),
                  right: phonePodSide(context),
                  bottom: phoneFloor(context),
                  child: PhoneButton(
                    lit: true,
                    label: picked.label,
                    onPressed: picked.isEmpty
                        ? null
                        : () {
                            picked.download(_jf);
                            setState(() => picks = null);
                          },
                  ),
                ),
              ] else if (!beside)
                Positioned(
                  left: phonePodSide(context),
                  right: phonePodSide(context),
                  bottom: phoneFloor(context),
                  child: pod,
                ),
              // Settings: up from the bottom to the art's edge, over the rest.
              AnimatedPositioned(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                left: left,
                right: 0,
                top: menuLevel == null ? screen : menuTop,
                height: screen - menuTop,
                child: shown == null
                    ? const SizedBox()
                    : PhoneArtPage.column(
                        context,
                        left,
                        BlockSemantics(
                          blocking: menuLevel != null,
                          child: DecoratedBox(
                            // The page's ground, as the desktop's panel; only the
                            // rows fade as a level changes, never the page.
                            decoration: BoxDecoration(
                              color: c.ground,
                              boxShadow: [
                                if (!beside)
                                  const BoxShadow(
                                    color: Color(0x40000000),
                                    offset: Offset(0, -6),
                                    blurRadius: 24,
                                  ),
                              ],
                            ),
                            // Turning back upright from the player, the page is
                            // briefly sideways and this a sliver: laid out at a
                            // usable height and clipped, not crushed.
                            child: ClipRect(
                              child: OverflowBox(
                                alignment: Alignment.topCenter,
                                minHeight: 0,
                                maxHeight: math.max(screen - menuTop, 320),
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 160),
                                  child: PhoneSettingsPanel(
                                    key: ValueKey(shown),
                                    eyebrow: switch (shown) {
                                      DetailsLevel.root ||
                                      DetailsLevel.version => item.title,
                                      _ => 'Options',
                                    },
                                    title: shown.label,
                                    rows: menuRows(shown),
                                    onBack: _menuBack,
                                    onClose: () => openMenu(null),
                                  ),
                                ),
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
    );
    // Panels opened from anywhere on the page rise in the column too.
    return BesideArt(left: beside ? left : null, child: page);
  }

  /// The first screen, sideways: the desktop's.
  Widget _besideArt(
    BuildContext context,
    double left,
    Widget about,
    Widget pod,
  ) => SizedBox(
    height: MediaQuery.sizeOf(context).height,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: left, child: _art(context)),
        Expanded(
          child: PhoneArtPage.column(
            context,
            left,
            Builder(
              builder: (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: MediaQuery.paddingOf(context).top + 8),
                  // Scrolls by itself only when it's opened and too long.
                  Expanded(child: SingleChildScrollView(child: about)),
                  const SizedBox(height: phoneGap),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      phonePodSide(context),
                      0,
                      phonePodSide(context),
                      phoneFloor(context),
                    ),
                    child: picks == null
                        ? pod
                        : SizedBox(height: phonePodHeight(context)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  /// Choosing episodes to download: down to the seasons, under Back.
  Future<void> _pick() async {
    if (_seasons.isEmpty) await _load();
    if (!mounted) return;
    if (_seasons.isEmpty) return couldNotDownload(context);
    setState(() => picks ??= {});
    await WidgetsBinding.instance.endOfFrame;
    final row = _seasonsAt.currentContext?.findRenderObject();
    if (!mounted || row == null || !_scroll.hasClients) return;
    final to =
        (RenderAbstractViewport.of(row).getOffsetToReveal(row, 0).offset -
                MediaQuery.paddingOf(context).top -
                phoneBackRoom)
            .clamp(0.0, _scroll.position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) return _scroll.jumpTo(to);
    await _scroll.animateTo(
      to,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }
}

/// An episode: its still with your progress, "E1 · Seeds" and its length.
class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.jellyfin,
    required this.episode,
    required this.onTap,
    this.onHold,
    this.picked,
  });
  final Jellyfin jellyfin;
  final MediaItem episode;
  final VoidCallback onTap;
  final VoidCallback? onHold;

  /// Choosing episodes to download: whether this one is chosen.
  final bool? picked;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final progress = episode.progress;
    return PhoneTap(
      look: PhoneLook.art,
      label: spokenTile(
        'Episode ${episode.indexNumber ?? 'unknown'}, ${episode.name}',
        subtitle: [
          if (episode.runtime > Duration.zero)
            spokenTime(Duration(minutes: episode.runtime.inMinutes)),
          if (episode.played) 'watched',
          if (downloads.of(episode.id)?.done ?? false) 'downloaded',
        ].join(', '),
        progress: episode.played ? null : progress,
      ),
      selected: picked,
      onTap: onTap,
      onHold: onHold,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 6),
        child: Row(
          spacing: 12,
          children: [
            SizedBox(
              width: phoneTile(context, 128),
              height: phoneTile(context, 72),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PhoneArt(
                    jellyfin: jellyfin,
                    item: episode,
                    image: episode.wideImage,
                    width: phoneTile(context, 128),
                  ),
                  if (progress != null || episode.played)
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: FractionallySizedBox(
                        widthFactor: episode.played
                            ? 1
                            : progress!.clamp(0.0, 1.0),
                        child: Container(height: 3, color: c.accentSage),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    'E${episode.indexNumber ?? '?'} · ${episode.name}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: HonuPhoneText.body.copyWith(color: c.textPrimary),
                  ),
                  if (episode.runtime > Duration.zero)
                    Text(
                      shortLength(episode.runtime),
                      style: HonuPhoneText.meta.copyWith(color: c.textTertiary),
                    ),
                  if (episode.overview case final overview?
                      when phoneWide(context))
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: phoneReadingWidth,
                      ),
                      child: Text(
                        overview,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: HonuPhoneText.meta.copyWith(
                          fontFamily: HonuPhoneText.body.fontFamily,
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // One here (or coming) can't be chosen: it says so instead.
            ListenableBuilder(
              listenable: downloads,
              builder: (context, _) => picked != null && canPick(episode)
                  ? PickMark(picked!)
                  : SavedMark(episode.id, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

/// Someone in the cast: their picture square, as wide as a poster, their
/// name under it and who they play (two lines each at most).
class PhoneCastTile extends StatelessWidget {
  const PhoneCastTile({
    super.key,
    required this.jellyfin,
    required this.person,
  });
  final Jellyfin jellyfin;
  final ({String id, String name, String? role, String? imageTag}) person;

  /// Room for two lines of name and two of role.
  static double height(BuildContext context) =>
      phoneTile(context, 110) + 8 + textRoom(context, 72);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      width: phoneTile(context, 110),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox.square(
            dimension: phoneTile(context, 110),
            child: PhoneArtRim(
              child: person.imageTag == null
                  ? ColoredBox(color: c.surfaceGlass)
                  : HonuImage(
                      url: jellyfin.personImageUrl(
                        person.id,
                        person.imageTag!,
                        maxWidth: 450,
                      ),
                      headers: jellyfin.headers,
                      width: 450,
                      alignment: const Alignment(0, -0.6),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            person.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: HonuPhoneText.body.copyWith(
              fontSize: 13,
              color: c.textPrimary,
            ),
          ),
          if (person.role case final role? when role.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              role,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: HonuPhoneText.body.copyWith(
                fontSize: 12,
                color: c.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The desktop's two screens on a phone: from the top, a swipe goes to
/// [stop] (Friends at the top) and from there, up, back to the top; below
/// it the page scrolls freely, and a fling up stops at [stop] first. A long
/// description opened scrolls freely too, down to its end at [read] (a
/// swipe begun above it, [from], stops there); the next swipes go between
/// there and [stop]. Null [stop]: plain scrolling.
class _FriendsStop extends ScrollPhysics {
  const _FriendsStop({
    required this.stop,
    required this.read,
    required this.from,
    super.parent,
  });
  final double? stop;
  final double read;
  final double Function() from;

  @override
  _FriendsStop applyTo(ScrollPhysics? ancestor) => _FriendsStop(
    stop: stop,
    read: read,
    from: from,
    parent: buildParent(ancestor),
  );

  @override
  bool shouldUpdate(ScrollPhysics old) =>
      super.shouldUpdate(old) ||
      old is! _FriendsStop ||
      old.stop != stop ||
      old.read != read;

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final plain = super.createBallisticSimulation(position, velocity);
    final at = stop?.clamp(position.minScrollExtent, position.maxScrollExtent);
    if (at == null || at <= position.minScrollExtent) return plain;
    final x = position.pixels;
    final t = toleranceFor(position);
    // Out past either end: the platform's bounce back.
    if (x < position.minScrollExtent || x > position.maxScrollExtent) {
      return plain;
    }
    final top = math.max(position.minScrollExtent, read);
    // Reading: freely, a fling down only to the end.
    if (x < top - t.distance || (x <= top + t.distance && velocity < 0)) {
      if (velocity <= 0 || plain == null) return plain;
      return _StopAt(plain, top, down: true);
    }
    if (x < at - t.distance || (x <= at + t.distance && velocity < 0)) {
      // In the first screen: to Friends or the top (the description's
      // end), by the swipe's way
      // (a slow let-go: the nearer).
      final reading = from() < top - t.distance && x < (top + at) / 2;
      final to = reading
          ? top
          : velocity > t.velocity
          ? at
          : velocity < -t.velocity
          ? top
          : (x > (top + at) / 2 ? at : top);
      if ((to - x).abs() <= t.distance) return plain;
      return ScrollSpringSimulation(spring, x, to, velocity, tolerance: t);
    }
    // Below Friends: a fling up stops at Friends.
    if (velocity < 0 && plain != null) return _StopAt(plain, at);
    return plain;
  }
}

/// [inner], but ending at [end] when it would pass it going up (or [down]).
class _StopAt extends Simulation {
  _StopAt(this.inner, this.end, {this.down = false});
  final Simulation inner;
  final double end;
  final bool down;

  bool _past(double time) => down ? inner.x(time) >= end : inner.x(time) <= end;

  @override
  double x(double time) => _past(time) ? end : inner.x(time);

  @override
  double dx(double time) => _past(time) ? 0 : inner.dx(time);

  @override
  bool isDone(double time) => _past(time) || inner.isDone(time);
}

/// Who directed it; a name opens their page, as the cast's do.
class _DirectedBy extends StatelessWidget {
  const _DirectedBy({required this.jellyfin, required this.item});
  final Jellyfin jellyfin;
  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          HonuText.label('Directed by '),
          style: HonuPhoneText.meta.copyWith(color: c.textSecondary),
        ),
        for (final (i, p) in item.directors.take(2).indexed)
          TouchArea(
            reach: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
            child: PhoneTap(
              label: '${p.name}, director',
              onTap: () =>
                  openPhonePerson(context, jellyfin, p, job: 'Director'),
              child: Text(
                HonuText.label(i == 0 ? p.name : ' · ${p.name}'),
                style: HonuPhoneText.meta.copyWith(color: c.textPrimary),
              ),
            ),
          ),
      ],
    );
  }
}
