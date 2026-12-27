// Now Playing on a phone (Figma M07): the album art square across the top
// (hard cut), then the art's colour in plastic below it with the song, its
// artist, favourite and time, and an iPod-style click wheel: MENU on top,
// previous and next on the sides, play/pause at the bottom, the song's
// progress in sage round the edge. A finger going round the wheel seeks.
// MENU grows the ring itself up over the art (Figma M07 C · Menu open · D):
// one plastic shape, the ring, a curved neck as the pods have, and a body to
// the screen's edges holding the menu (queue, shuffle, repeat). A swipe down
// closes it. Sideways on an iPad: phone_now_playing_wide.dart.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../features/open_page.dart';
import '../features/playback/play.dart';

import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/devices.dart';
import '../core/playback/jams.dart';
import '../core/playback/music.dart';
import '../core/playback/remote_film.dart';
import '../ui/baked_paint.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/layout.dart' show closeOwnPage, phoneWindow, podScale;
import '../ui/paced_ticker.dart';
import '../ui/plastic.dart';
import '../ui/pod.dart';
import '../ui/sheet.dart' show SheetRadio;
import '../ui/theme.dart';
import '../features/music/jam_faces.dart';
import '../features/music/album_page.dart' show MusicEqualiser, MusicSeekBar;
import '../ui/tokens.dart';
import '../features/onboarding/services.dart';
import 'phone_details.dart' show PhoneTabsPill;
import 'phone_playing_on.dart';
import 'phone_song_menu.dart';
import 'phone_ui.dart';
import '../ui/focusable.dart';

part 'phone_click_wheel.dart';
part 'phone_now_playing_wide.dart';
part 'phone_queue.dart';

void openPhoneNowPlaying(BuildContext context, MusicPlayer music) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true, // up from the bottom; swipe down to close
        builder: (_) => nowPlayingPage(music),
      ),
    );

/// Opens the page of item [id] (the song's album or artist) over Now
/// Playing, once it's in, so back comes back here; offline, stays.
Future<void> _leaveFor(BuildContext context, Jellyfin jf, String? id) async {
  if (id == null) return;
  final nav = Navigator.of(context);
  final MediaItem item;
  try {
    item = await jf.item(id);
  } on JellyfinException {
    return;
  }
  if (!nav.mounted) return;
  nav.push(MaterialPageRoute<void>(builder: (_) => itemPage(jf, item)));
}

// The pull-down pill over the art.
const _pillWidth = 36.0, _pillHeight = 5.0;

/// The song's name's line height, so the heart beside it centres on it.
const _nameLine = 30.0;

/// The art's gap to the screen's sides; above it, under the camera, twice
/// that (the pull-down pill halfway). The menu's body keeps the same gap.
const phoneArtSide = 16.0;

enum _Menu { closed, list }

enum _Tab { queue, lyrics }

/// Where the seek ring goes from [shown] when the song is at [to]: a little
/// ahead of it (the song stalled), it waits there rather than jump back.
double seekRing(double shown, double to, Duration total) {
  final ahead = (shown - to) * total.inMilliseconds;
  return ahead > 0 && ahead < 2000 ? shown : to;
}

/// Where on the seek ring (0 to 1, clockwise from the top) a finger lands,
/// [d] from its centre. Just across the top from a song at its start or end
/// ([shown]) it's a little before 0 or past 1, not the ring's other end.
double ringAt(Offset d, double shown) {
  final at = (math.atan2(d.dx, -d.dy) / (2 * math.pi)) % 1.0;
  if (at > 11 / 12 && shown < 0.5) return at - 1;
  if (at < 1 / 12 && shown > 0.5) return at + 1;
  return at;
}

class PhoneNowPlaying extends StatefulWidget {
  const PhoneNowPlaying({super.key, required this.music});
  final MusicPlayer music;

  @override
  State<PhoneNowPlaying> createState() => _PhoneNowPlayingState();
}

