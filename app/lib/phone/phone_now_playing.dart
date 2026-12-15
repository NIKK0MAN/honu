// Now Playing on a phone (Figma M07): the album art square across the top
// (hard cut), then the art's colour in plastic below it with the song, its
// artist, favourite and time, and an iPod-style click wheel: MENU on top,
// previous and next on the sides, play/pause at the bottom, the song's
// progress in sage round the edge. A finger going round the wheel seeks.
// MENU grows the ring itself up over the art (Figma M07 C · Menu open · D):
// one plastic shape, the ring, a curved neck as the pods have, and a body to
// the screen's edges holding the menu (queue, shuffle, repeat). A swipe down
// closes it.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/music.dart';
import '../core/playback/remote_film.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../features/music/album_page.dart' show MusicEqualiser;
import '../ui/tokens.dart';
import '../features/onboarding/services.dart';
import 'phone_album.dart' show PhoneAlbum;
import 'phone_artist.dart' show PhoneArtist;
import 'phone_playing_on.dart';
import 'phone_ui.dart';

void openPhoneNowPlaying(BuildContext context, MusicPlayer music) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true, // up from the bottom; swipe down to close
        builder: (_) => PhoneNowPlaying(music: music),
      ),
    );

/// Opens the page of item [id] (the song's album or artist) over Now
/// Playing, once it's in, so back comes back here; offline, stays.
Future<void> _leaveFor(
  BuildContext context,
  Jellyfin jf,
  String? id,
  Widget Function(Jellyfin, MediaItem) page,
) async {
  if (id == null) return;
  final nav = Navigator.of(context);
  final MediaItem item;
  try {
    item = await jf.item(id);
  } on JellyfinException {
    return;
  }
  if (!nav.mounted) return;
  nav.push(MaterialPageRoute<void>(builder: (_) => page(jf, item)));
}

// The pull-down pill over the art.
const _pillWidth = 36.0, _pillHeight = 5.0;

/// The song's name's line height, so the heart beside it centres on it.
const _nameLine = 30.0;

/// The art's gap to the screen's sides; above it, under the camera, twice
/// that (the pull-down pill halfway). The menu's body keeps the same gap.
const phoneArtSide = 16.0;

/// The screen's corner radius on today's iPhones: the menu's top corners
/// are rounded [phoneArtSide] inside it, so their curves run alongside.
const _screenCorner = 55.0;

