// An album or playlist on a phone (Figma M08): laid out as Now Playing
// (M07 C) is, so opening one and playing it don't jump: the album's colour
// behind the clock, the square cover below, then its name, artist · year ·
// songs · time, and the songs in the queue's rows. The TV's pod in the
// album's colour: play in the circle; favourite, its length and download in
// the pill.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/devices.dart';
import '../core/playback/music.dart';
import '../features/music/album_page.dart' show MusicEqualiser;
import '../features/music/cover_tint.dart';
import '../features/onboarding/services.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_artist.dart';
import 'phone_downloads.dart';
import 'phone_now_playing.dart';
import 'phone_song_menu.dart';
import 'phone_ui.dart';

void openPhoneAlbum(BuildContext context, Jellyfin jf, MediaItem album) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhoneAlbum(jellyfin: jf, album: album),
      ),
    );

class PhoneAlbum extends StatefulWidget {
  const PhoneAlbum({super.key, required this.jellyfin, required this.album});
  final Jellyfin jellyfin;
  final MediaItem album;

  @override
  State<PhoneAlbum> createState() => _PhoneAlbumState();
}

class _PhoneAlbumState extends State<PhoneAlbum> {
  Jellyfin get _jf => widget.jellyfin;
  late final MediaItem _album = widget.album;
  List<MediaItem>? _tracks;

  /// A cover changed in Honu: its new picture's colour (the blur's is old),
  /// as on the desktop's album page.
  Color? _repaint;

  @override
  void initState() {
    super.initState();
    // Saved songs show at once (the server's full list follows).
    if (_saved() case final saved when saved.isNotEmpty) _tracks = saved;
    repaintedTint(
      _jf,
      _album,
    ).then((t) => mounted && t != null ? setState(() => _repaint = t) : null);
    _jf
        .tracks(_album)
        .then(
          (t) => mounted ? setState(() => _tracks = t) : null,
          // No server: its songs saved on this phone, in order.
          onError: (_) => mounted ? setState(() => _tracks = _saved()) : null,
        );
  }

  List<MediaItem> _saved() =>
      [
        for (final d in downloads.all)
          if (d.done && d.item.albumId == _album.id) d.item,
      ]..sort(
        (a, b) => ((a.parentIndexNumber ?? 0) * 1000 + (a.indexNumber ?? 0))
            .compareTo(
              (b.parentIndexNumber ?? 0) * 1000 + (b.indexNumber ?? 0),
            ),
      );

  MusicPlayer? get _music => HonuServices.maybeOf(context)?.music;

  Future<void> _play([int start = 0, bool shuffle = false]) async {
    final music = _music, tracks = _tracks;
    if (music == null || tracks == null || tracks.isEmpty) return;
    await music.play(
      _jf,
      shuffle ? (List.of(tracks)..shuffle(math.Random())) : tracks,
      start: start,
      from: _album,
    );
    if (mounted) openPhoneNowPlaying(context, music);
  }

