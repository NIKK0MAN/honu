// A friend's profile on a phone (the desktop's FriendPage, Figma 15b): their
// picture blurred behind their face, name, status and what they're doing,
// then their favourites and what they watched, listened to and read lately,
// a row each.
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../features/open_page.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../features/social/edit_profile.dart';
import '../features/social/report.dart';
import '../features/social/social.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/nav.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../ui/user_face.dart';
import 'phone_details.dart';
import 'phone_downloads.dart' show PhoneOffline;
import 'phone_menu.dart';
import 'phone_music.dart' show PhoneMusicTile;
import 'phone_sort_sheet.dart' show PhoneMenuRow, PhoneSheet, showPhoneSheet;
import 'phone_ui.dart';
import '../ui/stars.dart';

/// Someone's face tapped (the friends pod, a review): their profile.
/// Nothing without Honu Social.
void openPhoneProfile(BuildContext context, Jellyfin jf, String id) {
  final social = Social.current;
  if (social == null) return;
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => profilePage(social, id)));
}

/// Friends who watched [item], under its poster: a tap opens the one's
/// profile, or a tray of them all to choose from. Fills the space it's
/// given, so there's more to tap than the small faces.
class PhoneWatchedBy extends StatelessWidget {
  const PhoneWatchedBy({
    super.key,
    required this.jellyfin,
    required this.item,
    required this.ids,
  });
  final Jellyfin jellyfin;
  final MediaItem item;
  final List<String> ids;