String _time(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

enum _Menu { closed, list }

enum _Tab { queue, lyrics }

class PhoneNowPlaying extends StatefulWidget {
  const PhoneNowPlaying({super.key, required this.music});
  final MusicPlayer music;

  @override
  State<PhoneNowPlaying> createState() => _PhoneNowPlayingState();
}

class _PhoneNowPlayingState extends State<PhoneNowPlaying>
    with SingleTickerProviderStateMixin {
  MusicPlayer get _music => widget.music;
  _Menu _menu = _Menu.closed;

  /// Hidden while the art's tapped away (on every page): the song, its
  /// artist and the heart.
  Widget _fade(Widget child) => ValueListenableBuilder(
    valueListenable: phoneArtBare,
    builder: (context, bare, child) => IgnorePointer(
      ignoring: bare,
      child: AnimatedOpacity(
        opacity: bare ? 0 : 1,
        duration: const Duration(milliseconds: 200),
        child: child,
      ),
    ),
    child: child,
  );
  _Tab _tab = _Tab.queue;

  /// The playing song's lyrics (fetched when it changes).
  List<({Duration? at, String text})> _lyrics = const [];
  String? _lyricsFor;

  void _fetchLyrics(Jellyfin jf, MediaItem track) {
    if (_lyricsFor == track.id) return;
    _lyricsFor = track.id;
    _lyrics = const [];
    jf.lyrics(track.id).then((lines) {
      if (mounted && _lyricsFor == track.id) setState(() => _lyrics = lines);
    }, onError: (_) {});
  }

  // Two of the pods' grows: the necks curve out, then the body slides up.
  late final _grow = AnimationController(
    vsync: this,
    duration: HonuPod.growTime * 2.5,
  );

  /// Playing on, risen over the queue (null: down).
  PlayingOnPage? _playingOn;

  /// How far down the finger on the page has gone.
  double _dragged = 0;

  /// When a pull down at a list's top last did something.
  DateTime _pulled = DateTime(0);

  void _setMenu(_Menu m) {
    setState(() {
      _menu = m;
      if (m == _Menu.closed) _playingOn = null;
    });
    m == _Menu.closed ? _grow.reverse() : _grow.forward();
  }

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }

  bool get _film => _music is RemoteFilm;

  /// "S1 · E3 · Glass" for an episode; a film's year.
  static String _filmLine(MediaItem item) => item.isEpisode
      ? [
          if (item.parentIndexNumber case final s?) 'S$s',
          if (item.indexNumber case final e?) 'E$e',
          item.name,
        ].join(' · ')
      : '${item.year ?? ''}';

  /// Where a finger going round the wheel is taking the song, while it does.
  Duration? _scrub;

  Future<void> _favourite(MediaItem track) async {
    final jf = _music.jellyfin;
    if (jf == null) return;
    final on = !track.isFavorite;
    setState(() => track.setUserData(favorite: on));
    try {
      await jf.setFavorite(track.id, on);
    } on JellyfinException {
      if (mounted) setState(() => track.setUserData(favorite: !on));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _music,
    builder: (context, _) {
      final c = context.colors;
      final track = _music.current;
      if (track == null) {
        // The queue ran out (or was stopped elsewhere).
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).maybePop();
        });
        return Scaffold(backgroundColor: c.ground);
      }
      final jf = _music.jellyfin!;
      // A film on the box (Figma M09): its wide picture, no lyrics.
      final film = _film;
      if (!film) _fetchLyrics(jf, track);
      final cover = film ? track.backdrop ?? track.cover : track.cover;
      final coverHash = film ? track.blurHash(cover) : track.artBlurHash;
      final tint = blurHashColour(coverHash);
      final base = Color.alphaBlend(plasticBase(context, tint), c.ground);
      final top = MediaQuery.paddingOf(context).top;
      final bottom = MediaQuery.paddingOf(context).bottom;
      final value = _music.value;
      final at = _scrub ?? value.position;
      final total = value.duration;
      return Scaffold(
        backgroundColor: base,
        // No back button: a swipe down (anywhere but the wheel, which
        // takes a finger going round it) closes the menu, or the page.
        body: GestureDetector(
          onVerticalDragStart: (_) => _dragged = 0,
          onVerticalDragUpdate: (e) => _dragged += e.delta.dy,
          onVerticalDragEnd: (e) {
            // A flick, or a slow drag far enough down.
            if ((e.primaryVelocity ?? 0) <= 300 && _dragged < 80) return;
            // Playing on goes down first, then the tray, then the page.
            if (_playingOn != null) return setState(() => _playingOn = null);
            _menu == _Menu.closed
                ? Navigator.of(context).maybePop()
                : _setMenu(_Menu.closed);
          },
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              // Layout C: the page's colour behind the clock and camera, the
              // full square art below, the song on the art, the time in the
              // wheel's hole, the wheel as big as the room left.
              // The pull-down pill (the page closes with a swipe down) as
              // far below the camera as above the art, which moves down
              // only that far.
              final camera = math.max(0.0, top - 11); // the island's bottom
              final artTop = camera + 2 * phoneArtSide;
              final pillTop = camera + phoneArtSide - _pillHeight / 2;
              final art = w - 2 * phoneArtSide;
              final artBottom = artTop + art;
              // The song under the art.
              final textTop = artBottom + 14;
              final textBottom = textTop + 54;
              // The wheel as big as the room left, as far below the song
              // as above the phone's bottom.
              final wheel = math.min(
                w - 56,
                box.maxHeight - bottom - textBottom - 24,
              );
              final wheelTop =
                  textBottom + (box.maxHeight - textBottom - wheel) / 2;
              // The menu's body comes down over the art and the song, but
              // stops high enough above the ring that its necks fit inside
              // its sides ([phoneArtSide] in, as at its top).
              final r = 148 * wheel / 310, rf = r * 0.335, thick = r * 0.4;
              final neckOut = w / 2 - phoneArtSide - thick;
              final menuBottom = math.min(
                textBottom + 4,
                wheelTop +
                    wheel / 2 -
                    rf -
                    math.sqrt(
                      math.max(0, math.pow(r + rf, 2) - neckOut * neckOut),
                    ),
              );
              final centre = Offset(w / 2, wheelTop + wheel / 2);
              final ringR = 148 * wheel / 310;
              final side = _sideAngle(
                Offset(w / 2, wheelTop + wheel / 2),
                ringR,
                menuBottom,
              );
              return AnimatedBuilder(
                animation: _grow,
                builder: (context, _) {
                  final t = _grow.value;
                  final shape = _menuShape(centre, ringR, w, menuBottom, t);
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned(
                        left: phoneArtSide,
                        top: artTop,
                        width: art,
                        height: art,
                        child: PhoneArtTap(
                          child: SizedBox.expand(
                            child: cover == null
                                ? ColoredBox(color: tint ?? c.surfaceGlass)
                                : HonuImage(
                                    url: jf.imageUrl(cover, maxWidth: 1200),
                                    headers: jf.headers,
                                    width: 1200,
                                    blurHash: coverHash,
                                  ),
                          ),
                        ),
                      ),
                      // The song under the art, in line with its edges.
                      Positioned(
                        left: phoneArtSide,
                        right: phoneArtSide,
                        top: textTop,
                        height: textBottom - textTop,
                        child: // Gone as the menu grows (it no longer covers it).
                        Opacity(
                          opacity: (1 - 2 * t).clamp(0.0, 1.0),
                          child: _fade(
                            Row(
                              // The heart in line with the song's name.
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 4,
                                    children: [
                                      // A song's name: its album; its artist:
                                      // theirs.
                                      GestureDetector(
                                        onTap: film
                                            ? null
                                            : () => _leaveFor(
                                                context,
                                                jf,
                                                track.albumId,
                                                (jf, a) => PhoneAlbum(
                                                  jellyfin: jf,
                                                  album: a,
                                                ),
                                              ),
                                        child: Text(
                                          film ? track.title : track.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: HonuPhoneText.title.copyWith(
                                            fontSize: 24,
                                            height: _nameLine / 24,
                                            color: c.textPrimary,
                                          ),
                                        ),
                                      ),
                                      GestureDetector(
                                        onTap: film
                                            ? null
                                            : () => _leaveFor(
                                                context,
                                                jf,
                                                track.artistRef?.id,
                                                (jf, a) => PhoneArtist(
                                                  jellyfin: jf,
                                                  artist: a,
                                                ),
                                              ),
                                        child: Text(
                                          HonuText.label(
                                            film
                                                ? _filmLine(track)
                                                : track.artist ?? '',
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: HonuPhoneText.label.copyWith(
                                            color: c.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!film)
                                  GestureDetector(
                                    onTap: () => _favourite(track),
                                    child: SizedBox(
                                      height: _nameLine,
                                      child: HonuIcon(
                                        track.isFavorite
                                            ? HonuIcons.heartFilled
                                            : HonuIcons.heart,
                                        size: 24,
                                        color: track.isFavorite
                                            ? c.accentSage
                                            : c.textPrimary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // The seek ring's part under the tray, beneath its
                      // blur and plastic as the art is.
                      if (t > 0)
                        Positioned(
                          left: (w - wheel) / 2,
                          top: wheelTop,
                          width: wheel,
                          height: wheel,
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _WheelPainter(
                                base: base,
                                progress: total == Duration.zero
                                    ? 0
                                    : (at.inMilliseconds / total.inMilliseconds)
                                          .clamp(0.0, 1.0),
                                sage: artAccent(context, tint),
                                cover: shape.shift(
                                  Offset(-(w - wheel) / 2, -wheelTop),
                                ),
                                underTray: true,
                              ),
                            ),
                          ),
                        ),
                      if (t > 0)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: ClipPath(
                              clipper: _PathClip(shape),
                              child: BackdropFilter(
                                // Fades in, so it doesn't pop on or off.
                                filter: ui.ImageFilter.blur(
                                  sigmaX: 7 * (t / 0.4).clamp(0.0, 1.0),
                                  sigmaY: 7 * (t / 0.4).clamp(0.0, 1.0),
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                        ),
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _ShapePainter(
                              shape: shape,
                              centre: centre,
                              ringR: ringR,
                              base: base,
                              socket: (1 - t / 0.4).clamp(0.0, 1.0),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: (w - wheel) / 2,
                        top: wheelTop,
                        child: _ClickWheel(
                          size: wheel,
                          base: base,
                          accent: artAccent(context, tint),
                          // The tray covers the seek ring where it grows out.
                          cover: t > 0
                              ? shape.shift(Offset(-(w - wheel) / 2, -wheelTop))
                              : null,
                          progress: total == Duration.zero
                              ? 0
                              : at.inMilliseconds / total.inMilliseconds,
                          playing: _music.playing,
                          film: film,
                          onMenu: () => _setMenu(
                            _menu == _Menu.closed ? _Menu.list : _Menu.closed,
                          ),
                          onPrevious: _music.previous,
                          onNext: _music.next,
                          onPlayPause: _music.toggle,
                          onScrub: (turns) {
                            // One turn round the wheel: a minute (a film:
                            // five).
                            final to =
                                value.position +
                                Duration(
                                  milliseconds:
                                      (turns * (film ? 300000 : 60000)).round(),
                                );
                            setState(
                              () => _scrub = to < Duration.zero
                                  ? Duration.zero
                                  : to > total
                                  ? total
                                  : to,
                            );
                          },
                          onScrubEnd: () {
                            if (_scrub case final to?) _music.seekTo(to);
                            setState(() => _scrub = null);
                          },
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: wheelTop + wheel / 2 - 9,
                        child: IgnorePointer(
                          child: Text(
                            '${_time(at)} / ${_time(total)}',
                            textAlign: TextAlign.center,
                            style: HonuPhoneText.label.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      // The tray, in the grown body (Figma M07 · Tray): the
                      // Queue | Lyrics tabs, then the queue or the lyrics.
                      // Pulled down past its top, a list closes the tray too
                      // (it takes the swipe otherwise).
                      Positioned(
                        left: phoneArtSide,
                        right: phoneArtSide,
                        top: artTop,
                        // The buttons' gap to the seek ring's outer edge, the same above
                        // them to the queue.
                        bottom:
                            box.maxHeight -
                            (centre.dy -
                                (2 * ringR * 1.26 - ringR * 155 / 148)),
                        child: IgnorePointer(
                          ignoring: _menu == _Menu.closed,
                          child: Opacity(
                            opacity: ((t - 0.7) / 0.3).clamp(0.0, 1.0),
                            child: NotificationListener<OverscrollNotification>(
                              // A finger pulling down at a list's top
                              // (the app doesn't bounce): Playing on
                              // goes down, else the tray.
                              onNotification: (n) {
                                final now = DateTime.now();
                                if (n.overscroll < -4 &&
                                    n.dragDetails != null &&
                                    _menu != _Menu.closed &&
                                    // One step per pull, not one per
                                    // report of it.
                                    now.difference(_pulled) >
                                        const Duration(milliseconds: 700)) {
                                  _pulled = now;
                                  _playingOn != null
                                      ? setState(() => _playingOn = null)
                                      : _setMenu(_Menu.closed);
                                }
                                return false;
                              },
                              child: _Tray(
                                music: _music,
                                tint: tint,
                                accent: artAccent(context, tint),
                                tab: _tab,
                                onTab: (t) => setState(() => _tab = t),
                                lyrics: _lyrics,
                                position: at,
                                playingOn: _playingOn,
                                onPlayingOn: (p) =>
                                    setState(() => _playingOn = p),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Shuffle, Playing on · Jam and Repeat: the pod's
                      // buttons on an arc over the ring (Figma M07 · Tray).
                      for (final (angle, button) in [
                        if (!film)
                          (
                            -side,
                            _TrayButton(
                              icon: HonuIcons.shuffle,
                              label: 'Shuffle',
                              on: _music.shuffle,
                              onPressed: () => _music.shuffle = !_music.shuffle,
                            ),
                          ),
                        (
                          0.0,
                          _TrayButton(
                            icon: HonuIcons.devices,
                            label: 'Playing on',
                            on: _playingOn != null,
                            // Raises the tray's colour over the queue with
                            // the devices; again lowers it.
                            onPressed: () => setState(
                              () => _playingOn = _playingOn == null
                                  ? PlayingOnPage.devices
                                  : null,
                            ),
                          ),
                        ),
                        if (!film)
                          (
                            side,
                            _TrayButton(
                              icon: _music.repeat == MusicRepeat.one
                                  ? HonuIcons.repeatOne
                                  : HonuIcons.repeat,
                              label: 'Repeat, ${_music.repeat.label}',
                              on: _music.repeat != MusicRepeat.off,
                              onPressed: () => _music.repeat =
                                  MusicRepeat.values[(_music.repeat.index + 1) %
                                      MusicRepeat.values.length],
                            ),
                          ),
                      ])
                        Positioned(
                          left: centre.dx + ringR * 1.26 * math.sin(angle) - 22,
                          top: centre.dy - ringR * 1.26 * math.cos(angle) - 22,
                          child: IgnorePointer(
                            ignoring: _menu == _Menu.closed,
                            child: Opacity(
                              opacity: ((t - 0.7) / 0.3).clamp(0.0, 1.0),
                              child: button,
                            ),
                          ),
                        ),
                      Positioned(
                        left: (w - _pillWidth) / 2,
                        top: pillTop,
                        child: IgnorePointer(
                          child: Container(
                            width: _pillWidth,
                            height: _pillHeight,
                            decoration: BoxDecoration(
                              color: c.textTertiary,
                              borderRadius: BorderRadius.circular(
                                _pillHeight / 2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      );
    },
  );
}

/// The ring grown [t] (0–1) into the menu, in the page's coordinates (Figma
/// M07 C · Menu open · D): the ring (centre [c], radius [r]), a body to the
/// screen's edges from its top down to the art's bottom, and between them a
/// neck that curves tangent to both, as the pods' do (its radius a third of
/// the ring's). Closed, just the ring; growing, the body rises out of the
/// ring's top and widens as the neck forms.
/// In two steps over [t]: to 0.4 the necks curve out of the ring's top
/// into a lip across the screen; after, the body slides up from it.
/// Where shuffle and repeat sit on the buttons' arc (radius 1.26 [r]):
/// as far from the middle button as from the tray's edge (the neck's curve
/// beside them, or the body's side below it), found by halving.
double _sideAngle(Offset c, double r, double artBottom) {
  const half = 22.0; // a button's radius
  final arc = r * 1.26;
  final rf = r * 0.335, fy = artBottom + rf;
  final f = Offset(
    c.dx + math.sqrt(math.max(0, math.pow(r + rf, 2) - math.pow(fy - c.dy, 2))),
    fy,
  );
  double gap(double a) {
    final p = c + Offset(arc * math.sin(a), -arc * math.cos(a));
    final toMiddle = (p - (c - Offset(0, arc))).distance - 2 * half;
    var toEdge = (p - f).distance - rf - half;
    if (p.dy >= artBottom) toEdge = math.min(toEdge, f.dx - p.dx - half);
    return toMiddle - toEdge;
  }

  var lo = 0.2, hi = 1.2;
  for (var i = 0; i < 30; i++) {
    final mid = (lo + hi) / 2;
    gap(mid) > 0 ? hi = mid : lo = mid;
  }
  return lo;
}

Path _menuShape(Offset c, double r, double w, double artBottom, double t) {
  final ring = Path()..addOval(Rect.fromCircle(center: c, radius: r));
  if (t <= 0.001) return ring;
  final curve = HonuPod.growCurve;
  final out = curve.transform((t / 0.4).clamp(0.0, 1.0));
  final up = curve.transform(((t - 0.4) / 0.6).clamp(0.0, 1.0));
  final bottom = ui.lerpDouble(c.dy - r * 0.6, artBottom, out)!;
  // The body is a rounded bar from the start (a pod's body, not a flat
  // line), so the neck never ends in sharp tips; then it slides up.
  final thick = r * 0.4 * out;
  // Up to [phoneArtSide] below the screen's top, as far in as from its sides.
  final top = ui.lerpDouble(bottom - thick, phoneArtSide, up)!;
  final rf = math.max(0.5, r * 0.335 * out);
  final fy = bottom + rf;
  final dy = c.dy - fy;
  final fx = c.dx + math.sqrt(math.max(0, math.pow(r + rf, 2) - dy * dy));
  final half = math.max(
    ui.lerpDouble(r * 0.5, w / 2 - phoneArtSide, out)!,
    fx - c.dx + thick,
  );
  final a = math.atan2(c.dy - fy, c.dx - fx); // fillet centre to ring centre
  final p = math.atan2(fy - c.dy, fx - c.dx); // ring centre to fillet centre
  final low = Radius.circular(math.min(thick / 2, half - (fx - c.dx)));
  // Its top corners round as the screen's do, [phoneArtSide] inside them.
  final high = Radius.circular(
    ui.lerpDouble(low.x, _screenCorner - phoneArtSide, up)!,
  );
  final body = Path()
    ..addRRect(
      RRect.fromLTRBAndCorners(
        c.dx - half,
        top,
        c.dx + half,
        bottom,
        topLeft: high,
        topRight: high,
        bottomLeft: low,
        bottomRight: low,
      ),
    );
  final neck = Path()
    ..moveTo(fx, bottom)
    ..arcTo(
      Rect.fromCircle(center: Offset(fx, fy), radius: rf),
      -math.pi / 2,
      a - 1.5 * math.pi,
      false,
    )
    ..arcTo(Rect.fromCircle(center: c, radius: r), p, math.pi - 2 * p, false)
    ..arcTo(
      Rect.fromCircle(center: Offset(2 * c.dx - fx, fy), radius: rf),
      math.pi - a,
      a - 1.5 * math.pi,
      false,
    )
    ..close();
  final shape = Path.combine(PathOperation.union, body, neck);
  return Path.combine(PathOperation.union, shape, ring);
}

class _PathClip extends CustomClipper<Path> {
  _PathClip(this.path);
  final Path path;
  @override
  Path getClip(Size size) => path;
  @override
  bool shouldReclip(_PathClip old) => old.path != path;
}

/// The ring's plastic (Figma M07, "Ring · plastic (raised)") on the grown
/// [shape]: its socket fading as it grows, a drop shadow, the tint at 85 %,
/// a light-to-dark sheen, inner light above and shade below. The hole is
/// cut out; Figma's background blur is the BackdropFilter under it.
class _ShapePainter extends CustomPainter {
  const _ShapePainter({
    required this.shape,
    required this.centre,
    required this.ringR,
    required this.base,
    required this.socket,
  });
  final Path shape;
  final Offset centre;
  final double ringR;
  final Color base;
  final double socket;

  @override
  void paint(Canvas canvas, Size size) {
    final s = ringR / 148;
    final hole = Path()
      ..addOval(Rect.fromCircle(center: centre, radius: ringR * 0.55));
    final body = Path.combine(PathOperation.difference, shape, hole);
    final pen = _Plastic(canvas, s);
    if (socket > 0) {
      final disc = Path()
        ..addOval(Rect.fromCircle(center: centre, radius: 155 * s));
      canvas.drawPath(
        disc.shift(Offset(0, s)),
        Paint()..color = _white.withValues(alpha: 0.07 * socket),
      );
      canvas.drawPath(
        disc,
        Paint()..color = _black.withValues(alpha: 0.14 * socket),
      );
      pen.inner(disc, 3, 8, _black.withValues(alpha: 0.35 * socket));
    }
    canvas.drawPath(
      body.shift(Offset(0, 14 * s)),
      Paint()
        ..color = _black.withValues(alpha: 0.32)
        ..maskFilter = pen.blur(30),
    );
    canvas.drawPath(
      body,
      Paint()
        ..color = Color.alphaBlend(
          _white.withValues(alpha: 0.06),
          base,
        ).withValues(alpha: 0.85),
    );
    canvas.drawPath(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _white.withValues(alpha: 0.16),
            _black.withValues(alpha: 0.34),
          ],
        ).createShader(body.getBounds()),
    );
    pen.inner(body, 6, 11, _white.withValues(alpha: 0.16));
    pen.inner(body, -4, 18, _black.withValues(alpha: 0.32));
  }

  @override
  bool shouldRepaint(_ShapePainter old) =>
      old.shape != shape || old.base != base || old.socket != socket;
}

const _black = Color(0xFF000000);
const _white = Color(0xFFFFFFFF);

/// Figma's blur and inner shadow, at the wheel's scale [s].
class _Plastic {
  _Plastic(this.canvas, this.s);
  final Canvas canvas;
  final double s;

  // Figma's blur radius is about twice Flutter's sigma.
  MaskFilter blur(double r) => MaskFilter.blur(BlurStyle.normal, r * s / 2);

  void inner(Path shape, double dy, double r, Color c) {
    canvas.save();
    canvas.clipPath(shape);
    final out = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(shape.getBounds().inflate(60 * s))
      ..addPath(shape, Offset.zero);
    canvas.drawPath(
      out.shift(Offset(0, dy * s)),
      Paint()
        ..color = c
        ..maskFilter = blur(r),
    );
    canvas.restore();
  }
}

/// The wheel (Figma M07): a raised plastic ring in a soft socket, the base
/// showing through its hole. Taps on its quarters press MENU, previous,
/// next and play/pause (the hole plays and pauses too); a finger going round
/// it reports how far it has turned.
class _ClickWheel extends StatefulWidget {
  const _ClickWheel({
    required this.size,
    required this.base,
    required this.accent,
    required this.progress,
    required this.playing,
    required this.onMenu,
    required this.onPrevious,
    required this.onNext,
    required this.onPlayPause,
    required this.onScrub,
    required this.onScrubEnd,
    this.cover,
    this.film = false,
  });
  final Path? cover;

  /// A film's remote: back and on 10 seconds at the sides.
  final bool film;
  final double size;
  final Color base;
  final Color accent; // the art's, as the desktop queue's equaliser
  final double progress;
  final bool playing;
  final VoidCallback onMenu, onPrevious, onNext, onPlayPause;
  final ValueChanged<double> onScrub;
  final VoidCallback onScrubEnd;

  @override
  State<_ClickWheel> createState() => _ClickWheelState();
}

class _ClickWheelState extends State<_ClickWheel> {
  double _turned = 0; // turns since the finger went down
  double? _last; // the finger's last angle
  Offset _down = Offset.zero; // where the finger landed
  bool _moved = false; // far enough to be a turn, not a tap

  Offset get _centre => Offset(widget.size / 2, widget.size / 2);

  void _tap(Offset at) {
    final d = at - _centre;
    if (d.distance < widget.size * 0.26) return widget.onPlayPause();
    final a = math.atan2(d.dy, d.dx); // 0 = right, π/2 = down
    if (a.abs() < math.pi / 4) return widget.onNext();
    if (a.abs() > math.pi * 3 / 4) return widget.onPrevious();
    a < 0 ? widget.onMenu() : widget.onPlayPause();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = widget.size;
    Widget label(Widget child, Alignment where) => Align(
      alignment: where,
      child: Padding(padding: EdgeInsets.all(s * 0.1), child: child),
    );
    // The wheel takes the finger the moment it lands, so the page's swipe
    // back and Now Playing's swipe down never win a turn; it tells a tap
    // (barely moved) from a turn itself.
    return RawGestureDetector(
      gestures: {
        _EagerPan: GestureRecognizerFactoryWithHandlers<_EagerPan>(
          _EagerPan.new,
          (r) => r
            ..onStart = (e) {
              _down = e.localPosition;
              _moved = false;
              final d = e.localPosition - _centre;
              _last = math.atan2(d.dy, d.dx);
              _turned = 0;
            }
            ..onUpdate = (e) {
              if (!_moved && (e.localPosition - _down).distance < 12) return;
              _moved = true;
              final d = e.localPosition - _centre;
              final a = math.atan2(d.dy, d.dx);
              var step = a - (_last ?? a);
              // Across the ±π seam, the short way round.
              if (step > math.pi) step -= 2 * math.pi;
              if (step < -math.pi) step += 2 * math.pi;
              _last = a;
              _turned += step / (2 * math.pi);
              widget.onScrub(_turned);
            }
            ..onEnd = (_) {
              _moved ? widget.onScrubEnd() : _tap(_down);
            }
            ..onCancel = () {
              if (_moved) widget.onScrubEnd();
            },
        ),
      },
      child: SizedBox.square(
        dimension: s,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _WheelPainter(
                  base: widget.base,
                  progress: widget.progress.clamp(0.0, 1.0),
                  sage: widget.accent,
                  cover: widget.cover,
                ),
              ),
            ),
            label(
              Text(
                HonuText.label('Menu'),
                style: HonuPhoneText.label.copyWith(color: c.textSecondary),
              ),
              Alignment.topCenter,
            ),
            label(
              HonuIcon(
                widget.film ? HonuIcons.rw : HonuIcons.prev,
                size: 20,
                color: c.textPrimary,
              ),
              Alignment.centerLeft,
            ),
            label(
              HonuIcon(
                widget.film ? HonuIcons.ff : HonuIcons.next,
                size: 20,
                color: c.textPrimary,
              ),
              Alignment.centerRight,
            ),
            label(
              HonuIcon(
                widget.playing ? HonuIcons.pause : HonuIcons.play,
                size: 20,
                color: c.textPrimary,
              ),
              Alignment.bottomCenter,
            ),
          ],
        ),
      ),
    );
  }
}

/// A pan that wins the moment the finger lands (see the wheel).
class _EagerPan extends PanGestureRecognizer {
  _EagerPan();

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter({
    required this.base,
    required this.progress,
    required this.sage,
    this.cover,
    this.underTray = false,
  });
  final Color base;
  final double progress;
  final Color sage;
  final Path? cover; // the tray's shape: no seek ring under it

  /// Only the seek ring's part under [cover] (drawn beneath the tray).
  final bool underTray;

  // Figma's wheel (M07, "Click wheel"), sizes Figma's (310 with the
  // socket) scaled: the raised ridge, the sunken hole and the progress. The
  // socket and the plastic ring are [_ShapePainter]'s, as the ring grows
  // into the menu.
  @override
  void paint(Canvas canvas, Size size) {
    if (underTray) {
      canvas.clipPath(cover!);
      return _seek(canvas, size);
    }
    final s = size.width / 310;
    final o = size.center(Offset.zero);
    final ringR = 148 * s;
    final holeR = ringR * 0.55;
    final ridgeR = 139 * s;
    final pen = _Plastic(canvas, s);
    final blur = pen.blur;
    final inner = pen.inner;

    Path donut(Offset c, double outer, double inner) => Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: c, radius: outer))
      ..addOval(Rect.fromCircle(center: c, radius: inner));
    Path disc(Offset c, double r) =>
        Path()..addOval(Rect.fromCircle(center: c, radius: r));

    // The raised ridge and its soft shade.
    canvas.drawPath(
      donut(o.translate(0, 4 * s), ridgeR, ridgeR * 0.65),
      Paint()
        ..color = _black.withValues(alpha: 0.28)
        ..maskFilter = blur(10),
    );
    canvas.drawPath(
      donut(o, ridgeR, ridgeR * 0.65),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _white.withValues(alpha: 0.2),
            _white.withValues(alpha: 0.05),
          ],
        ).createShader(Rect.fromCircle(center: o, radius: ridgeR))
        ..maskFilter = blur(4),
    );

    // The hole: the base shows through, sunk, a hairline of light above.
    final hole = disc(o, holeR);
    canvas.drawPath(
      hole.shift(Offset(0, -s)),
      Paint()..color = _white.withValues(alpha: 0.1),
    );
    canvas.drawPath(hole, Paint()..color = _black.withValues(alpha: 0.06));
    inner(hole, 4, 10, _black.withValues(alpha: 0.35));

    // The seek ring, but not under the tray (drawn beneath it instead).
    canvas.save();
    if (cover case final cover?) {
      canvas.clipPath(
        Path.combine(
          PathOperation.difference,
          Path()..addRect(Offset.zero & size),
          cover,
        ),
      );
    }
    _seek(canvas, size);
    canvas.restore();
  }

  // The song's progress (Figma "Seek 4 · Sunken channel"): in the channel
  // between the ring and its socket, sunk (shaded from above), in the art's
  // colour.
  void _seek(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final s = size.width / 310;
    final o = size.center(Offset.zero);
    final ringR = 148 * s, socketR = 155 * s;
    canvas.drawArc(
      Rect.fromCircle(center: o, radius: (ringR + socketR) / 2),
      -math.pi / 2,
      progress * 2 * math.pi,
      false,
      Paint()
        ..color = sage.withValues(alpha: 0.95)
        ..style = PaintingStyle.stroke
        ..strokeWidth = socketR - ringR
        ..strokeCap = StrokeCap.butt,
    );
    _Plastic(canvas, s).inner(
      Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: o, radius: socketR)),
        Path()..addOval(Rect.fromCircle(center: o, radius: ringR)),
      ),
      2,
      3,
      _black.withValues(alpha: 0.45),
    );
  }

  @override
  bool shouldRepaint(_WheelPainter old) =>
      old.base != base ||
      old.progress != progress ||
      old.sage != sage ||
      old.cover != cover ||
      old.underTray != underTray;
}

/// The tray's contents: the tabs, then the queue or the lyrics.
class _Tray extends StatelessWidget {
  const _Tray({
    required this.music,
    required this.tint,
    required this.accent,
    required this.tab,
    required this.onTab,
    required this.lyrics,
    required this.position,
    required this.playingOn,
    required this.onPlayingOn,
  });
  final MusicPlayer music;
  final Color? tint;
  final PlayingOnPage? playingOn;
  final ValueChanged<PlayingOnPage?> onPlayingOn;
  final Color accent;
  final _Tab tab;
  final ValueChanged<_Tab> onTab;
  final List<({Duration? at, String text})> lyrics;
  final Duration position;

  @override
  Widget build(BuildContext context) {
    // This phone's music, even when the page shows another device's.
    final here = HonuServices.maybeOf(context)?.music;
    // Playing on and the jam take the queue's place in the tray.
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: playingOn != null && here != null
          ? PhonePlayingOn(
              key: const ValueKey('playing on'),
              music: here,
              page: playingOn!,
              onPage: onPlayingOn,
              onClose: () => onPlayingOn(null),
            )
          : music is RemoteFilm
          ? _Subtitles(
              key: ValueKey(music.current?.id),
              film: music as RemoteFilm,
            )
          : Column(
              key: const ValueKey('queue'),
              children: [
                const SizedBox(height: 4),
                _Tabs(tint: tint, tab: tab, onTab: onTab),
                const SizedBox(height: 12),
                Expanded(
                  child: tab == _Tab.queue
                      ? _QueueList(music: music, accent: accent)
                      : _Lyrics(lines: lyrics, position: position),
                ),
              ],
            ),
    );
  }
}

/// Queue | Lyrics, as the desktop's tabs: a plastic pill in the art's
/// colour, the chosen one a raised face.
class _Tabs extends StatelessWidget {
  const _Tabs({required this.tint, required this.tab, required this.onTab});
  final Color? tint;
  final _Tab tab;
  final ValueChanged<_Tab> onTab;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return IntrinsicWidth(
      child: Stack(
        children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, box) => PhonePlastic(
                size: box.biggest,
                blur: false,
                base: plasticBase(context, tint),
              ),
            ),
          ),
          Padding(
            // As tall as the search bar and tab bar (52), the chosen
            // tab inset as their faces are.
            padding: const EdgeInsets.all(
              (phoneControl - phoneControlFace) / 2,
            ),
            child: Row(
              children: [
                for (final (t, name) in [
                  (_Tab.queue, 'Queue'),
                  (_Tab.lyrics, 'Lyrics'),
                ])
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTab(t),
                    child: SizedBox(
                      height: phoneControlFace,
                      child: () {
                        final label = Container(
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 22),
                          child: Text(
                            name,
                            style:
                                (t == tab
                                        ? HonuPhoneText.bodyMedium
                                        : HonuPhoneText.body)
                                    .copyWith(
                                      fontSize: 13,
                                      color: t == tab
                                          ? c.textPrimary
                                          : c.textSecondary,
                                    ),
                          ),
                        );
                        return t == tab ? PhoneFace(child: label) : label;
                      }(),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The pod's round button (its shade and domed face), at 44.
class _TrayButton extends StatelessWidget {
  const _TrayButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.on = false,
  });
  final HonuIcons icon;
  final String label;
  final VoidCallback onPressed;
  final bool on;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 44,
    child: FittedBox(
      child: PodButton(
        icon: icon,
        semanticLabel: label,
        selected: on,
        onPressed: onPressed,
      ),
    ),
  );
}

/// The queue, as the desktop's: the playing song with the equaliser in the
/// art's colour, then Up next. Hold a song to lift it; drag it up or down
/// and let go to drop it there.
class _QueueList extends StatelessWidget {
  const _QueueList({required this.music, required this.accent});
  final MusicPlayer music;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final q = music.queue;
    final now = music.index;
    final next = now + 1;
    final upcoming = q.length - next;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (now >= 0 && now < q.length)
          PhoneQueueRow(
            track: q[now],
            jf: music.jellyfin,
            playing: true,
            paused: !music.playing,
            accent: accent,
            onTap: () {},
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 4),
          child: Text(
            HonuText.label(
              'Up next · $upcoming song${upcoming == 1 ? '' : 's'}',
            ),
            style: HonuPhoneText.label.copyWith(color: c.textTertiary),
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            padding: EdgeInsets.zero,
            itemCount: upcoming,
            proxyDecorator: (child, _, _) => DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0x1FFFFFFF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0x2EFFFFFF)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x66000000),
                    blurRadius: 24,
                    offset: Offset(0, 12),
                  ),
                ],
              ),
              child: child,
            ),
            onReorderItem: (from, to) {
              // The player moves a song one place at a time.
              var i = next + from;
              final target = next + to;
              while (i != target) {
                final by = target > i ? 1 : -1;
                music.move(i, by);
                i += by;
              }
            },
            itemBuilder: (_, i) => PhoneQueueRow(
              key: ValueKey((q[next + i].id, next + i)),
              track: q[next + i],
              jf: music.jellyfin,
              onTap: () => music.jumpTo(next + i),
            ),
          ),
        ),
      ],
    );
  }
}

/// A song as the queue lists it: art, name, artist, length.
class PhoneQueueRow extends StatelessWidget {
  const PhoneQueueRow({
    super.key,
    required this.track,
    required this.jf,
    required this.onTap,
    this.playing = false,
    this.paused = false,
    this.accent,
    this.onHold,
    this.subtitle,
    this.number,
  });

  /// Its place in a numbered list (an artist's top songs): shown in the
  /// bars' column, beside square art.
  final int? number;

  /// Under the name; its artist if null.
  final String? subtitle;
  final MediaItem track;
  final Jellyfin? jf;
  final VoidCallback onTap;

  /// Holding the song (its menu), where the row isn't dragged to reorder.
  final VoidCallback? onHold;
  final bool playing, paused;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final cover = track.cover;
    final bars = MusicEqualiser(moving: !paused, color: accent ?? c.accentSage);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onHold,
      child: Container(
        height: 60,
        margin: const EdgeInsets.symmetric(horizontal: 24),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.borderHairline)),
        ),
        child: Row(
          spacing: 12,
          children: [
            SizedBox(
              width: 26,
              child: playing
                  ? bars
                  : number == null
                  ? null
                  : Text(
                      '$number',
                      textAlign: TextAlign.center,
                      style: HonuPhoneText.label.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(number == null ? 4 : 0),
              child: SizedBox.square(
                dimension: 40,
                child: ColoredBox(
                  color: c.surfaceGlass,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (cover != null && jf != null)
                        HonuImage(
                          url: jf!.imageUrl(cover, maxWidth: 120),
                          headers: jf!.headers,
                          width: 120,
                          blurHash: track.artBlurHash,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        (playing
                                ? HonuPhoneText.bodyMedium
                                : HonuPhoneText.body)
                            .copyWith(color: c.textPrimary),
                  ),
                  if (subtitle ?? track.artist case final under?)
                    Text(
                      HonuText.label(under),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HonuPhoneText.label.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                ],
              ),
            ),
            Text(
              _time(track.runtime),
              style: HonuPhoneText.label.copyWith(color: c.textTertiary),
            ),
          ],
        ),
      ),
    );
  }
}

