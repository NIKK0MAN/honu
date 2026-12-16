// Movie and series details on a phone (Figma M03, M04): the art across the
// top, then title, meta, who made it and the description; below the pod,
// friends, a series' season tabs and episodes, cast and More like this. The pod
// floats at the bottom: Play in the circle, favourite and the line
// ("2h 1m · 4K HDR", "S2 · E4 · 32 min") in the pill, tinted by the art.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../features/music/cover_tint.dart';
import '../features/playback/play.dart';
import '../ui/blurhash.dart';
import '../ui/logo.dart';
import '../ui/icons.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_friend.dart';
import 'phone_books.dart';
import '../core/downloads.dart';
import 'phone_downloads.dart';
import 'phone_menu.dart';
import 'phone_settings_panel.dart';
import '../core/session/settings.dart' show SubtitleSize;
import '../features/library/edit_item.dart' show canEditLibrary, libraryRows;
import '../features/onboarding/services.dart';
import '../features/player/find_subtitles.dart';
import '../features/player/player_page.dart'
    show honuDrawsSubtitle, videoQualities;
import '../ui/pod_menu.dart' show PodMenuRow;
import '../ui/sheet.dart' show PanelHost, SidePanel;
import '../features/social/reviews.dart';
import 'phone_person.dart';
import 'phone_ui.dart';

/// Opens [item]'s page: a book's, or a film's, series' or episode's.
void openPhoneItem(BuildContext context, Jellyfin jf, MediaItem item) =>
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => item.isBook
            ? PhoneBookDetails(jellyfin: jf, book: item)
            : PhoneDetails(jellyfin: jf, item: item),
      ),
    );

class PhoneDetails extends StatefulWidget {
  const PhoneDetails({super.key, required this.jellyfin, required this.item});
  final Jellyfin jellyfin;
  final MediaItem item;

  @override
  State<PhoneDetails> createState() => _PhoneDetailsState();
}

class _PhoneDetailsState extends State<PhoneDetails> {
  Jellyfin get _jf => widget.jellyfin;
  late MediaItem _item = widget.item;
  MediaItem? _next; // a series' next episode
  List<MediaItem> _seasons = [];
  String? _seasonId;
  List<MediaItem> _episodes = [];
  List<MediaItem> _similar = [];
  Color? _repaint;
  bool _more = false; // the whole description shows

  /// Choosing episodes to download (Figma M04b); null: not choosing.
  Set<String>? _picking;

  Color? get _tint => _repaint ?? blurHashColour(_item.artBlurHash);

