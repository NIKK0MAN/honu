// Phone Music (Figma M06, "For you"): Recently played, Recently added,
// Your playlists and Something different as rows of square covers. Browsing albums and artists
// (with the Sort chip) comes later.
import 'package:material_ui/material_ui.dart';

import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../features/onboarding/services.dart';
import 'phone_album.dart';
import 'phone_now_playing.dart';
import 'phone_playing_on.dart' show showPhoneRows;
import 'phone_search.dart';
import 'phone_ui.dart';

class PhoneMusic extends StatefulWidget {
  const PhoneMusic({super.key, required this.jellyfin, required this.library});
  final Jellyfin jellyfin;
  final Library library;

  @override
  State<PhoneMusic> createState() => _PhoneMusicState();
}

class _PhoneMusicState extends State<PhoneMusic> {
  List<(String, List<MediaItem>)>? _rows;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final jf = widget.jellyfin;
    try {
      final r = await Future.wait([
        jf.recentlyPlayedAlbums(),
        jf.latestAlbums(widget.library.id),
        jf.playlists(),
        jf.randomAlbums(widget.library.id),
      ]);
      if (!mounted) return;
      setState(
        () => _rows = [
          ('Recently played', r[0]),
          ('Recently added', r[1]),
          ('Your playlists', r[2]),
          ('Something different', r[3]),
        ].where((row) => row.$2.isNotEmpty).toList(),
      );
    } on JellyfinException {
      if (mounted) setState(() => _rows = const []);
    }
  }

  /// An album or playlist: plays it from the top and opens Now Playing.
  Future<void> _play(MediaItem item) async {
    final music = HonuServices.maybeOf(context)?.music;
    if (music == null) return;
    try {
      final tracks = await widget.jellyfin.tracks(item);
      if (tracks.isEmpty || !mounted) return;
      await music.play(widget.jellyfin, tracks, from: item);
      if (mounted) openPhoneNowPlaying(context, music);
    } on JellyfinException {
      // Nothing plays; the shelf stays as it was.
    }
  }

  /// Holding an album or playlist: download it to this phone.
  void _hold(MediaItem item) => showPhoneRows(
    context,
    eyebrow: item.name,
    title: item.isAlbum ? 'Album' : 'Playlist',
    rows: [
      (
        'Download to this phone',
        () async {
          try {
            downloads.add(widget.jellyfin, await widget.jellyfin.tracks(item));
          } on JellyfinException {
            // Offline: nothing to save.
          }
        },
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final rows = _rows;
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(top: 16, bottom: 200),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              // Search at the top right, as the libraries have it; it grows
              // into the bar.
              child: SizedBox(
                height: PhoneSearchBar.height,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Music',
                        style: HonuPhoneText.title.copyWith(
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    PhoneIconButton(
                      icon: HonuIcons.search,
                      semanticLabel: 'Search music',
                      onPressed: () => openPhoneSearch(
                        context,
                        widget.jellyfin,
                        music: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (rows != null && rows.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Nothing in ${widget.library.name} yet.',
                  style: HonuPhoneText.body.copyWith(color: c.textSecondary),
                ),
              ),
            for (final (title, items)
                in rows ?? const <(String, List<MediaItem>)>[]) ...[
              PhoneHeading(title),
              SizedBox(
                height: 162,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (_, i) {
                    final item = items[i];
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      // Albums and playlists open their page (Figma M08).
                      onTap: item.isAlbum || item.isPlaylist
                          ? () => openPhoneAlbum(context, widget.jellyfin, item)
                          : () => _play(item),
                      onLongPress: () => _hold(item),
                      child: SizedBox(
                        width: 112,
                        child: Column(
                          spacing: 2,
                          children: [
                            SizedBox.square(
                              dimension: 112,
                              child: PhoneArt(
                                jellyfin: widget.jellyfin,
                                item: item,
                                image: item.poster,
                                width: 112,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: HonuPhoneText.body.copyWith(
                                fontSize: 13,
                                color: c.textPrimary,
                              ),
                            ),
                            if (item.artist != null)
                              Text(
                                item.artist!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: HonuPhoneText.label.copyWith(
                                  letterSpacing: 0,
                                  color: c.textTertiary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