/// A film's MENU: its subtitles where the queue is, in the queue's rows.
class _Subtitles extends StatefulWidget {
  const _Subtitles({super.key, required this.film});
  final RemoteFilm film;

  @override
  State<_Subtitles> createState() => _SubtitlesState();
}

class _SubtitlesState extends State<_Subtitles> {
  List<MediaTrack>? _tracks;
  int? _chosen; // shortcut: only what was picked here, the box doesn't say

  @override
  void initState() {
    super.initState();
    final jf = widget.film.jellyfin, id = widget.film.current?.id;
    if (jf == null || id == null) return;
    jf
        .item(id)
        .then((i) => i.subtitleTracks, onError: (_) => const <MediaTrack>[])
        .then((t) => mounted ? setState(() => _tracks = t) : null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget row(String name, String detail, int index) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        widget.film.setSubtitles(index);
        setState(() => _chosen = index);
      },
      child: Container(
        height: 60,
        margin: const EdgeInsets.symmetric(horizontal: 24),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.borderHairline)),
        ),
        child: Row(
          spacing: 12,
          children: [
            SizedBox(
              width: 26,
              child: _chosen == index
                  ? HonuIcon(HonuIcons.check, size: 20, color: c.accentSage)
                  : null,
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        (_chosen == index
                                ? HonuPhoneText.bodyMedium
                                : HonuPhoneText.body)
                            .copyWith(color: c.textPrimary),
                  ),
                  if (detail.isNotEmpty)
                    Text(
                      HonuText.label(detail),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HonuPhoneText.label.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 4),
          child: Text(
            HonuText.label('Subtitles'),
            style: HonuPhoneText.label.copyWith(color: c.textTertiary),
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              row('Off', '', -1),
              for (final t in _tracks ?? const <MediaTrack>[])
                row(t.name, t.detail, t.index),
            ],
          ),
        ),
      ],
    );
  }
}