  @override
  Widget build(BuildContext context) {
    final names = {
      for (final f in Social.current?.friends ?? const <Friend>[]) f.id: f.name,
    };
    final people = [
      for (final id in ids)
        (
          id: id,
          name: names[id] ?? 'Friend',
          url: jellyfin.userImageUrl(id, maxWidth: 120),
        ),
    ];
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => people.length == 1
          ? openPhoneProfile(context, jellyfin, ids.first)
          : showPhoneSheet<void>(
              context,
              (sheet) => PhoneSheet(
                tint: blurHashColour(item.blurHash(item.poster)),
                eyebrow: item.title,
                title: 'Watched by',
                children: [
                  for (final p in people)
                    PhoneMenuRow(
                      // The row says the name already.
                      leading: ExcludeSemantics(
                        child: HonuAvatar(
                          name: p.name,
                          diameter: 40,
                          image: UserFace(
                            url: p.url,
                            headers: jellyfin.headers,
                            name: p.name,
                          ),
                        ),
                      ),
                      label: p.name,
                      onTap: () {
                        Navigator.of(sheet).pop();
                        openPhoneProfile(context, jellyfin, p.id);
                      },
                    ),
                ],
              ),
            ),
      child: Semantics(
        button: true,
        label: 'Watched by ${people.map((p) => p.name).join(', ')}',
        excludeSemantics: true,
        child: Container(
          alignment: Alignment.topCenter,
          padding: const EdgeInsets.only(top: 6),
          child: WatchedBy(
            people: [for (final p in people) (name: p.name, url: p.url)],
            headers: jellyfin.headers,
            diameter: 22,
            style: HonuPhoneText.body.copyWith(
              fontSize: 12,
              color: context.colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class PhoneFriend extends StatefulWidget {
  const PhoneFriend({super.key, required this.social, required this.friendId});
  final Social social;
  final String friendId;

  @override
  State<PhoneFriend> createState() => _PhoneFriendState();
}

class _PhoneFriendState extends State<PhoneFriend> {
  Jellyfin get _jf => widget.social.jellyfin;
  List<MediaItem>? _recent; // null: still loading
  List<MediaItem> _listened = const [];
  List<MediaItem> _read = const [];
  List<MediaItem> _favourites = const [];
  Map<String, double> _stars = const {}; // their ratings, by item

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool _failed = false, _offline = false;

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
    } on JellyfinException catch (e) {
      if (!mounted || _recent != null) return;
      setState(() {
        _failed = true;
        _offline = PhoneOffline.means(e);
      });
    }
  }

  void _open(MediaItem item) => item.isAlbum
      ? Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => itemPage(_jf, item)))
      : openPhoneItem(context, _jf, item);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final top = MediaQuery.paddingOf(context).top;
    final recent = _recent;
    final rows = [
      if (_favourites.isNotEmpty) ('Favourites', _favourites),
      if (recent != null && recent.isNotEmpty) ('Recently watched', recent),
      if (_listened.isNotEmpty) ('Recently listened to', _listened),
      if (_read.isNotEmpty) ('Recently read', _read),
    ];
    return Scaffold(
      body: ListenableBuilder(
        listenable: widget.social,
        builder: (context, _) {
          final friend = widget.social.friends
              .where((f) => f.id == widget.friendId)
              .firstOrNull;
          // Your own page: you aren't in the friends list.
          final me = widget.friendId == _jf.userId;
          final name = me ? (_jf.userName ?? '') : friend?.name ?? '';
          final status = me ? widget.social.mine : friend?.status;
          // Invisible is only ever your own to see.
          final here = statusName(
            status == HonuStatus.invisible && !me ? null : status,
          );
          final watching = friend?.watching;
          Widget line(String text) => Text(
            HonuText.label(text),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: HonuPhoneText.label.copyWith(color: c.textSecondary),
          );
          UserFace face() => UserFace(
            url: _jf.userImageUrl(widget.friendId, maxWidth: 240),
            headers: _jf.headers,
            name: name,
          );
          return Stack(
            children: [
              ListView(
                padding: EdgeInsets.only(
                  bottom: phoneBottomRoom(context, pod: false),
                ),
                children: [
                  // Their picture, blurred and darkened, behind their face.
                  SizedBox(
                    // Taller with bigger text, and with what they're playing.
                    height:
                        260 +
                        textRoom(context, watching == null ? 60 : 80) +
                        top,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: c.ground),
                        ClipRect(
                          child: ImageFiltered(
                            imageFilter: ImageFilter.blur(
                              sigmaX: 40,
                              sigmaY: 40,
                            ),
                            child: Transform.scale(scale: 1.4, child: face()),
                          ),
                        ),
                        ColoredBox(color: c.ground.withValues(alpha: 0.6)),
                        Positioned(
                          left: 24,
                          right: 24,
                          bottom: 28,
                          child: Column(
                            spacing: 14,
                            children: [
                              HonuAvatar(
                                name: name,
                                diameter: 120,
                                status: status,
                                image: face(),
                              ),
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: HonuPhoneText.title.copyWith(
                                  color: c.textPrimary,
                                ),
                              ),
                              Column(
                                spacing: 6,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 8,
                                    children: [
                                      if (status != null)
                                        HonuStatusGlyph(status, size: 10),
                                      Flexible(child: line(here)),
                                    ],
                                  ),
                                  if (watching != null)
                                    line('${friend!.doing} $watching'),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_failed)
                    PhoneOffline(
                      jellyfin: _jf,
                      text: _offline
                          ? 'The server didn’t answer.'
                          : 'The server answered, but not with this.',
                      onRetry: _load,
                    )
                  else if (recent != null && rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
                      child: Text(
                        'Nothing to show yet.',
                        style: HonuPhoneText.body.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  for (final (title, items) in rows) ...[
                    PhoneHeading(title),
                    _row(items),
                  ],
                ],
              ),
              const PhoneClockShade(),
              Positioned(left: 24, top: top + 8, child: const PhoneBack()),
              // Your own page: change your name and picture (M23).
              if (me)
                Positioned(
                  right: 24,
                  top: top + 8,
                  child: PhoneIconButton(
                    icon: HonuIcons.pencil,
                    semanticLabel: 'Edit profile',
                    onPressed: () => editProfile(
                      context,
                      _jf,
                      changed: () {
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                ),
              if (friend != null && widget.social.blocked != null)
                Positioned(
                  right: 24,
                  top: top + 8,
                  child: PhoneIconButton(
                    icon: HonuIcons.more,
                    semanticLabel: 'Report or block',
                    onPressed: () => _report(friend),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _report(Friend friend) async {
    await reportOrBlock(
      context,
      widget.social,
      id: friend.id,
      name: friend.name,
    );
    // Blocked: there's no page of theirs to be on.
    if (mounted && !widget.social.friends.any((f) => f.id == friend.id)) {
      await Navigator.of(context).maybePop();
    }
  }

  /// Albums square, as in Music; films, shows and books as posters, with
  /// their rating when they gave one.
  Widget _row(List<MediaItem> items) {
    final albums = items.every((i) => i.isAlbum);
    return SizedBox(
      height: albums
          ? phoneTile(context, 112) + 8 + textRoom(context, 42 + phoneTitleLine)
          : phoneTile(context, 165) +
                8 +
                textRoom(context, 49 + phoneTitleLine),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final item = items[i];
          if (item.isAlbum) {
            return PhoneMusicTile(
              jellyfin: _jf,
              item: item,
              width: phoneTile(context, 112),
              onTap: () => _open(item),
              onHold: () => showPhoneHoldMenu(context, _jf, item),
            );
          }
          return PhoneTap(
            look: PhoneLook.art,

            label: spokenItem(item, switch (_stars[item.id]) {
              final s? => spokenStars(s),
              null => null,
            }),
            onTap: () => _open(item),
            onHold: () => showPhoneHoldMenu(context, _jf, item),
            child: PhonePoster(
              jellyfin: _jf,
              item: item,
              width: phoneTile(context, 110),
              // Out of five, as the stars show it.
              under: switch (_stars[item.id]) {
                final s? => '★ ${(s / 2).toStringAsFixed(s % 2 == 0 ? 0 : 1)}',
                _ => item.isBook ? item.author : item.years,
              },
            ),
          );
        },
      ),
    );
  }
}
