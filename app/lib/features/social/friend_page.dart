// A friend's profile (Figma 15b): their picture, name, status and
// what they're watching, then the films and shows they watched lately and
// their favourites. Opened from their avatar in their pod.
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../ui/blurhash.dart';
import '../../ui/controls.dart';
import '../../ui/edge_bounce.dart';
import '../../ui/focus_section.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/media.dart';
import '../../ui/marquee.dart';
import '../../ui/nav.dart';
import '../../ui/placeholders.dart';
import '../../ui/pod_lane.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../../ui/user_face.dart';
import '../onboarding/services.dart';
import '../music/cover_tint.dart';
import '../playback/item_menu.dart';
import '../playback/open_item.dart';
import 'edit_profile.dart';
import 'report.dart';
import 'social.dart';

/// Someone's avatar clicked anywhere (a poster's watchers, a jam's or a
/// watch party's people, who rated it): their profile. Nothing without
/// Honu Social.
void openProfile(BuildContext context, Jellyfin jf, String id) {
  final social = Social.current;
  if (social == null) return;
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => FriendPage(
        social: social,
        friendId: id,
        onOpen: (item) => openItem(context, jf, item),
      ),
    ),
  );
}

class FriendPage extends StatefulWidget {
  const FriendPage({
    super.key,
    required this.social,
    required this.friendId,
    required this.onOpen,
  });

  final Social social;
  final String friendId;

  /// A poster pressed: its details.
  final ValueChanged<MediaItem> onOpen;

  @override
  State<FriendPage> createState() => _FriendPageState();
}

/// The fixed banner's height (back button, picture, name and status).
const _banner = 330.0;

class _FriendPageState extends State<FriendPage> {
  Jellyfin get _jf => widget.social.jellyfin;
  final _scroll = ScrollController();

  // The albums row moves like Music · For you: five across, each in a
  // fixed slot; focus walks to the middle one, then the row brings the
  // next album into the middle (its disc slides out once it's there).
  static const _slot = 240.0;
  double get _gap => tilesAcross(context, 5, _slot).gap;
  final _albums = ScrollController();
  final _albumsMoving = ValueNotifier(false);
  int _albumAt = 0;

  void _follow(int i, int count) {
    _albumAt = i;
    if (!_albums.hasClients) return;
    final step = _slot + _gap;
    final end =
        96 * 2 + count * step - _gap - _albums.position.viewportDimension;
    final to = ((i - 2) * step).clamp(0.0, math.max(0.0, end)).toDouble();
    _albumsMoving.value = (to - _albums.offset).abs() > 1;
    _albums.animateTo(
      to,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  final _first = FocusNode(); // an album row's first tile, when it leads

  /// One per row, top to bottom: Down always goes to the next row (an
  /// album row's tiles sit differently, and Down could skip a row).
  final _sections = List.generate(4, (_) => GlobalKey<FocusSectionState>());
  List<MediaItem>? _recent; // null: still loading
  List<MediaItem> _listened = const [];
  List<MediaItem> _read = const [];
  List<MediaItem> _favourites = const [];
  Map<String, double> _stars = const {}; // their ratings, by item

  @override
  void initState() {
    super.initState();
    refreshPages.addListener(_load); // Cmd+R
    _load();
  }

  @override
  void dispose() {
    refreshPages.removeListener(_load);
    _scroll.dispose();
    _albums.dispose();
    _albumsMoving.dispose();
    _first.dispose();
    super.dispose();
  }

  bool _failed = false;

  Future<void> _load() async {
    try {
      final r = await _jf.socialFriend(widget.friendId);
      final lists = await Future.wait([
        _jf.itemsById(r.recent),
        _jf.itemsById(r.listened),
        _jf.itemsById(r.read),
        _jf.itemsById(r.favourites),
      ]);
      if (!mounted) return;
      setState(() {
        _recent = lists[0];
        _listened = lists[1];
        _read = lists[2];
        _favourites = lists[3];
        _stars = r.stars;
        _failed = false;
      });
      // Album tiles can't take focus by themselves: when albums lead, the
      // first one gets it here.
      if (_favourites.isEmpty && _recent!.isEmpty && _listened.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _first.requestFocus();
        });
      }
    } on JellyfinException {
      if (mounted && _recent == null) setState(() => _failed = true);
    }
  }

