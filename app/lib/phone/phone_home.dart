// Phone Home (Figma M01): a hero of suggestions you swipe through (art
// fading into the ground, title, meta, page dots), then rows: Continue
// watching and Next up as wide cards with progress, Recently added as
// posters.
import 'dart:math' show max, min;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show Drag;

import '../ui/reload_on_save.dart';
import '../ui/logo.dart';

import '../core/image_store.dart' show serverImage;
import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/session/settings.dart';
import '../ui/blurhash.dart';
import '../ui/layout.dart' show layoutJustChanged, podSize;
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_friend.dart';
import 'phone_album.dart' show openPhoneAlbum;
import 'phone_details.dart';
import 'phone_menu.dart';
import '../features/home/signed_in.dart' show HomePlace;
import '../features/onboarding/services.dart';
import '../features/settings/settings_page.dart';
import '../core/updates.dart' show storeBuild;
import '../features/social/presence.dart';
import '../features/social/social.dart';
import 'phone_downloads.dart';
import 'phone_shell.dart' show PhoneNavButton;
import 'phone_sort_sheet.dart' show PhoneTint;
import 'phone_ui.dart';

class PhoneHome extends StatefulWidget {
  const PhoneHome({
    super.key,
    required this.jellyfin,
    this.onSection,
    this.place,
  });

  /// Kept as a computer's window changes the layout.
  final HomePlace? place;
  final Jellyfin jellyfin;

  /// A Recently added heading tapped: its library's section (movies,
  /// tvshows).
  final ValueChanged<String>? onSection;

  @override
  State<PhoneHome> createState() => _PhoneHomeState();
}

typedef _Row = ({
  String title,
  List<MediaItem> items,
  bool wide,
  String? section,
});

class _PhoneHomeState extends State<PhoneHome> with ReloadOnSave {
  @override
  void reloadSaved() => _load();
  @override
  VoidCallback get reloadWatched => _watched;

  /// Continue watching and Next up as they are now.
  Future<void> _watched() async {
    try {
      final r = await Future.wait([_jf.continueWatching(), _jf.nextUp()]);
      if (mounted) setState(() => _setRows(r[0], r[1]));
    } on JellyfinException {
      // What's here stays.
    }
  }

  void _setRows(List<MediaItem> resume, List<MediaItem> next) {
    _resume = resume;
    // Next up without what's already in Continue watching.
    final resumed = {for (final i in resume) i.seriesId ?? i.id};
    _nextUp = [
      for (final i in next)
        if (!resumed.contains(i.seriesId ?? i.id)) i,
    ];
  }

  Jellyfin get _jf => widget.jellyfin;
  List<MediaItem> _suggested = [];
  List<MediaItem> get _hero =>
      _suggested.where((i) => _heroArt(i) != null).take(6).toList();
  int _heroIndex = 0;
  // The slide shown, kept with its title and dots when the hero rebuilds.
  // Starts far along so it loops both ways: 6000 is a whole number of
  // rounds for any slide count up to 6 (the hero's most).
  // (A computer's window that got narrow: on the one that was showing.)
  late final _heroPage = PageController(initialPage: 6000 + _heroIndex);
  List<MediaItem> _resume = [], _nextUp = [], _friendItems = [];
  List<_Row> _latestRows = [];
  bool _loaded = false;

  List<_Row> get _rows => <_Row>[
    (title: 'Continue watching', items: _resume, wide: true, section: null),
    (title: 'Next up', items: _nextUp, wide: true, section: null),
    (title: _friendsTitle, items: _friendItems, wide: false, section: null),
    ..._latestRows,
  ].where((row) => row.items.isNotEmpty).toList();

  /// Friends are watching (as the desktop's Home): who watched each.
  static const _friendsTitle = 'Friends are watching';
  Map<String, List<String>> _watchers = const {};

  /// Your status pod (or a friend's) is open: the page under it waits.
  bool _pod = false;
  final _presence = GlobalKey<PresenceState>();
  final _scroll = ScrollController();
  Drag? _drag; // a scroll that started by closing the pod

