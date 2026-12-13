// An artist on a phone, laid out as an album is (Figma M08): their colour
// behind the clock, their picture square below, then their name, album and
// song counts, and their albums and the albums they appear on, in rows of
// covers. The pod (as the desktop's, Figma 10c): play all their songs in
// the circle; shuffle, favourite and the song count in the pill.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../features/onboarding/services.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/nav.dart' show ProfileTone;
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_album.dart';
import 'phone_menu.dart';
import 'phone_music.dart' show PhoneMusicTile;
import 'phone_now_playing.dart';
import 'phone_ui.dart';

void openPhoneArtist(BuildContext context, Jellyfin jf, MediaItem artist) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhoneArtist(jellyfin: jf, artist: artist),
      ),
    );

/// A song's or album's artist ([MediaItem.artistRef]): their page, once
/// their item is in.
Future<void> openPhoneArtistOf(
  BuildContext context,
  Jellyfin jf,
  MediaItem item,
) async {
  final ref = item.artistRef;
  if (ref == null) return;
  try {
    final artist = await jf.item(ref.id);
    if (context.mounted) openPhoneArtist(context, jf, artist);
  } on JellyfinException {
    // Offline: stay where we are.
  }
}

class PhoneArtist extends StatefulWidget {
  const PhoneArtist({super.key, required this.jellyfin, required this.artist});
  final Jellyfin jellyfin;
  final MediaItem artist;

  @override
  State<PhoneArtist> createState() => _PhoneArtistState();
}

class _PhoneArtistState extends State<PhoneArtist> {
  Jellyfin get _jf => widget.jellyfin;
  late MediaItem _artist = widget.artist;
  List<MediaItem> _albums = const [], _songs = const [], _appearsOn = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.artist.id;
    try {
      final (artist, albums, songs, appearsOn) = await (
        _jf.item(id),
        _jf.artistAlbums(id),
        _jf.artistSongs(id),
        _jf.appearsOn(id),
      ).wait;
      if (!mounted) return;
      final own = {for (final a in albums) a.id};
      setState(() {
        _artist = artist;
        _albums = albums;
        _songs = songs;
        _appearsOn = [
          for (final a in appearsOn)
            if (!own.contains(a.id)) a,
        ];
      });
    } on Object {
      // Keep what we have; the page still shows the artist.
    }
  }

  Future<void> _play({bool shuffle = false}) async {
    final music = HonuServices.maybeOf(context)?.music;
    if (music == null || _songs.isEmpty) return;
    await music.play(
      _jf,
      shuffle ? (List.of(_songs)..shuffle(math.Random())) : _songs,
    );
    if (mounted) openPhoneNowPlaying(context, music);
  }

  Future<void> _favourite() async {
    final on = !_artist.isFavorite;
    setState(() => _artist.setUserData(favorite: on));
    try {
      await _jf.setFavorite(_artist.id, on);
    } on JellyfinException {
      if (mounted) setState(() => _artist.setUserData(favorite: !on));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final artist = _artist;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final tint = blurHashColour(artist.artBlurHash);
    final base = Color.alphaBlend(plasticBase(context, tint), c.ground);
    final cover = artist.cover;
    String count(int n, String what) => '$n $what${n == 1 ? '' : 's'}';
    return Scaffold(
      backgroundColor: base,
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.only(bottom: 140 + bottom),
            children: [
              // The page's colour behind the clock and camera.
              SizedBox(height: top),
              LayoutBuilder(
                builder: (context, box) => SizedBox.square(
                  dimension: box.maxWidth,
                  child: cover == null
                      ? ProfileTone(name: artist.name)
                      : HonuImage(
                          url: _jf.imageUrl(cover, maxWidth: 1200),
                          headers: _jf.headers,
                          width: 1200,
                          blurHash: artist.artBlurHash,
                        ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(
                      artist.name,
                      style: HonuPhoneText.title.copyWith(color: c.textPrimary),
                    ),
                    Text(
                      HonuText.label(
                        [
                          'Artist',
                          if (_albums.isNotEmpty)
                            count(_albums.length, 'album'),
                          if (_songs.isNotEmpty) count(_songs.length, 'song'),
                        ].join(' · '),
                      ),
                      style: HonuPhoneText.meta.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              for (final (title, row) in [
                ('Albums', _albums),
                // Other artists' albums they're on (Play covers these
                // songs too).
                ('Appears on', _appearsOn),
              ])
                if (row.isNotEmpty) ...[
                  PhoneHeading(title),
                  SizedBox(
                    height: 162,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      itemCount: row.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (_, i) => PhoneMusicTile(
                        jellyfin: _jf,
                        item: row[i],
                        width: 112,
                        onTap: () => openPhoneAlbum(context, _jf, row[i]),
                        onHold: () => showPhoneAlbumMenu(context, _jf, row[i]),
                      ),
                    ),
                  ),
                ],
            ],
          ),
          const PhoneBackButton(),
          Positioned(
            left: 24,
            right: 24,
            bottom: bottom > 0 ? bottom : 16,
            child: LayoutBuilder(
              builder: (context, box) => PhonePod(
                width: box.maxWidth,
                nest: true,
                pod: HonuPod(
                  tint: tint,
                  circle: PodCircleButton(
                    icon: HonuIcons.play,
                    semanticLabel: 'Play',
                    onPressed: _play,
                  ),
                  content: Row(
                    spacing: 8,
                    children: [
                      PodButton(
                        icon: HonuIcons.shuffle,
                        semanticLabel: 'Shuffle',
                        onPressed: () => _play(shuffle: true),
                      ),
                      PodButton(
                        icon: HonuIcons.heart,
                        semanticLabel: artist.isFavorite
                            ? 'Remove from favourites'
                            : 'Add to favourites',
                        selected: artist.isFavorite,
                        onPressed: _favourite,
                      ),
                      Expanded(
                        child: Center(
                          child: Text(
                            HonuText.label(
                              _songs.isEmpty
                                  ? ''
                                  : count(_songs.length, 'song'),
                            ),
                            style: HonuText.labelStyle.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