  @override
  void initState() {
    super.initState();
    _load();
    canEditLibrary(_jf).then((ok) {
      if (ok && mounted) setState(() => _library = true);
    });
    canFindSubtitles(_jf).then((ok) {
      if (ok && mounted) setState(() => _canFind = true);
    });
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
        final seasons = await _jf.seasons(id);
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
            setState(() => _episodes = episodes);
          }
        }
      }
      if (item.isEpisode) return;
      final more = await _jf.similar(id);
      if (mounted) setState(() => _similar = more);
    } on Object {
      // Below the first page: what came stays.
    }
  }

  Future<void> _pickSeason(String id) async {
    setState(() => _seasonId = id);
    final episodes = await _jf.episodes(_item.id, id);
    if (mounted && _seasonId == id) setState(() => _episodes = episodes);
  }

  /// Friends' reviews (Honu Social); null: none (no plugin, an episode).
  Reviews? _reviews;

  Future<void> _loadReviews() async {
    if (_item.isEpisode || _item.isCollection) return;
    try {
      final r = await _jf.socialReviews(widget.item.id);
      if (mounted) setState(() => _reviews = r);
    } on JellyfinException {
      // No Honu Social on this server: no Friends section.
    }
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
    _load(); // positions and the next episode changed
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
    if (_item.remoteTrailer case final url?) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }
  }

  // Settings (as the desktop's details page): the open level, and the
  // tracks and version Play starts with.
  _Settings? _menu;
  _Settings? _menuWas; // shown while the panel goes down
  PlaybackSource? _source;
  String? _sourceId, _versionId;
  int? _audio, _subtitle;
  bool _library = false, _canFind = false;
  final _scroll = ScrollController();

  /// The first screen's height (art to episodes), once laid out: where
  /// Friends starts. A swipe goes between the top and there.
  final _first = GlobalKey();
  double? _firstHeight;

  void _measureFirst() {
    final h = _first.currentContext?.size?.height;
    if (h != null && h != _firstHeight && mounted) {
      setState(() => _firstHeight = h);
    }
  }

  /// Inside the page's [PanelHost]: sheets opened from here are panels.
  final _body = GlobalKey();
  BuildContext get _inner => _body.currentContext ?? context;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// What Play starts: the film, or a series' next episode.
  MediaItem? get _target => _item.isSeries ? _next : _item;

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

  void _openMenu(_Settings? menu) {
    if (menu != null) _menuWas = menu;
    // The art whole above the panel.
    if (menu != null && _scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
    setState(() => _menu = menu);
  }

  void _menuBack() =>
      _openMenu(_menu == _Settings.root ? null : _Settings.root);

  /// Find subtitles: once one is downloaded the server lists it a moment
  /// later; then it's chosen.
  Future<void> _findSubtitles() async {
    final target = _target;
    if (target == null) return;
    String key(MediaTrack t) => '${t.external}|${t.title}|${t.codec}';
    final before = [
      for (final t in _source?.subtitles ?? <MediaTrack>[]) key(t),
    ];
    if (!await findSubtitles(_inner, _jf, target, phoneSheet: false)) return;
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

  List<PodMenuRow> _libraryRows() =>
      _library ? libraryRows(_inner, _jf, _item, changed: _load) : const [];

  /// The desktop's rows for [menu].
  List<PodMenuRow> _menuRows(_Settings menu) {
    final versions = _item.versions;
    final version = _versionId ?? versions.firstOrNull?.id;
    if (menu == _Settings.version) {
      return [
        for (final v in versions)
          PodMenuRow(
            label: v.label,
            value: v.size ?? '',
            checked: v.id == version,
            onSelect: () {
              if (v.id != version) {
                setState(() {
                  _versionId = v.id;
                  _sourceId = null; // its own tracks: asked for again
                });
              }
              _openMenu(null);
            },
          ),
      ];
    }
    final s = _source;
    final settings = HonuServices.maybeOf(context)?.settings;
    if (menu == _Settings.root && s == null) return _libraryRows();
    if (s == null) return const [];
    String? name(List<MediaTrack> tracks, int? i) =>
        tracks.where((t) => t.index == i).firstOrNull?.name;
    final bitrate = settings?.maxBitrate(_jf.baseUrl);
    switch (menu) {
      case _Settings.version:
        return const []; // above
      case _Settings.root:
        final levels = [
          // The desktop's version line, as a row on a phone.
          if (versions.length > 1) _Settings.version,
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
                _Settings.version =>
                  versions.where((v) => v.id == version).firstOrNull?.label ??
                      '',
                _Settings.subtitles => name(s.subtitles, _subtitle) ?? 'Off',
                _Settings.audio => name(s.audio, _audio) ?? '',
                _Settings.subtitleStyle =>
                  settings?.subtitleStyle.size.label ?? '',
                _ => videoQualities[bitrate] ?? '',
              },
              heading: _library && l == levels.first ? 'Playback' : null,
              more: true,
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
            onSelect: () => pick(null),
          ),
          for (final t in s.subtitles)
            PodMenuRow(
              label: t.name,
              value: t.detail,
              checked: t.index == _subtitle,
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
              onSelect: () {
                settings?.setMaxBitrate(_jf.baseUrl, e.key);
                _openMenu(_Settings.root);
              },
            ),
        ];
    }
  }

  Future<void> _favourite() async {
    final on = !_item.isFavorite;
    setState(() => _item.setUserData(favorite: on));
    try {
      await _jf.setFavorite(_item.id, on);
    } on JellyfinException {
      if (mounted) setState(() => _item.setUserData(favorite: !on));
    }
  }

  static String _length(Duration d) =>
      d.inHours > 0 ? '${d.inHours}h ${d.inMinutes % 60}m' : '${d.inMinutes}m';

  String get _podLine {
    final item = _item;
    if (item.isSeries) {
      final next = _next;
      return next == null
          ? ''
          : [
              'S${next.parentIndexNumber} · E${next.indexNumber}',
              if (next.runtime > Duration.zero) '${next.runtime.inMinutes} min',
            ].join(' · ');
    }
    final left = item.runtime - item.position;
    return [
      if (item.progress != null && left > Duration.zero)
        '${_length(left)} left'
      else if (item.runtime > Duration.zero)
        _length(item.runtime),
      ?item.videoLabel,
    ].join(' · ');
  }

  // The page's ground in the art's colour, as the desktop's details page
  // (the settings panel takes it too).
  @override
  Widget build(BuildContext context) => ArtGround(tint: _tint, builder: _page);

  Widget _page(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureFirst());
    final c = context.colors;
    final item = _item;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final art = item.backdrop ?? item.poster;
    final meta = [
      ?item.years,
      ?item.officialRating,
      if (item.rating != null) '${item.rating!.toStringAsFixed(1)}★',
      ?item.genres.firstOrNull,
    ];
    final cast = item.cast.take(12).toList();
    final screen = MediaQuery.sizeOf(context).height;
    final artBottom = 420 + top;
    final shown = _menu ?? _menuWas;
    // Back (the system's) goes back a level first, as the panel's chevron.
    return PopScope(
      canPop: _menu == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _menuBack();
      },
      // The desktop's own panels (Find subtitles, Library) rise from the
      // art's edge, as Settings does.
      child: PanelHost(
        covered: _menu != null,
        top: artBottom,
        child: Scaffold(
          key: _body,
          body: Stack(
            children: [
              ListView(
                controller: _scroll,
                physics: _FriendsStop(
                  // Friends' heading just under the back button.
                  stop: _firstHeight == null || _firstHeight! > screen + 1
                      ? null
                      : _firstHeight,
                  parent: ScrollConfiguration.of(context)
                      .getScrollPhysics(context),
                ),
                padding: EdgeInsets.only(bottom: 140 + bottom),
                children: [
                  // The first screen: art, title and about (a film and a show alike);
                  // Friends and the rest start below the pod.
                  ConstrainedBox(
                    key: _first,
                    constraints: BoxConstraints(
                      minHeight: screen - (bottom > 0 ? bottom : 16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PhoneArtTap(
                          child: SizedBox(
                            height: 420 + top, // as tall as the Home hero, with a hard edge
                            child: art == null
                                ? ColoredBox(color: _tint ?? c.surfaceGlass)
                                : HonuImage(
                                    url: _jf.imageUrl(art, maxWidth: 1600),
                                    headers: _jf.headers,
                                    width: 1600,
                                    blurHash: item.blurHash(art),
                                  ),
                          ),
                        ),
                        Padding(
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
                                    width: 280,
                                    height: 88,
                                    alignment: Alignment.centerLeft,
                                    fallback: Text(
                                      item.title,
                                      style: HonuPhoneText.title.copyWith(
                                        color: c.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                                _ => Text(
                                  item.title,
                                  style: HonuPhoneText.title.copyWith(
                                    color: c.textPrimary,
                                  ),
                                ),
                              },
                              if (item.isEpisode)
                                Text(
                                  '${item.episodeLine}',
                                  style: HonuPhoneText.body.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                              const SizedBox(height: 6),
                              if (meta.isNotEmpty)
                                Text(
                                  HonuText.label(meta.join(' · ')),
                                  style: HonuPhoneText.meta.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                              if (item.directors.isNotEmpty)
                                Text(
                                  HonuText.label(
                                    'Directed by ${item.directors.first}',
                                  ),
                                  style: HonuPhoneText.meta.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                              if (item.overview case final overview?) ...[
                                const SizedBox(height: 16),
                                GestureDetector(
                                  onTap: () => setState(() => _more = !_more),
                                  child: Text(
                                    overview,
                                    maxLines: _more ? null : 4,
                                    overflow: _more
                                        ? null
                                        : TextOverflow.ellipsis,
                                    style: HonuPhoneText.body.copyWith(
                                      height: 1.45,
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  // The second screen: at least as tall as the phone
                  // under the back button, so Friends can reach the top.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: screen - 140 - bottom,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Under the clock and back button at Friends' stop:
                        // the page's ground, none of the first screen.
                        SizedBox(height: top + 48),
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
                          Row(
                            children: [
                              Flexible(
                                child: PhoneTabsPill(
                                  tabs: [
                                    for (final s in _seasons) (s.id, s.name),
                                  ],
                                  chosen: _seasonId,
                                  onChoose: _pickSeason,
                                ),
                              ),
                              if (_picking != null)
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => setState(() => _picking = null),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      0,
                                      10,
                                      24,
                                      10,
                                    ),
                                    child: Text(
                                      'Cancel',
                                      style: HonuPhoneText.body.copyWith(
                                        color: c.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          for (final e in _episodes)
                            _EpisodeRow(
                              jellyfin: _jf,
                              episode: e,
                              picked: _picking?.contains(e.id),
                              onHold: _picking == null
                                  ? () => showPhoneItemMenu(
                                      context,
                                      _jf,
                                      e,
                                      onChanged: () => setState(() {}),
                                    )
                                  : null,
                              onTap: _picking == null
                                  ? () => _play(e)
                                  : () => setState(
                                      () => _picking!.contains(e.id)
                                          ? _picking!.remove(e.id)
                                          : _picking!.add(e.id),
                                    ),
                            ),
                        ],
                        if (cast.isNotEmpty) ...[
                          const PhoneHeading('Cast'),
                          SizedBox(
                            height: 160,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              itemCount: cast.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 12),
                              itemBuilder: (_, i) => GestureDetector(
                                onTap: () =>
                                    openPhonePerson(context, _jf, cast[i]),
                                child: _Person(jellyfin: _jf, person: cast[i]),
                              ),
                            ),
                          ),
                        ],
                        if (_similar.isNotEmpty) ...[
                          const PhoneHeading('More like this'),
                          SizedBox(
                            height: 222,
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
                                return GestureDetector(
                                  onTap: () => openPhoneItem(context, _jf, s),
                                  onLongPress: () =>
                                      showPhoneHoldMenu(context, _jf, s),
                                  child: PhonePoster(
                                    jellyfin: _jf,
                                    item: s,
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
              // Back stays over Friends and below, even with the art
              // tapped bare: it fades back in past halfway there.
              ListenableBuilder(
                listenable: _scroll,
                builder: (context, _) => PhoneBackButton(
                  tint: _tint,
                  always:
                      _scroll.hasClients &&
                      _scroll.offset > (_firstHeight ?? screen) / 2,
                ),
              ),
              if (_picking case final picked?)
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: bottom > 0 ? bottom : 16,
                  child: PhoneButton(
                    lit: true,
                    label: picked.isEmpty
                        ? 'Choose episodes'
                        : 'Download ${picked.length} '
                              'episode${picked.length == 1 ? '' : 's'}',
                    onPressed: picked.isEmpty
                        ? null
                        : () {
                            downloads.add(_jf, [
                              for (final e in _episodes)
                                if (picked.contains(e.id)) e,
                            ]);
                            setState(() => _picking = null);
                          },
                  ),
                )
              else
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: bottom > 0 ? bottom : 16,
                  child: LayoutBuilder(
                    builder: (context, box) => PhonePod(
                      width: box.maxWidth,
                      nest: true,
                      pod: HonuPod(
                        tint: _tint,
                        circle: PodCircleButton(
                          icon: HonuIcons.play,
                          semanticLabel: item.progress != null
                              ? 'Resume'
                              : 'Play',
                          onPressed: () => _play(item),
                        ),
                        content: Row(
                          spacing: 8,
                          children: [
                            if (item.hasLocalTrailer ||
                                item.remoteTrailer != null)
                              PodButton(
                                icon: HonuIcons.film,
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
                                child: Text(
                                  HonuText.label(_podLine),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: HonuText.labelStyle.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                            PhoneDownloadButton(
                              jellyfin: _jf,
                              items: item.isSeries ? const [] : [item],
                              // A series: choose the episodes first.
                              onPressed: item.isSeries
                                  ? () => setState(() => _picking = {})
                                  : null,
                            ),
                            PodButton(
                              icon: HonuIcons.settings,
                              semanticLabel: 'Settings',
                              selected: _menu != null,
                              onPressed: _settings,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              // Settings: up from the bottom to the art's edge, over the rest.
              AnimatedPositioned(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                left: 0,
                right: 0,
                top: _menu == null ? screen : artBottom,
                height: screen - artBottom,
                child: shown == null
                    ? const SizedBox()
                    : DecoratedBox(
                        // The page's ground, as the desktop's panel; only the
                        // rows fade as a level changes, never the page.
                        decoration: BoxDecoration(
                          color: c.ground,
                          boxShadow: const [
                            BoxShadow(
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
                            maxHeight: math.max(screen - artBottom, 320),
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 160),
                              child: PhoneSettingsPanel(
                                key: ValueKey(shown),
                                tint: _tint,
                                eyebrow: switch (shown) {
                                  _Settings.root ||
                                  _Settings.version => item.title,
                                  _ => 'Settings',
                                },
                                title: shown.label,
                                rows: _menuRows(shown),
                                onBack: _menuBack,
                                onClose: () => _openMenu(null),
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
  }
}

/// Figma M04: tabs (a series' seasons, the Downloads filter) in a plastic
/// pill, the chosen one raised.
class PhoneTabsPill extends StatelessWidget {
  const PhoneTabsPill({
    super.key,
    required this.tabs,
    required this.chosen,
    required this.onChoose,
    this.fill = false,
  });
  final List<(String, String)> tabs; // id, label
  final String? chosen;
  final ValueChanged<String> onChoose;

  /// Across the page's margins, the tabs sharing it (Music's five), instead
  /// of as wide as its labels (scrolling past the edge when too wide).
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pill = Stack(
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) =>
                PhonePlastic(size: box.biggest, blur: false),
          ),
        ),
        Padding(
          // As tall as the search bar and tab bar (52), the chosen
          // tab inset as their faces are.
          padding: const EdgeInsets.all((phoneControl - phoneControlFace) / 2),
          child: Row(
            children: [for (final (id, name) in tabs) _tab(c, id, name)],
          ),
        ),
      ],
    );
    return fill
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: pill,
          )
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: IntrinsicWidth(child: pill),
          );
  }

  Widget _tab(HonuColors c, String id, String name) {
    final tab = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChoose(id),
      child: SizedBox(
        height: phoneControlFace,
        child: () {
          final label = Container(
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(horizontal: fill ? 4 : 16),
            child: Text(
              maxLines: 1,
              softWrap: false,
              name,
              style:
                  (id == chosen ? HonuPhoneText.bodyMedium : HonuPhoneText.body)
                      .copyWith(
                        fontSize: 13,
                        color: id == chosen ? c.textPrimary : c.textSecondary,
                      ),
            ),
          );
          return id == chosen ? PhoneFace(child: label) : label;
        }(),
      ),
    );
    return fill ? Expanded(child: tab) : tab;
  }
}

/// An episode: its still with your progress, "E1 · Seeds" and its length.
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onHold,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 6),
        child: Row(
          spacing: 12,
          children: [
            SizedBox(
              width: 128,
              height: 72,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PhoneArt(
                    jellyfin: jellyfin,
                    item: episode,
                    image: episode.wideImage,
                    width: 128,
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
                      '${episode.runtime.inMinutes} min',
                      style: HonuPhoneText.meta.copyWith(color: c.textTertiary),
                    ),
                ],
              ),
            ),
            if (picked case final on?)
              // Cream with a tick when chosen, an empty ring otherwise.
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on ? c.textPrimary : null,
                  border: on
                      ? null
                      : Border.all(color: c.textSecondary, width: 1.5),
                ),
                child: on
                    ? Center(
                        child: HonuIcon(
                          HonuIcons.check,
                          size: 16,
                          color: c.focusOn,
                        ),
                      )
                    : null,
              )
            else
              ListenableBuilder(
                listenable: downloads,
                builder: (context, _) => switch (downloads.of(episode.id)) {
                  null => const SizedBox(),
                  final d => HonuIcon(
                    HonuIcons.download,
                    size: 18,
                    color: d.done ? c.accentSage : c.textTertiary,
                  ),
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// A cast member: their photo in a circle, their name under it.
/// Someone in the cast: their picture square, as wide as a poster, and
/// their name under it.
class _Person extends StatelessWidget {
  const _Person({required this.jellyfin, required this.person});
  final Jellyfin jellyfin;
  final ({String id, String name, String? role, String? imageTag}) person;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      width: 110,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          SizedBox.square(
            dimension: 110,
            child: person.imageTag == null
                ? ColoredBox(color: c.surfaceGlass)
                : HonuImage(
                    url: jellyfin.personImageUrl(
                      person.id,
                      person.imageTag!,
                      maxWidth: 330,
                    ),
                    headers: jellyfin.headers,
                    width: 330,
                    alignment: const Alignment(0, -0.6),
                  ),
          ),
          Text(
            person.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: HonuPhoneText.body.copyWith(
              fontSize: 13,
              color: c.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// The desktop's two screens on a phone: from the top, a swipe goes to
/// [stop] (Friends at the top) and from there, up, back to the top; below
/// it the page scrolls freely, and a fling up stops at [stop] first. Null
/// [stop]: plain scrolling (a long first screen, a series' episodes).
class _FriendsStop extends ScrollPhysics {
  const _FriendsStop({required this.stop, super.parent});
  final double? stop;

  @override
  _FriendsStop applyTo(ScrollPhysics? ancestor) =>
      _FriendsStop(stop: stop, parent: buildParent(ancestor));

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
    if (x < at - t.distance || (x <= at + t.distance && velocity < 0)) {
      // In the first screen: to Friends or the top, by the swipe's way
      // (a slow let-go: the nearer).
      final to = velocity > t.velocity
          ? at
          : velocity < -t.velocity
          ? position.minScrollExtent
          : (x > at / 2 ? at : position.minScrollExtent);
      if ((to - x).abs() <= t.distance) return plain;
      return ScrollSpringSimulation(spring, x, to, velocity, tolerance: t);
    }
    // Below Friends: a fling up stops at Friends.
    if (velocity < 0 && plain != null) return _StopAt(plain, at);
    return plain;
  }
}

/// [inner], but ending at [floor] when it would pass it going up.
class _StopAt extends Simulation {
  _StopAt(this.inner, this.floor);
  final Simulation inner;
  final double floor;

  @override
  double x(double time) => math.max(inner.x(time), floor);

  @override
  double dx(double time) => inner.x(time) <= floor ? 0 : inner.dx(time);

  @override
  bool isDone(double time) => inner.x(time) <= floor || inner.isDone(time);
}