  Future<void> _report() async {
    await reportOrBlock(
      context,
      widget.social,
      id: widget.friendId,
      name: _friend?.name ?? '',
    );
    // Blocked: there's no page of theirs to be on.
    if (mounted && _friend == null) await Navigator.of(context).maybePop();
  }

  /// The friend as last heard (they may go offline while you look).
  Friend? get _friend =>
      widget.social.friends.where((f) => f.id == widget.friendId).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final recent = _recent;
    final rows = _rows(recent);
    return PodPage(
      lane: HonuServices.maybeOf(context)?.lane,
      mode: LaneMode.full,
      child: Scaffold(
        body: ListenableBuilder(
          listenable: widget.social,
          builder: (context, _) {
            final friend = _friend;
            // Your own page (from your status pod): you aren't in the
            // friends list, so your name and status come from here.
            final me = widget.friendId == _jf.userId;
            final name = me ? (_jf.userName ?? '') : friend?.name ?? '';
            final status = me ? widget.social.mine : friend?.status;
            final line = [
              switch (status) {
                HonuStatus.online => 'Online',
                HonuStatus.away => 'Away',
                HonuStatus.doNotDisturb => 'Do not disturb',
                HonuStatus.invisible when me => 'Invisible',
                _ => 'Offline',
              },
              if (friend?.watching case final w?) '${friend!.doing} $w',
            ].join(' · ');
            return Stack(
              // The whole screen (not the rows' width: the page was thin).
              fit: StackFit.expand,
              children: [
                // The rows scroll under the banner and stop above the mini
                // player, as on the library pages.
                Actions(
                  actions: {
                    DirectionalFocusIntent:
                        CallbackAction<DirectionalFocusIntent>(
                          onInvoke: (i) => stepSection(_sections, i.direction)
                              ? null
                              : FocusManager.instance.primaryFocus
                                    ?.focusInDirection(i.direction),
                        ),
                  },
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.only(
                      top: _banner + 48,
                      bottom: laneRoom,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_failed)
                          HonuLoadFailed(autofocus: true, onRetry: _load)
                        else if (recent != null && rows.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(left: 96),
                            child: Text(
                              'Nothing to show yet.',
                              style: HonuText.body.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ),
                        for (final (i, (title, items)) in rows.indexed)
                          _row(
                            title,
                            items,
                            autofocus: i == 0,
                            section: _sections[i],
                          ),
                      ],
                    ),
                  ),
                ),
                // Stays at the top: their picture, blurred, behind who they
                // are and what they're doing.
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: _banner,
                  child: RepaintBoundary(
                    child: _Banner(
                      picture: UserFace(
                        url: _jf.userImageUrl(widget.friendId, maxWidth: 240),
                        headers: _jf.headers,
                        name: name,
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            left: backLeft,
                            top: 60,
                            child: HonuIconButton(
                              icon: HonuIcons.back,
                              semanticLabel: 'Back',
                              autofocus: recent != null && rows.isEmpty,
                              onPressed: () => Navigator.of(context).maybePop(),
                            ),
                          ),
                          Positioned(
                            left: 96,
                            right: 96,
                            top: 140,
                            child: Row(
                              spacing: 36,
                              children: [
                                HonuAvatar(
                                  name: name,
                                  diameter: 150,
                                  status: status,
                                  image: UserFace(
                                    url: _jf.userImageUrl(
                                      widget.friendId,
                                      maxWidth: 240,
                                    ),
                                    headers: _jf.headers,
                                    name: name,
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 16,
                                    children: [
                                      Row(
                                        spacing: 28,
                                        children: [
                                          Flexible(
                                            child: Text(
                                              name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: HonuText.title.copyWith(
                                                color: c.textPrimary,
                                              ),
                                            ),
                                          ),
                                          // Your own page: change your
                                          // name and picture (D10c).
                                          if (me)
                                            HonuButton(
                                              label: 'Edit profile',
                                              icon: HonuIcons.pencil,
                                              size: HonuButtonSize.small,
                                              onPressed: () => editProfile(
                                                context,
                                                _jf,
                                                changed: () {
                                                  if (mounted) setState(() {});
                                                },
                                              ),
                                            )
                                          else if (friend != null &&
                                              widget.social.blocked != null)
                                            HonuIconButton(
                                              icon: HonuIcons.more,
                                              semanticLabel: 'Report or block',
                                              onPressed: _report,
                                            ),
                                        ],
                                      ),
                                      Row(
                                        spacing: 12,
                                        children: [
                                          if (status != null)
                                            HonuStatusGlyph(status, size: 14),
                                          Flexible(
                                            child: HonuMarquee(
                                              HonuText.label(line),
                                              active: true,
                                              style: HonuText.labelStyle
                                                  .copyWith(
                                                    color: c.textSecondary,
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Favourites first, then what they watched, listened to and read.
  List<(String, List<MediaItem>)> _rows(List<MediaItem>? recent) => [
    if (_favourites.isNotEmpty) ('Favourites', _favourites),
    if (recent != null && recent.isNotEmpty) ('Recently watched', recent),
    if (_listened.isNotEmpty) ('Recently listened to', _listened),
    if (_read.isNotEmpty) ('Recently read', _read),
  ];

  Widget _art(MediaItem item, int width) {
    final c = context.colors;
    final image = item.isAlbum ? item.cover ?? item.poster : item.poster;
    return image == null
        ? ColoredBox(color: c.surfaceGlass)
        : HonuImage(
            url: _jf.imageUrl(image, maxWidth: width),
            headers: _jf.headers,
            width: width,
            blurHash: item.blurHash(image),
          );
  }

  Widget _row(
    String title,
    List<MediaItem> items, {
    required GlobalKey<FocusSectionState> section,
    bool autofocus = false,
  }) {
    final c = context.colors;
    final albums = items.isNotEmpty && items.every((i) => i.isAlbum);
    final list = SingleChildScrollView(
      controller: albums ? _albums : null,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 96, vertical: 6),
      clipBehavior: Clip.none,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: albums ? _gap : 20,
        children: [
          for (final (i, item) in items.indexed)
            ItemMenu(
              jellyfin: _jf,
              item: item,
              onOpen: widget.onOpen,
              // Albums as in Music (the disc slides out); films, shows
              // and books as posters.
              child: item.isAlbum
                  ? HonuAlbum(
                      width: _slot,
                      widen: false,
                      discWait: _albumsMoving,
                      focusNode: autofocus && i == 0 ? _first : null,
                      discTint: () => coverTint(_jf, item),
                      blurHash: item.blurHash(item.cover),
                      onFocusChange: (on) {
                        if (on) _follow(i, items.length);
                      },
                      title: item.name,
                      subtitle: item.artist,
                      art: _art(item, 480),
                      onSelect: () => widget.onOpen(item),
                    )
                  : HonuPoster(
                      width: 200,
                      autofocus: autofocus && i == 0,
                      title: item.title,
                      // Their rating when they gave one (Figma 15b).
                      subtitle: switch (_stars[item.id]) {
                        // Out of five, as the stars show it.
                        final s? =>
                          '★ ${(s / 2).toStringAsFixed(s % 2 == 0 ? 0 : 1)}',
                        _ => item.isBook ? item.author : item.years,
                      },
                      art: _art(item, 400),
                      onSelect: () => widget.onOpen(item),
                    ),
            ),
        ],
      ),
    );
    return FocusSection(
      key: section,
      controller: _scroll,
      toLane: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 44),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 20,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 96),
              child: Text(
                HonuText.label(title),
                style: HonuText.labelStyle.copyWith(color: c.textSecondary),
              ),
            ),
            if (albums)
              EdgeBounce(
                atStart: () => _albumAt == 0,
                atEnd: () => _albumAt == items.length - 1,
                child: list,
              )
            else
              list,
          ],
        ),
      ),
    );
  }
}

/// The friend's own picture, blurred and darkened, as a glassy band; a
/// hairline under it where the rows slide beneath.
class _Banner extends StatelessWidget {
  const _Banner({required this.picture, required this.child});
  final Widget picture;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.borderHairline)),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: c.ground),
          ClipRect(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 60, sigmaY: 60),
              child: Transform.scale(scale: 1.4, child: picture),
            ),
          ),
          ColoredBox(color: c.ground.withValues(alpha: 0.6)),
          child,
        ],
      ),
    );
  }
}
