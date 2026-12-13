// A friend's profile on a phone (the desktop's FriendPage, Figma 15b): their
// picture blurred behind their face, name, status and what they're doing,
// then their favourites and what they watched, listened to and read lately,
// a row each.
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../features/social/social.dart';
import '../ui/nav.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../ui/user_face.dart';
import 'phone_album.dart';
import 'phone_details.dart';
import 'phone_menu.dart';
import 'phone_music.dart' show PhoneMusicTile;
import 'phone_ui.dart';

/// Someone's face tapped (the friends pod, a review): their profile.
/// Nothing without Honu Social.
void openPhoneProfile(BuildContext context, Jellyfin jf, String id) {
  final social = Social.current;
  if (social == null) return;
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PhoneFriend(social: social, friendId: id),
    ),
  );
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
      });
    } on JellyfinException {
      if (mounted) setState(() => _recent = const []);
    }
  }

  void _open(MediaItem item) => item.isAlbum
      ? Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PhoneAlbum(jellyfin: _jf, album: item),
          ),
        )
      : openPhoneItem(context, _jf, item);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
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
          UserFace face() => UserFace(
            url: _jf.userImageUrl(widget.friendId, maxWidth: 240),
            headers: _jf.headers,
            name: name,
          );
          return Stack(
            children: [
              ListView(
                padding: EdgeInsets.only(bottom: 40 + bottom),
                children: [
                  // Their picture, blurred and darkened, behind their face.
                  SizedBox(
                    height: 320 + top,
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
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 8,
                                children: [
                                  if (status != null)
                                    HonuStatusGlyph(status, size: 10),
                                  Flexible(
                                    child: Text(
                                      HonuText.label(line),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: HonuPhoneText.label.copyWith(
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
                  if (recent != null && rows.isEmpty)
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
              const PhoneBackButton(),
            ],
          );
        },
      ),
    );
  }

  /// Albums square, as in Music; films, shows and books as posters, with
  /// their rating when they gave one.
  Widget _row(List<MediaItem> items) {
    final albums = items.every((i) => i.isAlbum);
    return SizedBox(
      height: albums ? 172 : 222,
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
              width: 130,
              onTap: () => _open(item),
              onHold: () => showPhoneHoldMenu(context, _jf, item),
            );
          }
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _open(item),
            onLongPress: () => showPhoneHoldMenu(context, _jf, item),
            child: _Poster(
              jellyfin: _jf,
              item: item,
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

/// A poster with its title and one line under it.
class _Poster extends StatelessWidget {
  const _Poster({required this.jellyfin, required this.item, this.under});
  final Jellyfin jellyfin;
  final MediaItem item;
  final String? under;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      width: 110,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          SizedBox(
            height: 165,
            child: PhoneArt(
              jellyfin: jellyfin,
              item: item,
              image: item.poster,
              width: 110,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: HonuPhoneText.body.copyWith(
              fontSize: 13,
              color: c.textPrimary,
            ),
          ),
          if (under != null)
            Text(
              under!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: HonuPhoneText.label.copyWith(
                letterSpacing: 0,
                color: c.textTertiary,
              ),
            ),
        ],
      ),
    );
  }
}
