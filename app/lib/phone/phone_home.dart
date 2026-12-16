// Phone Home (Figma M01): a hero of suggestions you swipe through (art
// fading into the ground, title, meta, page dots), then rows: Continue
// watching and Next up as wide cards with progress, Recently added as
// posters.
import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show Drag;

import '../ui/logo.dart';
import '../ui/nav.dart' show HonuAvatar, HonuAvatarStack;
import '../ui/user_face.dart';

import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../ui/blurhash.dart';
import '../ui/layout.dart' show podSize;
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_friend.dart';
import 'phone_album.dart' show openPhoneAlbum;
import 'phone_details.dart';
import 'phone_menu.dart';
import '../features/settings/settings_page.dart';
import '../features/social/presence.dart';
import '../features/social/social.dart';
import 'phone_downloads.dart';
import 'phone_shell.dart' show PhoneNavButton;
import 'phone_ui.dart';

class PhoneHome extends StatefulWidget {
  const PhoneHome({super.key, required this.jellyfin, this.onSection});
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

class _PhoneHomeState extends State<PhoneHome> {
  Jellyfin get _jf => widget.jellyfin;
  List<MediaItem> _hero = [];
  int _heroIndex = 0;
  // The slide shown, kept with its title and dots when the hero rebuilds.
  // Starts far along so it loops both ways: 6000 is a whole number of
  // rounds for any slide count up to 6 (the hero's most).
  final _heroPage = PageController(initialPage: 6000);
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
    _scroll.dispose();
    _heroPage.dispose();
    super.dispose();
  }