/// The lyrics where the queue was: the line being sung brighter and
/// bigger, kept in view (synced lyrics); otherwise all alike.
class _Lyrics extends StatefulWidget {
  const _Lyrics({required this.lines, required this.position});
  final List<({Duration? at, String text})> lines;
  final Duration position;

  @override
  State<_Lyrics> createState() => _LyricsState();
}

class _LyricsState extends State<_Lyrics> {
  final _keys = <int, GlobalKey>{};
  int _shown = -1;

  int get _current {
    var i = -1;
    for (final (j, l) in widget.lines.indexed) {
      if (l.at == null) return -1;
      if (l.at! <= widget.position) i = j;
    }
    return i;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (widget.lines.isEmpty) {
      return Center(
        child: Text(
          'No lyrics for this song',
          style: HonuPhoneText.body.copyWith(color: c.textTertiary),
        ),
      );
    }
    final now = _current;
    if (now != _shown && now >= 0) {
      _shown = now;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _keys[now]?.currentContext;
        if (ctx != null && ctx.mounted) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.4,
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      itemCount: widget.lines.length,
      itemBuilder: (_, i) {
        final on = i == now;
        final text = widget.lines[i].text;
        return Padding(
          key: _keys.putIfAbsent(i, GlobalKey.new),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 300),
            style: HonuPhoneText.body.copyWith(
              fontSize: on ? 22 : 18,
              color: on || now < 0 ? c.textPrimary : c.textTertiary,
            ),
            child: Text(text.isEmpty ? '♪' : text),
          ),
        );
      },
    );
  }
}