class _PhoneNowPlayingState extends State<PhoneNowPlaying>
    with TickerProviderStateMixin {
  MusicPlayer get _music => widget.music;

  /// The seek ring's share of the song, moved smoothly: the player reports
  /// where it is only every quarter second (a remote's every second), so
  /// between reports it runs on from the last at the clock's pace and
  /// doesn't inch.
  final _progress = ValueNotifier(0.0);

  /// Paced to the ring ([_ringPace]): most frames wouldn't move it enough
  /// to see.
  late final _clock = PacedTicker(_tick, fps: _ringMost);
  static const _ringMost = 30.0;

  /// The ring's length in screen pixels, once laid out.
  double _ringPixels = 0;

  /// Redraws a second for the ring to move half a screen pixel each: about
  /// 24 for a 4 minute song, 2 for an hour.
  double _ringPace(Duration total) => _ringPixels == 0
      ? _ringMost
      : (2 * _ringPixels / (total.inMilliseconds / 1000)).clamp(1, _ringMost);

  /// How far a pull down has the page moved down, in points.
  late final _drop = AnimationController.unbounded(vsync: this);
  Duration _heard = Duration.zero; // where the player last said it was
  Duration _heardAt = Duration.zero; // the clock then

  void _tick(Duration now) {
    final v = _music.value;
    final total = v.duration;
    if (total == Duration.zero) {
      _progress.value = 0; // still opening
      return;
    }
    _clock.fps = _ringPace(total);
    if (v.position != _heard) {
      _heard = v.position;
      _heardAt = now;
    }
    // Run on at most a second and a half past a report, so a stall
    // doesn't run away.
    // Nor before the song's first heard: it ran, then jumped back.
    final on = v.isPlaying && !_music.starting
        ? Duration(
            microseconds: math.min((now - _heardAt).inMicroseconds, 1500000),
          )
        : Duration.zero;
    final at = _scrub ?? _heard + on;
    final to = (at.inMicroseconds / total.inMicroseconds).clamp(0.0, 1.0);
    _progress.value = _scrub == null
        ? seekRing(_progress.value, to, total)
        : to;
  }

  /// The clock runs only while the song does; paused, the ring moves just
  /// when the song is moved, and nothing is redrawn between.
  void _pace() {
    if (_music.value.isPlaying) {
      // Moved or reported: the ring goes there with this redraw.
      if (_clock.isActive) return _clock.soon();
      _heardAt = Duration.zero; // a clock started again counts from 0
      _clock.start();
    } else {
      _clock.stop();
      _tick(Duration.zero);
    }
  }

  _Menu _menu = _Menu.closed;

  _Tab _tab = _Tab.queue;

  /// The playing song's lyrics (fetched when it changes).
  List<({Duration? at, String text})> _lyrics = const [];
  String? _lyricsFor;

  void _fetchLyrics(Jellyfin jf, MediaItem track) {
    if (_lyricsFor == track.id) return;
    _lyricsFor = track.id;
    _lyrics = const [];
    downloads.lyrics(jf, track.id).then((lines) {
      if (mounted && _lyricsFor == track.id) setState(() => _lyrics = lines);
    }, onError: (_) {});
  }

  // About one and a half of the pods' grows (350 ms, was 550): necks out
  // and body up overlapping, in one quick motion.
  late final _grow = AnimationController(
    vsync: this,
    duration: HonuPod.growTime * 1.6,
  );

  /// Playing on, risen over the queue (null: down).
  PlayingOnPage? _playingOn;

  /// How far down the finger on the page has gone.
  double _dragged = 0;

  /// When a pull down at a list's top last did something.
  DateTime _pulled = DateTime(0);

  void _showTab(_Tab t) => setState(() => _tab = t);

  void _showPlayingOn(PlayingOnPage? p) => setState(() => _playingOn = p);

  void _togglePlayingOn() {
    if (_playingOn == null) devices.lookNow();
    _showPlayingOn(_playingOn == null ? PlayingOnPage.devices : null);
  }

  void _nextRepeat() => _music.repeat =
      MusicRepeat.values[(_music.repeat.index + 1) % MusicRepeat.values.length];

  void _setMenu(_Menu m) {
    setState(() {
      _menu = m;
      if (m == _Menu.closed) _playingOn = null;
    });
    m == _Menu.closed ? _grow.reverse() : _grow.forward();
  }

  @override
  void initState() {
    super.initState();
    _music.addListener(_pace);
    _pace();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Still while its page is covered by another.
    // Nor sideways, which has no ring.
    _clock.muted = !TickerMode.valuesOf(context).enabled || _wide;
  }

  @override
  void dispose() {
    _music.removeListener(_pace);
    _clock.dispose();
    _drop.dispose();
    _progress.dispose();
    _grow.dispose();
    super.dispose();
  }

  /// Closing, the music gone.
  bool _closed = false;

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

  /// The twelfth of a turn the finger is in, and whether the song's start
  /// or end has stopped it, for the wheel's feel.
  int? _slice;
  bool _atEdge = false;

  /// A click wheel's feel: a selection tick each twelfth of a turn, a light
  /// bump on reaching the start or end, and quiet while held there.
  void _feel(double turns, bool edge) {
    final slice = (turns * 12).floor();
    if (edge) {
      if (!_atEdge) HapticFeedback.lightImpact();
    } else if (_slice != null && slice != _slice) {
      HapticFeedback.selectionClick();
    }
    _atEdge = edge;
    _slice = slice;
  }

  Future<void> _favourite(MediaItem track) async {
    final jf = _music.jellyfin;
    if (jf == null) return;
    await toggleFavourite(jf, track, () {
      if (mounted) setState(() {});
    });
  }

  /// The song's name, its artist, and its heart.
  Widget _song(
    BuildContext context,
    MediaItem track,
    Color? tint,
    double nameSize, {
    int lines = 1,
  }) {
    final c = context.colors;
    final jf = _music.jellyfin!;
    final film = _film;
    final nameLine = _nameLine * nameSize / 24;
    return PhoneFixedText(
      child: Row(
        // The heart in line with the song's name.
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                // A song's name: its album; its artist:
                // theirs.
                TouchArea(
                  reach: const EdgeInsets.only(top: 12),
                  child: PhoneTap(
                    label: film ? track.title : track.name,
                    onTap: film
                        ? null
                        : () => _leaveFor(context, jf, track.albumId),
                    child: Text(
                      film ? track.title : track.name,
                      maxLines: lines,
                      overflow: TextOverflow.ellipsis,
                      style: HonuPhoneText.title.copyWith(
                        fontSize: nameSize,
                        height: nameLine / nameSize,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ),
                TouchArea(
                  reach: const EdgeInsets.only(bottom: 24, top: 4),
                  child: PhoneTap(
                    label: film ? _filmLine(track) : track.artist ?? '',
                    onTap: film
                        ? null
                        : () => _leaveFor(context, jf, track.artistRef?.id),
                    child: Text(
                      HonuText.label(
                        film ? _filmLine(track) : track.artist ?? '',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HonuPhoneText.label.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!film)
            // 44 to a finger: down beside the artist,
            // and over the name's end.
            TouchArea(
              reach: const EdgeInsets.only(left: 20),
              child: PhoneTap(
                label: track.isFavorite
                    ? 'Remove from favourites'
                    : 'Add to favourites',
                onTap: () => _favourite(track),
                child: Container(
                  height: phoneControl,
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    height: nameLine,
                    child: HonuIcon(
                      track.isFavorite
                          ? HonuIcons.heartFilled
                          : HonuIcons.heart,
                      size: 24,
                      // The wheel's colour, the art's.
                      color: track.isFavorite
                          ? artAccent(context, tint)
                          : c.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Sideways on an iPad, a song is laid out as the desktop's Now Playing
  /// (a film on another device keeps the wheel: the desktop has no page for
  /// one).
  bool get _wide => !_film && PhoneArtPage.side(context) > 0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _music,
    builder: (context, _) {
      final c = context.colors;
      final track = _music.current;
      if (track == null) {
        // The queue ran out (or was stopped elsewhere): this page goes, not
        // a sheet or page opened over it.
        if (!_closed) {
          _closed = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) closeOwnPage(context);
          });
        }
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
      final picture = cover == null
          ? ColoredBox(color: tint ?? c.surfaceGlass)
          : HonuImage(
              url: jf.imageUrl(cover, maxWidth: phoneArtPixels),
              headers: jf.headers,
              width: phoneArtPixels,
              blurHash: coverHash,
            );
      final top = MediaQuery.paddingOf(context).top;
      final bottom = MediaQuery.paddingOf(context).bottom;
      final value = _music.value;
      final at = _scrub ?? value.position;
      final total = value.duration;
      // No back button: a swipe down (anywhere but the wheel, which takes a
      // finger going round it) closes the menu, or the page. Around the
      // Scaffold, so its status-bar tap strip (over the pill) can't take
      // the finger first.
      return GestureDetector(
        onVerticalDragStart: _pullStart,
        onVerticalDragUpdate: _pullUpdate,
        onVerticalDragEnd: _pullEnd,
        onVerticalDragCancel: _pullCancel,
        child: AnimatedBuilder(
          animation: _drop,
          builder: (context, page) =>
              Transform.translate(offset: Offset(0, _drop.value), child: page),
          child: Scaffold(
            backgroundColor: base,
            body: PhoneArtPage(
              art: _wide
                  ? _SeekArt(music: _music, tint: tint, child: picture)
                  : picture,
              builder: (context) => _wide
                  ? _besideArt(context, track, tint, at)
                  : LayoutBuilder(
                      builder: (context, box) {
                        final w = box.maxWidth;
                        // The art beside it all: the song at the column's top, the
                        // wheel at its bottom.
                        final beside = PhoneArtPage.beside(context) != null;
                        final wide = phoneWide(context);
                        // An iPad's song is set bigger.
                        final nameSize = beside || wide ? 32.0 : 24.0;
                        final nameLine = _nameLine * nameSize / 24;
                        // Layout C: the page's colour behind the clock and camera, the
                        // full square art below, the song on the art, the time in the
                        // wheel's hole, the wheel as big as the room left.
                        // The pull-down pill (the page closes with a swipe down) as
                        // far below the camera as above the art, which moves down
                        // only that far.
                        final camera = math.max(
                          0.0,
                          top - 11,
                        ); // the island's bottom
                        // In a window, under its Back button, the pill level
                        // with that.
                        final under = phoneWindow
                            ? top + phoneBackRoom
                            : camera + 2 * phoneArtSide;
                        final pillTop =
                            (phoneWindow
                                ? top + 8 + phoneControl / 2
                                : camera + phoneArtSide) -
                            _pillHeight / 2;
                        final textHeight = 54 + nameLine - _nameLine;
                        // The art and the wheel keep an iPhone's proportions
                        // (370 to 295) on any screen: both grow and shrink with
                        // the room, neither at the other's cost.
                        final room =
                            box.maxHeight -
                            bottom -
                            under -
                            14 -
                            textHeight -
                            24;
                        final art = beside
                            ? 0.0
                            : math.min(
                                w - 2 * phoneArtSide,
                                // (Never less than nothing, sideways for a moment.)
                                math.max(120.0, room / 1.8),
                              );
                        // A tall, thin window: what's left over goes above and
                        // below them all.
                        final artTop =
                            under +
                            (phoneWindow && !beside
                                ? math.max(0, (room - art * 1.83 - 24) / 2)
                                : 0);
                        // The page's width as the tray has it: as wide as art
                        // narrower than the page, never less than a phone's.
                        final span = wide || phoneWindow
                            ? math.max(
                                art + 2 * phoneArtSide,
                                math.min(w, 402.0),
                              )
                            : w;
                        final artLeft = beside ? 24.0 : (w - art) / 2;
                        final artBottom = artTop + art;
                        // The song under the art.
                        final textTop = artBottom + 14;
                        final textBottom = textTop + textHeight;
                        // The wheel as big as the room left, as far below the song
                        // as above the phone's bottom.
                        final wheel = math.min(
                          beside ? w - 56 : art * 0.83,
                          // Beside the art, room over it for the tray's list.
                          box.maxHeight -
                              bottom -
                              textBottom -
                              (beside ? 250 : 24),
                        );
                        // Centred between the screen's bottom and where the song's
                        // letters end (the artist's 11 pt capitals, below the name and
                        // its 4 gap), not the text box's bottom, which is lower.
                        final inkBottom = textTop + nameLine + 4 + 11;
                        final wheelTop = beside
                            ? box.maxHeight - wheel - 28
                            : inkBottom +
                                  (box.maxHeight - inkBottom - wheel) / 2;
                        // The menu's body comes down over the art and the song, but
                        // stops high enough above the ring that its necks fit inside
                        // its sides ([phoneArtSide] in, as at its top).
                        final r = 148 * wheel / 310,
                            rf = r * 0.335,
                            thick = r * 0.4;
                        final neckOut = span / 2 - phoneArtSide - thick;
                        final menuBottom = math.min(
                          beside ? double.infinity : textBottom + 4,
                          wheelTop +
                              wheel / 2 -
                              rf -
                              math.sqrt(
                                math.max(
                                  0,
                                  math.pow(r + rf, 2) - neckOut * neckOut,
                                ),
                              ),
                        );
                        final centre = Offset(w / 2, wheelTop + wheel / 2);
                        final ringR = 148 * wheel / 310;
                        _ringPixels =
                            2 *
                            math.pi *
                            ringR *
                            MediaQuery.devicePixelRatioOf(context);
                        final side = _sideAngle(
                          Offset(w / 2, wheelTop + wheel / 2),
                          ringR,
                          menuBottom,
                        );
                        return AnimatedBuilder(
                          animation: _grow,
                          builder: (context, _) {
                            final t = _grow.value;
                            // The ring in the art's colour (the equaliser's), its
                            // labels dark or light to read on it; back to plastic as
                            // the tray grows out of it, so the tray's text reads.
                            final ring = artAccent(context, tint);
                            final open = (t / 0.4).clamp(0.0, 1.0);
                            final tray = trayColour(ring);
                            final ink = Color.lerp(
                              onColour(ring),
                              context.colors.textPrimary,
                              open,
                            )!;
                            // The seek ring beside it: light, so it parts from the
                            // ring; the art's colour once the ring is plastic again.
                            final seek = Color.lerp(
                              context.colors.textPrimary,
                              ring,
                              open,
                            )!;
                            final shape = _menuShape(
                              centre,
                              ringR,
                              span,
                              artTop,
                              menuBottom,
                              t,
                            );
                            return Stack(
                              fit: StackFit.expand,
                              children: [
                                Positioned(
                                  left: artLeft,
                                  top: artTop,
                                  width: art,
                                  height: art,
                                  // Its top corners round with the tray's as it
                                  // opens, so they don't poke out behind them.
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.vertical(
                                      top: Radius.circular(ringR * 0.2 * t),
                                    ),
                                    child: SizedBox.expand(
                                      child: beside ? null : picture,
                                    ),
                                  ),
                                ),
                                // The song under the art, in line with its edges.
                                Positioned(
                                  left: artLeft,
                                  right: artLeft,
                                  top: textTop,
                                  height: textBottom - textTop,
                                  child: // Gone as the menu grows (it no longer covers it).
                                  Opacity(
                                    opacity: (1 - 2 * t).clamp(0.0, 1.0),
                                    child: _song(
                                      context,
                                      track,
                                      tint,
                                      nameSize,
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
                                      child: ValueListenableBuilder(
                                        valueListenable: _progress,
                                        builder: (context, progress, _) =>
                                            _SeekRing(
                                              progress: progress,
                                              sage: seek,
                                              cover: shape.shift(
                                                Offset(
                                                  -(w - wheel) / 2,
                                                  -wheelTop,
                                                ),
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
                                            sigmaX:
                                                7 * (t / 0.4).clamp(0.0, 1.0),
                                            sigmaY:
                                                7 * (t / 0.4).clamp(0.0, 1.0),
                                          ),
                                          child: const SizedBox.expand(),
                                        ),
                                      ),
                                    ),
                                  ),
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: BakedPaint(
                                      bleed: 0, // the whole page
                                      painter: _ShapePainter(
                                        shape: shape,
                                        t: t,
                                        artTop: artTop,
                                        menuBottom: menuBottom,
                                        centre: centre,
                                        ringR: ringR,
                                        base: base,
                                        ring: ring,
                                        tray: tray,
                                        open: open,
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
                                    accent: seek,
                                    ink: ink,
                                    // The tray covers the seek ring where it grows out.
                                    cover: t > 0
                                        ? shape.shift(
                                            Offset(-(w - wheel) / 2, -wheelTop),
                                          )
                                        : null,
                                    progress: _progress,
                                    total: total,
                                    onSeek: _music.seekTo,
                                    playing: _music.playing || _music.starting,
                                    film: film,
                                    onMenu: () => _setMenu(
                                      _menu == _Menu.closed
                                          ? _Menu.list
                                          : _Menu.closed,
                                    ),
                                    onPrevious: _music.previous,
                                    onNext: _music.next,
                                    onPlayPause: _music.toggle,
                                    onScrub: (at) {
                                      if (total == Duration.zero) {
                                        return; // opening
                                      }
                                      // Once round is the whole song (or film): the
                                      // ring's end stays under the finger.
                                      _feel(at, at <= 0 || at >= 1);
                                      setState(
                                        () => _scrub = total * at.clamp(0, 1),
                                      );
                                      _pace();
                                    },
                                    onScrubEnd: () {
                                      if (_scrub case final to?) {
                                        _music.seekTo(to);
                                      }
                                      _slice = null;
                                      _atEdge = false;
                                      setState(() => _scrub = null);
                                      _pace();
                                    },
                                  ),
                                ),
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  top: wheelTop + wheel / 2 - 14,
                                  height: 28,
                                  child: IgnorePointer(
                                    // The song opening: the loader, then its time.
                                    child: AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 200,
                                      ),
                                      child: _music.starting
                                          ? PhoneLoading(size: 28, color: ring)
                                          : PhoneFixedText(
                                              child: Text(
                                                '${formatTime(at)} / ${formatTime(total)}',
                                                style: HonuPhoneText.label
                                                    .copyWith(
                                                      color: c.textSecondary,
                                                    ),
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                                // The tray, in the grown body (Figma M07 · Tray): the
                                // Queue | Lyrics tabs, then the queue or the lyrics.
                                // Pulled down past its top, a list closes the tray too
                                // (it takes the swipe otherwise).
                                Positioned(
                                  left: (w - span) / 2 + phoneArtSide,
                                  right: (w - span) / 2 + phoneArtSide,
                                  top: artTop,
                                  // The buttons' gap to the seek ring's outer edge, the same above
                                  // them to the queue.
                                  bottom:
                                      box.maxHeight -
                                      (centre.dy -
                                          (2 * ringR * 1.26 -
                                              ringR * 155 / 148)),
                                  child: IgnorePointer(
                                    ignoring: _menu == _Menu.closed,
                                    child: Opacity(
                                      opacity: ((t - 0.7) / 0.3).clamp(
                                        0.0,
                                        1.0,
                                      ),
                                      child:
                                          NotificationListener<
                                            OverscrollNotification
                                          >(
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
                                                      const Duration(
                                                        milliseconds: 700,
                                                      )) {
                                                _pulled = now;
                                                _playingOn != null
                                                    ? setState(
                                                        () => _playingOn = null,
                                                      )
                                                    : _setMenu(_Menu.closed);
                                              }
                                              return false;
                                            },
                                            // Closed, nothing in it moves: its
                                            // equaliser, unseen, redrew the page
                                            // on every frame.
                                            child: TickerMode(
                                              enabled: t > 0,
                                              child: _Tray(
                                                music: _music,
                                                accent: artAccent(
                                                  context,
                                                  tint,
                                                ),
                                                tab: _tab,
                                                onTab: _showTab,
                                                lyrics: _lyrics,
                                                position: at,
                                                playingOn: _playingOn,
                                                onPlayingOn: _showPlayingOn,
                                              ),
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
                                        onPressed: () =>
                                            _music.shuffle = !_music.shuffle,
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
                                      onPressed: _togglePlayingOn,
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
                                        onPressed: _nextRepeat,
                                      ),
                                    ),
                                ])
                                  Positioned(
                                    left:
                                        centre.dx +
                                        ringR * 1.26 * math.sin(angle) -
                                        22,
                                    top:
                                        centre.dy -
                                        ringR * 1.26 * math.cos(angle) -
                                        22,
                                    child: IgnorePointer(
                                      ignoring: _menu == _Menu.closed,
                                      child: Opacity(
                                        opacity: ((t - 0.7) / 0.3).clamp(
                                          0.0,
                                          1.0,
                                        ),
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
                                        color: c.textOnPlastic,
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
          ),
        ),
      );
    },
  );

  /// The page, while a pull down holds it (null: no pull, or one that
  /// closes the menu instead).
  PageRoute<dynamic>? _pulling;

  void _pullStart(DragStartDetails _) {
    _dragged = 0;
    final route = ModalRoute.of(context);
    // With the tray down, the page follows the finger, as the held menus:
    // back up before letting go, and it stays.
    if ((_menu == _Menu.closed || _wide) &&
        _playingOn == null &&
        route is PageRoute &&
        route.isCurrent &&
        !route.isFirst &&
        // Not while it's still rising (Flutter's own popGestureEnabled is
        // always false for a full-screen page like this one).
        route.animation!.isCompleted) {
      // Just short of open, so the page under it draws; this page then
      // moves with the finger itself, point for point (the route's own
      // slide eases, so it lagged the finger).
      _drop
        ..stop()
        ..value = 0;
      _pulling = route..handleStartBackGesture(progress: 0.999);
    }
  }

  void _pullUpdate(DragUpdateDetails e) {
    _dragged += e.delta.dy;
    if (_pulling != null) _drop.value = math.max(0.0, _dragged);
  }

  Future<void> _pullEnd(DragEndDetails e) async {
    final speed = e.primaryVelocity ?? 0;
    final route = _pulling;
    _pulling = null;
    if (route == null) {
      // A flick, or a slow drag far enough down.
      if (speed <= 300 && _dragged < 80) return;
      // Playing on goes down first, then the tray, then the page.
      if (_playingOn != null) return setState(() => _playingOn = null);
      _menu == _Menu.closed || _wide
          ? Navigator.of(context).maybePop()
          : _setMenu(_Menu.closed);
      return;
    }
    // A flick down, or let go a quarter of the way down while not going
    // back up: it closes. Otherwise it springs back.
    final height = context.size?.height ?? 1;
    final close = speed > 300 || (speed > -100 && _dragged > height / 4);
    if (!close) return _springBack(route);
    // On down at the finger's speed (at least a quick slide), then gone.
    final left = height - _drop.value;
    final ms = (left / math.max(speed, 1500) * 1000).clamp(120, 300).round();
    await _drop.animateTo(
      height,
      duration: Duration(milliseconds: ms),
      curve: Curves.easeOut,
    );
    final navigator = route.navigator;
    if (navigator == null) return;
    route.handleUpdateBackGestureProgress(progress: 0);
    navigator.pop();
    navigator.didStopUserGesture();
  }

  Future<void> _springBack(PageRoute<dynamic> route) async {
    await _drop.animateTo(
      0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
    route.handleCancelBackGesture();
  }

  void _pullCancel() {
    final route = _pulling;
    _pulling = null;
    if (route != null) _springBack(route);
  }
}

/// The ring grown [t] (0–1) into the menu, in the page's coordinates (Figma
/// M07 C · Menu open · D): the ring (centre [c], radius [r]), a body as wide
/// as the art from [artTop] down to [artBottom], and between them a
/// neck that curves tangent to both, as the pods' do (its radius a third of
/// the ring's). Closed, just the ring; growing, the body rises out of the
/// ring's top and widens as the neck forms.
/// In one overlapping motion over [t]: the necks curve out of the ring's
/// top into a lip as the body begins sliding up from it.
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

Path _menuShape(
  Offset c,
  double r,
  double w,
  double artTop,
  double artBottom,
  double t,
) {
  final ring = Path()..addOval(Rect.fromCircle(center: c, radius: r));
  if (t <= 0.001) return ring;
  // Overlapping, so it never stops between them: the body starts up while
  // the necks are still easing out (one motion, no pause at the lip).
  final out = Curves.easeOutCubic.transform((t / 0.5).clamp(0.0, 1.0));
  final up = Curves.easeInOut.transform(((t - 0.15) / 0.85).clamp(0.0, 1.0));
  final bottom = ui.lerpDouble(c.dy - r * 0.6, artBottom, out)!;
  // The body is a rounded bar from the start (a pod's body, not a flat
  // line), so the neck never ends in sharp tips; then it slides up.
  final thick = r * 0.4 * out;
  // Up to the art's top: as wide and as high as the art (Figma M07 · Tray ·
  // to the art's top).
  final top = ui.lerpDouble(bottom - thick, artTop, up)!;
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
  final body = Path()
    ..addRRect(
      RRect.fromLTRBAndCorners(
        c.dx - half,
        top,
        c.dx + half,
        bottom,
        topLeft: low,
        topRight: low,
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
    required this.t,
    required this.artTop,
    required this.menuBottom,
    required this.centre,
    required this.ringR,
    required this.base,
    required this.ring,
    required this.tray,
    required this.open,
    required this.socket,
  });
  final Path shape;

  /// What [shape] is made from ([_menuShape]): a path made again isn't
  /// equal to the last, though it's the same.
  final double t, artTop, menuBottom;
  final Offset centre;
  final double ringR;
  final Color base;

  /// The ring's colour, closed; [open] 1 is [tray], its dimmed self.
  final Color ring, tray;
  final double open;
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
    canvas.drawPath(body, Paint()..color = Color.lerp(ring, tray, open)!);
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
      old.t != t ||
      old.artTop != artTop ||
      old.menuBottom != menuBottom ||
      old.centre != centre ||
      old.ringR != ringR ||
      old.base != base ||
      old.ring != ring ||
      old.tray != tray ||
      old.open != open ||
      old.socket != socket;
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