  @override
  void dispose() {
    _settings.removeListener(_heroChanged);
    _scroll.dispose();
    _heroPage.dispose();
    super.dispose();
  }

  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _settings.addListener(_heroChanged);
    _load();
  }

  late final HonuSettings _settings = HonuServices.of(context).settings;

  /// Settings › Home artwork: whole posters (no logos) or backdrops.
  late bool _posters = _settings.homeArt == HomeArt.poster;

  /// An iPad is wider than a poster is tall enough for: always backdrops.
  bool _wide = false;
  bool get _posterHero => _posters && !_wide;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _wide = phoneWide(context);
  }

  void _heroChanged() {
    final poster = _settings.homeArt == HomeArt.poster;
    if (poster != _posters) setState(() => _posters = poster);
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    // What's seen first (the hero, Continue watching, Next up) shows as
    // soon as it's here; the rows under it follow as they come.
    final latest = _latest(), friends = _friends();
    final suggestions = _jf.suggestions();
    // The hero's first picture starts downloading as soon as it's known,
    // not once Continue watching and Next up (often slow) are here too.
    suggestions.then((s) {
      final first = s.where((i) => _heroArt(i) != null).firstOrNull;
      if (first != null && mounted) {
        precacheImage(_heroImage(first), context).ignore();
      }
    }, onError: (Object _) {});
    try {
      final r = await Future.wait([
        suggestions,
        _jf.continueWatching(),
        _jf.nextUp(),
      ]);
      if (!mounted) return;
      setState(() {
        _suggested = r[0];
        if (!_loaded && layoutJustChanged) {
          _heroIndex = max(
            0,
            _hero.indexWhere((i) => i.id == widget.place?.hero),
          );
        }
        _setRows(r[1], r[2]);
        _loaded = true;
      });
      // Every slide's logo loads now, not when it's swiped to.
      for (final slide in _posterHero ? const <MediaItem>[] : _hero) {
        if (slide.logo case final logo?) {
          precacheImage(
            serverImage(_jf.imageUrl(logo, maxWidth: 900), _jf.headers),
            context,
          ).ignore();
        }
      }
      // The server answers: downloads cut off carry on.
      downloads.resume(_jf);
    } on JellyfinException {
      if (mounted) setState(() => _failed = true);
      return;
    }
    final rows = await latest;
    if (mounted && rows != null) setState(() => _latestRows = rows);
    final watched = await friends;
    if (mounted && watched != null) {
      setState(() {
        _watchers = watched.$1;
        _friendItems = watched.$2;
      });
    }
  }

  /// Recently added, a row for each library shown; null: not now.
  Future<List<_Row>?> _latest() async {
    try {
      final libraries = await _jf.libraries();
      final shown = shownLibraries(libraries);
      final items = await Future.wait([
        for (final l in shown)
          l.collectionType == 'music'
              ? _jf.latestAlbums(l.id)
              : _jf.latest(l.id, people: l.collectionType == 'books'),
      ]);
      return [
        for (final (i, l) in shown.indexed)
          (
            title: 'Recently added · ${l.name}',
            items: items[i],
            wide: false,
            section: l.collectionType,
          ),
      ];
    } on JellyfinException {
      return null;
    }
  }

  /// What friends watched lately, when Honu Social's on the server.
  Future<(Map<String, List<String>>, List<MediaItem>)?> _friends() async {
    if (storeBuild) await Social.current?.ready;
    if (Social.current?.tooOld ?? false) return null;
    try {
      final recent = await _jf.socialRecent();
      final items = await _jf.itemsById([for (final f in recent) f.itemId]);
      return ({for (final f in recent) f.itemId: f.userIds}, items);
    } on JellyfinException {
      return null; // no Honu Social: no row
    }
  }

  // Offline Home is always the offline page (Figma M25c): its friends and
  // rows need the server. Back online the shell builds it afresh.
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _jf.reachable,
    builder: (context, online, _) {
      if (online && !_failed) return _page(context);
      // The page goes, and an open pod with it, which never says it closed.
      _pod = false;
      _drag = null;
      // The message sits in the middle of the screen; the nav button stays top left.
      return Stack(
        children: [
          Center(
            // Balances PhoneOffline's 24 top padding so it sits mid-screen.
            child: Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: PhoneOffline(
                jellyfin: _jf,
                onRetry: online ? _load : null,
                text: online
                    ? 'The server answered, but Home didn’t load. It may '
                          'still be starting.'
                    : 'Home needs your server. What you’ve downloaded '
                          'is in Downloads.',
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: _search(),
            ),
          ),
        ],
      );
    },
  );

  Widget _page(BuildContext context) {
    final c = context.colors;
    if (!_loaded) return const Center(child: PhoneLoading());
    return Stack(
      children: [
        PhoneRefresh(
          onRefresh: _load,
          child: ListView(
            controller: _scroll,
            physics: _pod ? const NeverScrollableScrollPhysics() : null,
            padding: EdgeInsets.zero,
            children: [
              if (_hero.isNotEmpty)
                _heroView(c)
              else
                // No hero: Search alone at the top.
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    24,
                    MediaQuery.paddingOf(context).top + 8,
                    0,
                    12,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _search(),
                  ),
                ),
              for (final row in _rows) ...[
                PhoneHeading(
                  row.title,
                  onTap: row.section == null || widget.onSection == null
                      ? null
                      : () => widget.onSection!(row.section!),
                ),
                SizedBox(
                  height: row.wide
                      ? phoneTile(context, 124) + 8 + textRoom(context, 28)
                      : row.section == 'music'
                      ? PhoneHomePoster.albumHeight(context)
                      : row.section == 'books'
                      ? PhoneHomePoster.bookHeight(context)
                      : row.title == _friendsTitle
                      // Who watched, under the title.
                      ? phoneTile(context, 165) +
                            8 +
                            textRoom(context, 65 + phoneTitleLine)
                      : phoneTile(context, 165) + 8 + textRoom(context, 37),
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    itemCount: row.items.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, i) => OfflineDim(
                      jellyfin: _jf,
                      item: row.items[i],
                      child: PhoneTap(
                        look: PhoneLook.art,
                        label: spokenItem(row.items[i]),
                        onTap: () => row.items[i].isAlbum
                            ? openPhoneAlbum(context, _jf, row.items[i])
                            : openPhoneItem(context, _jf, row.items[i]),
                        onHold: () =>
                            showPhoneHoldMenu(context, _jf, row.items[i]),
                        child: row.wide
                            ? _WideCard(jellyfin: _jf, item: row.items[i])
                            : PhoneHomePoster(
                                jellyfin: _jf,
                                item: row.items[i],
                                square: row.section == 'music',
                                watchers: row.title == _friendsTitle
                                    ? _watchers[row.items[i].id]
                                    : null,
                              ),
                      ),
                    ),
                  ),
                ),
              ],
              const PhoneShellRoom(),
            ],
          ),
        ),
        const PhoneClockShade(),
        // A tap or scroll below the open pod closes it (Presence handles the rest
        // of its own box). It stays until that scroll's finger lifts: gone
        // sooner, the page would stop following it.
        if (_pod || _drag != null)
          Positioned.fill(
            top:
                PhonePresence.below(
                  context,
                  MediaQuery.paddingOf(context).top + 8,
                ) -
                (_scroll.hasClients ? _scroll.offset : 0),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // Presence's own Close is the one read out.
              excludeFromSemantics: true,
              onTap: () => _presence.currentState?.back(),
              // A scroll there closes it and scrolls the page.
              onVerticalDragStart: (d) {
                _presence.currentState?.back();
                _drag = _scroll.position.drag(d, () {});
              },
              onVerticalDragUpdate: (d) => _drag?.update(d),
              onVerticalDragEnd: (d) => setState(() {
                _drag?.end(d);
                _drag = null;
              }),
              // iOS took the finger: as let go.
              onVerticalDragCancel: () => setState(() {
                _drag?.cancel();
                _drag = null;
              }),
            ),
          ),
      ],
    );
  }

  Widget _presenceBox(Social social, double top) => PhonePresence.at(
    context,
    jellyfin: _jf,
    social: social,
    key: _presence,
    rowTop: top + 8,
    onPodChanged: (open) => setState(() => _pod = open),
    onPodClosed: () => setState(() {}), // ☰ comes back
  );

  // The ☰ menu, search in it, in the hero's colour.
  Widget _search() => PhoneTint(
    tint: _hero.isEmpty
        ? null
        : blurHashColour(_hero[_heroIndex % _hero.length].artBlurHash),
    child: const PhoneNavButton(),
  );

  // Jellyfin can only shrink a picture whole, never crop it, and a sharp
  // hero (its height on a 3x phone) needs ~2560 wide: 1600 is already less.
  // A poster fits the screen's width: 1320 is the widest iPhone's.
  int get _heroWidth => _posterHero ? 1320 : 1600;

  (String, String, String)? _heroArt(MediaItem slide) =>
      _posterHero ? slide.poster : slide.backdrop;
  double _posterRatio(MediaItem slide) =>
      (slide.raw['PrimaryImageAspectRatio'] as num?)?.toDouble() ?? 2 / 3;

  String _heroUrl(MediaItem slide) =>
      _jf.imageUrl(_heroArt(slide)!, maxWidth: _heroWidth);

  /// The slide's picture as [HonuImage] loads it (the same cache entry).
  ImageProvider _heroImage(MediaItem slide) => ResizeImage.resizeIfNeeded(
    _heroWidth,
    null,
    serverImage(_heroUrl(slide), _jf.headers),
  );

  Widget _heroView(HonuColors c) {
    final top = MediaQuery.paddingOf(context).top;
    final n = _hero.length;
    final item = _hero[_heroIndex % n];
    // Art fades into the ground at the bottom (two stops).
    final fade = IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment(0, _posterHero ? 0.85 : -0.1),
            end: Alignment.bottomCenter,
            colors: [c.ground.withValues(alpha: 0), c.ground],
          ),
        ),
      ),
    );
    return SizedBox(
      // Posters: room for the tallest at full width, so none is cropped.
      height: _posterHero
          ? MediaQuery.sizeOf(context).width /
                    _hero.map(_posterRatio).reduce(min) +
                18 // the dots, under the poster
          : phoneArtHeight(context) + top,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Endless: past the last slide comes the first again, and back.
          PageView.builder(
            // The slides either side are built (their pictures loading)
            // before they're swiped to.
            allowImplicitScrolling: true,
            itemCount: n > 1 ? null : 1,
            controller: _heroPage,
            onPageChanged: (i) => setState(() {
              _heroIndex = i % n;
              widget.place?.hero = _hero[_heroIndex].id;
            }),
            itemBuilder: (_, i) {
              final slide = _hero[i % n];
              final art = HonuImage(
                url: _heroUrl(slide),
                headers: _jf.headers,
                width: _heroWidth,
                blurHash: slide.blurHash(_heroArt(slide)),
              );
              // Only the slide that shows: Tab would go round them for ever.
              return ExcludeFocus(
                excluding: i % n != _heroIndex % n,
                child: OfflineDim(
                  jellyfin: _jf,
                  item: slide,
                  child: PhoneTap(
                    label: '${slide.title}, suggested, ${i % n + 1} of $n',
                    onTap: () => openPhoneItem(context, _jf, slide),
                    onHold: () => showPhoneHoldMenu(context, _jf, slide),
                    child: _posterHero
                        ? Align(
                            alignment: Alignment.topCenter,
                            child: AspectRatio(
                              aspectRatio: _posterRatio(slide),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [art, fade],
                              ),
                            ),
                          )
                        : art,
                  ),
                ),
              );
            },
          ),
          if (!_posterHero) fade,
          // Search (Figma M01): top left, under the status bar; the
          // status pod covers it (M01b).
          Positioned(
            left: 24,
            top: top + 8,
            // Back once the pod has fully closed. Asked of the pod itself:
            // scrolled away mid-close, it's gone and never says so.
            child: Builder(
              builder: (context) {
                final hidden =
                    _pod || (_presence.currentState?.statusOpen ?? false);
                return IgnorePointer(
                  ignoring: hidden,
                  child: AnimatedOpacity(
                    opacity: hidden ? 0 : 1,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 150),
                    child: _search(),
                  ),
                );
              },
            ),
          ),
          if (Social.current case final social?) _presenceBox(social, top),
          Positioned(
            left: 24,
            right: 24,
            bottom: _posterHero ? 0 : 12,
            // The picture says the title.
            child: ExcludeSemantics(
              child: IgnorePointer(
                // The title (its logo) centred, the slide dots under it.
                child: Column(
                  spacing: 20,
                  children: [
                    if (!_posterHero)
                      switch (item.logo) {
                        final logo? => HonuLogo(
                          key: ValueKey(item.id),
                          url: _jf.imageUrl(logo, maxWidth: 900),
                          headers: _jf.headers,
                          width: 300,
                          height: 112,
                          alignment: Alignment.bottomCenter,
                          fallback: Text(
                            item.title,
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: HonuPhoneText.title.copyWith(
                              fontSize: 38,
                              height: 1.05,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        null => Text(
                          item.title,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: HonuPhoneText.title.copyWith(
                            fontSize: 38,
                            height: 1.05,
                            color: c.textPrimary,
                          ),
                        ),
                      },
                    if (n > 1)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 6,
                        children: [
                          for (var i = 0; i < n; i++)
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: i == _heroIndex % n
                                    ? c.textPrimary
                                    : c.textTertiary,
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Figma M01 "Continue watching": wide art with a sage progress line, the
/// title and S1 · E4 under it.
class _WideCard extends StatelessWidget {
  const _WideCard({required this.jellyfin, required this.item});
  final Jellyfin jellyfin;
  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final progress = item.progress;
    final episode = item.isEpisode
        ? 'S${item.parentIndexNumber ?? '?'} · E${item.indexNumber ?? '?'}'
        : null;
    return SizedBox(
      width: phoneTile(context, 220),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: phoneTile(context, 124),
            child: Stack(
              fit: StackFit.expand,
              children: [
                PhoneArt(
                  jellyfin: jellyfin,
                  item: item,
                  image: item.wideImage,
                  width: phoneTile(context, 220),
                ),
                if (progress != null)
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: FractionallySizedBox(
                      widthFactor: progress.clamp(0.0, 1.0),
                      child: Container(height: 3, color: c.accentSage),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: HonuPhoneText.body.copyWith(
                    fontSize: 13,
                    color: c.textPrimary,
                  ),
                ),
              ),
              if (episode != null)
                Text(
                  episode,
                  style: HonuPhoneText.label.copyWith(
                    letterSpacing: 0,
                    color: c.textTertiary,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A poster with its title under it (Recently added), and an album's artist
/// or a book's author.
class PhoneHomePoster extends StatelessWidget {
  const PhoneHomePoster({
    super.key,
    required this.jellyfin,
    required this.item,
    this.square = false,
    this.watchers,
  });
  final Jellyfin jellyfin;
  final MediaItem item;

  /// Friends who watched it (their ids): their faces and name under the
  /// title, clear of the art.
  final List<String>? watchers;

  /// An album's cover: square, the size it is in Music.
  final bool square;

  /// Its cover, two lines of title and the artist.
  static double albumHeight(BuildContext context) =>
      phoneTile(context, 112) + 8 + textRoom(context, 54);

  /// Its cover, two lines of title and the author.
  static double bookHeight(BuildContext context) =>
      phoneTile(context, 165) + 8 + textRoom(context, 54);

  @override
  Widget build(BuildContext context) => SizedBox(
    width: phoneTile(context, square ? 112 : 110),
    child: Column(
      children: [
        SizedBox(
          width: phoneTile(context, square ? 112 : 110),
          height: phoneTile(context, square ? 112 : 165),
          child: PhoneArt(
            jellyfin: jellyfin,
            item: item,
            image: square ? item.cover : item.poster,
            width: phoneTile(context, square ? 112 : 110),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: HonuPhoneText.body.copyWith(
            fontSize: 13,
            color: context.colors.textPrimary,
          ),
        ),
        if ((item.isAlbum
                ? item.artist
                : item.isBook
                ? item.author
                : null)
            case final by?) ...[
          const SizedBox(height: 2),
          Text(
            by,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: HonuPhoneText.label.copyWith(
              letterSpacing: 0,
              color: context.colors.textTertiary,
            ),
          ),
        ],
        if (watchers case final ids? when ids.isNotEmpty)
          Expanded(
            child: PhoneWatchedBy(jellyfin: jellyfin, item: item, ids: ids),
          ),
      ],
    ),
  );
}

/// Friends and you, top right (Figma M01): the desktop's beads and status
/// pod (M01b), with its animations, scaled so the pod spans the phone
/// between its margins. Your avatar's centre lines up with the row at
/// [rowTop] (☰ and search). Home's, and the music pages' in Music mode.
abstract final class PhonePresence {
  // The desktop's top right on its 1920 canvas.
  static const _box = Size(1920, 300);
  static double _scale(BuildContext context) =>
      phonePodBase(phonePodWidth(context)) / podSize.width;

  /// Where the open pod ends: a tap or scroll below it closes it.
  static double below(BuildContext context, double rowTop) =>
      rowTop - 34 + _box.height * _scale(context);

  /// A point [y] down the canvas, on the screen.
  static double screenY(BuildContext context, double rowTop, double y) =>
      rowTop + phoneControl / 2 + (y - 95) * _scale(context);

  static Widget at(
    BuildContext context, {
    required Jellyfin jellyfin,
    required Social social,
    required double rowTop,
    GlobalKey<PresenceState>? key,
    ValueChanged<bool>? onPodChanged,
    VoidCallback? onPodClosed,
    ValueChanged<double>? onPodBottom,
  }) {
    final s = _scale(context);
    final width = MediaQuery.sizeOf(context).width;
    return Positioned(
      left: width - 24 - 1824 * s,
      top: rowTop + phoneControl / 2 - 95 * s,
      width: _box.width * s,
      height: _box.height * s,
      child: FittedBox(
        fit: BoxFit.fill,
        child: SizedBox.fromSize(
          size: _box,
          child: Presence(
            key: key,
            social: social,
            onPodChanged: onPodChanged,
            onPodClosed: onPodClosed,
            onPodBottom: onPodBottom,
            onSettings: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsPage(jellyfin: jellyfin),
              ),
            ),
            onProfile: (id) => openPhoneProfile(context, jellyfin, id),
            onOpen: (id) async {
              try {
                final item = await jellyfin.item(id);
                if (context.mounted) openPhoneItem(context, jellyfin, item);
              } on JellyfinException {
                // Gone or not yours to see: nothing to open.
              }
            },
          ),
        ),
      ),
    );
  }
}