  // The desktop's top right (avatar beads, status pod) on its 1920 canvas,
  // scaled so the pod spans the phone between its margins.
  static const _box = Size(1920, 300);
  double _scale(BuildContext context) =>
      (MediaQuery.sizeOf(context).width - 48) / podSize.width;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    // What's seen first (the hero, Continue watching, Next up) shows as
    // soon as it's here; the rows under it follow as they come.
    final latest = _latest(), friends = _friends();
    try {
      final r = await Future.wait([
        _jf.suggestions(),
        _jf.continueWatching(),
        _jf.nextUp(),
      ]);
      if (!mounted) return;
      // Next up without what's already in Continue watching.
      final resumed = {for (final i in r[1]) i.seriesId ?? i.id};
      setState(() {
        _hero = r[0].where((i) => i.backdrop != null).take(6).toList();
        _resume = r[1];
        _nextUp = [
          for (final i in r[2])
            if (!resumed.contains(i.seriesId ?? i.id)) i,
        ];
        _loaded = true;
      });
      // Every slide's logo loads now, not when it's swiped to.
      for (final slide in _hero) {
        if (slide.logo case final logo?) {
          precacheImage(
            logoImage(_jf.imageUrl(logo, maxWidth: 900), _jf.headers),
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
      final shown = [
        for (final l in libraries)
          if (const [
            'movies',
            'tvshows',
            'music',
            'books',
          ].contains(l.collectionType))
            l,
      ];
      final items = await Future.wait([
        for (final l in shown)
          l.collectionType == 'music'
              ? _jf.latestAlbums(l.id)
              : _jf.latest(l.id),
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
    try {
      final recent = await _jf.socialRecent();
      final items = await _jf.itemsById([for (final f in recent) f.itemId]);
      return ({for (final f in recent) f.itemId: f.userIds}, items);
    } on JellyfinException {
      return null; // no Honu Social: no row
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (_failed) {
      return SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: _search(),
            ),
            PhoneOffline(jellyfin: _jf, onRetry: _load),
          ],
        ),
      );
    }
    if (!_loaded) return const Center(child: PhoneLoading());
    final s = _scale(context);
    return Stack(
      children: [
        PhoneRefresh(
          onRefresh: _load,
          child: ListView(
            controller: _scroll,
            physics: _pod ? const NeverScrollableScrollPhysics() : null,
            padding: const EdgeInsets.only(bottom: 200),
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
                      ? 160
                      : row.section == 'music'
                      ? 190
                      : 210,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    itemCount: row.items.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, i) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => row.items[i].isAlbum
                          ? openPhoneAlbum(context, _jf, row.items[i])
                          : openPhoneItem(context, _jf, row.items[i]),
                      onLongPress: () =>
                          showPhoneHoldMenu(context, _jf, row.items[i]),
                      child: row.wide
                          ? _WideCard(jellyfin: _jf, item: row.items[i])
                          : _PosterCard(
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
              ],
            ],
          ),
        ),
        // A tap or scroll below the open pod closes it (Presence handles the rest
        // of its own box).
        if (_pod)
          Positioned.fill(
            top:
                MediaQuery.paddingOf(context).top -
                26 +
                _box.height * s -
                _scroll.offset,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _presence.currentState?.back(),
              // A scroll there closes it and scrolls the page.
              onVerticalDragStart: (d) {
                _presence.currentState?.back();
                _drag = _scroll.position.drag(d, () => _drag = null);
              },
              onVerticalDragUpdate: (d) => _drag?.update(d),
              onVerticalDragEnd: (d) => _drag?.end(d),
              onVerticalDragCancel: () => _drag?.cancel(),
            ),
          ),
      ],
    );
  }

  /// Friends and you, top right (Figma M01): the desktop's beads and
  /// status pod (M01b), with its animations, scaled to the phone. Your
  /// avatar's centre lines up with Search's.
  Widget _presenceBox(Social social, double top) {
    final s = _scale(context);
    final width = MediaQuery.sizeOf(context).width;
    return Positioned(
      left: width - 24 - 1824 * s,
      top: top + 8 + phoneControl / 2 - 95 * s,
      width: _box.width * s,
      height: _box.height * s,
      child: FittedBox(
        fit: BoxFit.fill,
        child: SizedBox.fromSize(
          size: _box,
          child: Presence(
            key: _presence,
            social: social,
            onPodChanged: (open) => setState(() => _pod = open),
            onDownloads: () => openPhoneDownloads(context, _jf),
            onSettings: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsPage(jellyfin: _jf),
              ),
            ),
            onProfile: (id) => openPhoneProfile(context, _jf, id),
            onOpen: (id) async {
              try {
                final item = await _jf.item(id);
                if (mounted) openPhoneItem(context, _jf, item);
              } on JellyfinException {
                // Gone or not yours to see: nothing to open.
              }
            },
          ),
        ),
      ),
    );
  }

  // The ☰ menu, search in it.
  Widget _search() => const PhoneNavButton();

  Widget _heroView(HonuColors c) {
    final top = MediaQuery.paddingOf(context).top;
    final n = _hero.length;
    final item = _hero[_heroIndex % n];
    return SizedBox(
      height: 420 + top,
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
            onPageChanged: (i) => setState(() => _heroIndex = i % n),
            itemBuilder: (_, i) {
              final slide = _hero[i % n];
              return GestureDetector(
                onTap: () => openPhoneItem(context, _jf, slide),
                onLongPress: () => showPhoneHoldMenu(context, _jf, slide),
                child: HonuImage(
                  url: _jf.imageUrl(slide.backdrop!, maxWidth: 1600),
                  headers: _jf.headers,
                  width: 1600,
                  blurHash: slide.blurHash(slide.backdrop),
                ),
              );
            },
          ),
          // Art fades into the ground at the bottom (two stops).
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: const Alignment(0, -0.1),
                  end: Alignment.bottomCenter,
                  colors: [c.ground.withValues(alpha: 0), c.ground],
                ),
              ),
            ),
          ),
          // Search (Figma M01): top left, under the status bar; the
          // status pod covers it (M01b).
          Positioned(
            left: 24,
            top: top + 8,
            child: AnimatedOpacity(
              opacity: _pod ? 0 : 1,
              duration: const Duration(milliseconds: 150),
              child: _search(),
            ),
          ),
          if (Social.current case final social?) _presenceBox(social, top),
          Positioned(
            left: 24,
            right: 24,
            bottom: 12,
            child: IgnorePointer(
              // The title (its logo) centred, the slide dots under it.
              child: Column(
                spacing: 20,
                children: [
                  switch (item.logo) {
                    final logo? => Semantics(
                      label: item.title,
                      child: HonuLogo(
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
      width: 220,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 124,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PhoneArt(
                  jellyfin: jellyfin,
                  item: item,
                  image: item.wideImage,
                  width: 220,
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

/// A poster with its title under it (Recently added).
class _PosterCard extends StatelessWidget {
  const _PosterCard({
    required this.jellyfin,
    required this.item,
    this.square = false,
    this.watchers,
  });
  final Jellyfin jellyfin;
  final MediaItem item;

  /// Friends who watched it (their ids): their faces top right, as the
  /// desktop's; a tap on them opens the first's profile.
  final List<String>? watchers;

  /// An album's cover: square, a little wider.
  final bool square;

  static String _name(String id) =>
      [
        for (final f in Social.current?.friends ?? const <Friend>[])
          if (f.id == id) f.name,
      ].firstOrNull ??
      'Friend';

  @override
  Widget build(BuildContext context) => SizedBox(
    width: square ? 140 : 110,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: square ? 140 : 165,
          child: Stack(
            fit: StackFit.expand,
            children: [
              PhoneArt(
                jellyfin: jellyfin,
                item: item,
                image: square ? item.cover : item.poster,
                width: square ? 140 : 110,
              ),
              if (watchers case final ids? when ids.isNotEmpty)
                Positioned(
                  right: 6,
                  top: 6,
                  child: GestureDetector(
                    onTap: () => openPhoneProfile(context, jellyfin, ids.first),
                    child: HonuAvatarStack(
                      diameter: 26,
                      overlap: 8,
                      avatars: [
                        for (final id in ids.take(3))
                          HonuAvatar(
                            name: _name(id),
                            diameter: 26,
                            image: UserFace(
                              url: jellyfin.userImageUrl(id, maxWidth: 120),
                              headers: jellyfin.headers,
                              name: _name(id),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: HonuPhoneText.body.copyWith(
            fontSize: 13,
            color: context.colors.textPrimary,
          ),
        ),
      ],
    ),
  );
}