  Future<void> _favourite() async {
    final on = !_album.isFavorite;
    setState(() => _album.setUserData(favorite: on));
    try {
      await _jf.setFavorite(_album.id, on);
    } on JellyfinException {
      if (mounted) setState(() => _album.setUserData(favorite: !on));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final album = _album;
    final tracks = _tracks ?? const <MediaItem>[];
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    // The album's colour (as the desktop's): the pod, and the page's
    // ground, as Now Playing's.
    final tint = _repaint ?? blurHashColour(album.artBlurHash);
    final base = Color.alphaBlend(plasticBase(context, tint), c.ground);
    final cover = album.cover;
    final total = tracks.fold(Duration.zero, (t, s) => t + s.runtime);
    final length = tracks.isEmpty
        ? ''
        : '${tracks.length} ${tracks.length == 1 ? 'song' : 'songs'}'
              ' · ${total.inMinutes} min';
    final music = _music;
    return Scaffold(
      backgroundColor: base,
      body: Stack(
        children: [
          CustomScrollView(
            slivers: [
              SliverList.list(
                children: [
                  // The page's colour behind the clock and camera; the cover
                  // in from the sides and under the camera as Now Playing's.
                  SizedBox(height: math.max(0.0, top - 11) + 2 * phoneArtSide),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: phoneArtSide,
                    ),
                    child: LayoutBuilder(
                      builder: (context, box) => SizedBox(
                        child: SizedBox.square(
                          dimension: box.maxWidth,
                          child: cover == null
                              ? ColoredBox(color: tint ?? c.surfaceGlass)
                              : HonuImage(
                                  url: _jf.imageUrl(cover, maxWidth: 1200),
                                  headers: _jf.headers,
                                  width: 1200,
                                  blurHash: album.artBlurHash,
                                ),
                        ),
                      ),
                    ),
                  ),
                  // Its name under the cover where Now Playing has the song's.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      phoneArtSide,
                      14,
                      phoneArtSide,
                      12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(
                          album.name,
                          style: HonuPhoneText.title.copyWith(
                            fontSize: 24,
                            color: c.textPrimary,
                          ),
                        ),
                        // The artist's name opens their page.
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => openPhoneArtistOf(context, _jf, album),
                          child: Text(
                            HonuText.label(
                              [
                                ?album.artist,
                                if (album.year != null) '${album.year}',
                                if (length.isNotEmpty) length,
                              ].join(' · '),
                            ),
                            style: HonuPhoneText.meta.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_tracks == null)
                // Songs on their way: the equaliser in the album's colour,
                // centred between its name and the pod.
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.only(
                      bottom:
                          (bottom > 0 ? bottom : 16) +
                          (MediaQuery.sizeOf(context).width - 48) * 150 / 660,
                    ),
                    child: Center(
                      child: PhoneLoading(color: artAccent(context, tint)),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.only(bottom: 140 + bottom),
                  sliver: SliverToBoxAdapter(
                    // The song playing here, or on the device with the
                    // music (as the mini player shows it): its equaliser.
                    child: ListenableBuilder(
                      listenable: Listenable.merge([
                        ?music,
                        devices,
                        downloads,
                      ]),
                      builder: (context, _) {
                        final here = music != null && music.active;
                        final other = here ? null : devices.elsewhere;
                        final playingId = here
                            ? music.current?.id
                            : other?.playing?.id;
                        final paused = here
                            ? !music.playing
                            : other?.paused ?? true;
                        return Column(
                          children: [
                            for (final (i, t) in tracks.indexed)
                              _Song(
                                track: t,
                                index: i,
                                last: i == tracks.length - 1,
                                playing: playingId == t.id,
                                paused: paused,
                                // The art's hue at sage's brightness: it shows
                                // on the album's ground as sage does.
                                accent: artAccent(context, tint),
                                saved: downloads.of(t.id),
                                onTap: () => _play(i),
                                onHold: () => showPhoneSongMenu(
                                  context,
                                  _jf,
                                  t,
                                  onPlayNow: () => _play(i),
                                  hereAlbumId: _album.id,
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
                      // As the desktop's: shuffle, then favourite.
                      PodButton(
                        icon: HonuIcons.shuffle,
                        semanticLabel: 'Shuffle',
                        onPressed: () => _play(0, true),
                      ),
                      PodButton(
                        icon: HonuIcons.heart,
                        semanticLabel: album.isFavorite
                            ? 'Remove from favourites'
                            : 'Add to favourites',
                        selected: album.isFavorite,
                        onPressed: _favourite,
                      ),
                      Expanded(
                        child: Center(
                          child: Text(
                            HonuText.label(length),
                            style: HonuText.labelStyle.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      PhoneDownloadButton(jellyfin: _jf, items: tracks),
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

/// A song in the queue's row (Now Playing's tray): its number, or the
/// equaliser while it plays; the name; the time. A hairline between rows.
class _Song extends StatelessWidget {
  const _Song({
    required this.track,
    required this.index,
    required this.onTap,
    required this.onHold,
    this.last = false,
    this.playing = false,
    this.paused = false,
    this.accent,
    this.saved,
  });
  final MediaItem track;
  final int index;
  final VoidCallback onTap, onHold;
  final bool last, playing, paused;
  final Color? accent;

  /// Its download, if any: a ring while it comes, then the saved mark,
  /// left of its time, as tall as the time's figures.
  final Download? saved;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final time = track.runtime;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onHold,
      child: Container(
        height: 52,
        // In line with the cover's edges.
        margin: const EdgeInsets.symmetric(horizontal: phoneArtSide),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(bottom: BorderSide(color: c.borderHairline)),
        ),
        child: Row(
          spacing: 12,
          children: [
            SizedBox(
              width: 20,
              child: playing
                  ? MusicEqualiser(
                      moving: !paused,
                      color: accent ?? c.accentSage,
                    )
                  : Text(
                      '${track.indexNumber ?? index + 1}',
                      textAlign: TextAlign.center,
                      style: HonuPhoneText.label.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
            ),
            Expanded(
              child: Text(
                track.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (playing ? HonuPhoneText.bodyMedium : HonuPhoneText.body)
                    .copyWith(color: c.textPrimary),
              ),
            ),
            if (saved case final d?)
              SizedBox.square(
                dimension: 11,
                child: DownloadMark(
                  progress: d.done ? 1 : d.progress ?? 0,
                  color: accent ?? c.accentSage,
                ),
              ),
            Text(
              '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}',
              style: HonuPhoneText.label.copyWith(color: c.textTertiary),
            ),
          ],
        ),
      ),
    );
  }
}
