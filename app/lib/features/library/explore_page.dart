// Explore (Figma 19, 19b, 19c; PRD BR-7): a library as one endless wall of
// covers with space around each: posters for films and series, square album
// covers for music (the centre one's CD slides out from behind it), book
// covers in slightly different sizes, like real books. The left stick drifts freely, the D-pad jumps
// cover to cover; the cover nearest the centre lifts up and shows its title
// and year. A opens it, B exits. Follows the
// library's sort and filters and only loads covers near the screen.
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/input/gamepad_navigator.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../phone/phone_ui.dart' show PhoneIconButton;
import '../../ui/blurhash.dart';
import '../../ui/controls.dart';
import '../../ui/plastic.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/media.dart';
import '../../ui/sort_sheet.dart';
import '../music/cover_tint.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';

class ExplorePage extends StatefulWidget {
  const ExplorePage({
    super.key,
    required this.jellyfin,
    required this.title,
    required this.load,
    required this.onOpen,
    this.kind = ExploreKind.video,
  });

  /// A Movies or TV library, following its sort and filters.
  ExplorePage.library({
    super.key,
    required this.jellyfin,
    required Library library,
    required LibraryQuery query,
    required this.onOpen,
  }) : title =
           '${library.collectionType == 'tvshows' ? 'TV shows' : 'Movies'}'
           ' — Explore',
       kind = ExploreKind.video,
       load = ((start, limit) =>
           jellyfin.libraryItems(library, query, start: start, limit: limit));

  /// A music library's albums, following the Albums sort and filters.
  ExplorePage.music({
    super.key,
    required this.jellyfin,
    required String libraryId,
    required MusicQuery query,
    required this.onOpen,
  }) : title = 'Music — Explore',
       kind = ExploreKind.music,
       load = ((start, limit) => jellyfin.musicItems(
         libraryId,
         MusicKind.albums,
         query,
         start: start,
         limit: limit,
       ));

  final Jellyfin jellyfin;

  /// A books library, following its sort and filters.
  ExplorePage.books({
    super.key,
    required this.jellyfin,
    required String libraryId,
    required SortChoice<BookSort> choice,
    required this.onOpen,
  }) : title = 'Books — Explore',
       kind = ExploreKind.books,
       load = ((start, limit) => jellyfin.books(
         libraryId,
         sort: choice.sort,
         favourites: choice.only.contains('Favourites'),
         genre: choice.genre,
         start: start,
         limit: limit,
       ));

  /// The label top-left ("Movies — Explore").
  final String title;

  /// A page of the wall's items.
  final Future<({List<MediaItem> items, int total})> Function(
    int start,
    int limit,
  )
  load;

  final ExploreKind kind;
  final ValueChanged<MediaItem> onOpen;

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

/// Wall spacing (Figma 19, 19b): a cover every 300 px across, 380 px down;
/// album covers 340 across (room for the CD) and 330 down.
const _page = 60;

enum ExploreKind { video, music, books }

class _ExplorePageState extends State<ExplorePage>
    with SingleTickerProviderStateMixin {
  Jellyfin get _jf => widget.jellyfin;
  bool get _music => widget.kind == ExploreKind.music;
  bool get _books => widget.kind == ExploreKind.books;

  /// A phone's wall: the TV's, a little over half the size.
  static final _k = phoneLayout ? 0.6 : 1.0;
  double get _dx => (_music ? 340 : 300) * _k;
  // Posters and books are tall: on a phone, more room between rows for the
  // lifted one's caption.
  double get _dy => _music ? 330 * _k : 380 * (phoneLayout ? 0.7 : 1);
  Size get _cover =>
      (_music ? const Size(170, 170) : const Size(150, 225)) * _k;
  final _items = <int, MediaItem>{};
  final _asked = <int>{}; // pages requested
  int? _total;

  /// Wall size in covers; it wraps around both ways, so it never ends.
  int _cols = 1, _rows = 1;

  /// Where the camera is (in covers) and where it's heading.
  Offset _cam = Offset.zero;
  Offset _target = Offset.zero;
  late final Ticker _ticker;
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
    _loadPage(0);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  Future<void> _loadPage(int page) async {
    if (!_asked.add(page)) return;
    try {
      final r = await widget.load(page * _page, _page);
      if (!mounted) return;
      setState(() {
        if (_total == null) {
          _total = r.total;
          // Roughly as wide as tall on screen, at least a screen's width.
          final n = math.max(r.total, 1);
          _cols = n <= 7 ? n : math.sqrt(n * 1.6).ceil().clamp(7, 40);
          _rows = (n / _cols).ceil();
        }
        for (final (i, item) in r.items.indexed) {
          _items[page * _page + i] = item;
        }
      });
    } on JellyfinException {
      _asked.remove(page); // try again when it comes into view
    }
  }

  int _wrap(int v, int n) => ((v % n) + n) % n;

  /// The item index shown at a wall cell (the wall repeats).
  int _indexAt(int col, int row) {
    final n = _total ?? 0;
    if (n == 0) return 0;
    return (_wrap(row, _rows) * _cols + _wrap(col, _cols)) % n;
  }

  /// A trackpad swipe (two fingers, any direction) moves the wall with the
  /// fingers; let go and it carries on gliding, slowing like a puck on ice,
  /// then settles on the nearest cover. A slow, short swipe barely coasts.
  bool _panning = false;
  bool _touching = false; // a finger on a phone's wall
  Offset _fling = Offset.zero; // covers a second, while gliding
  DateTime _lastPan = DateTime(0); // wall clock, for a lost end
  Duration? _lastStamp; // the trackpad's own clock, for speed

  void _pan(PointerPanZoomUpdateEvent e) =>
      _moveBy(e.localPanDelta, e.timeStamp);

  void _moveBy(Offset delta, Duration stamp) {
    final by = -delta;
    final step = Offset(by.dx / _dx, by.dy / _dy);
    final last = _lastStamp;
    _lastStamp = stamp;
    _lastPan = DateTime.now();
    // The speed of the last few moves, smoothed; events that arrive
    // together (no time between) don't count, so bursts don't spike it.
    if (last != null) {
      final dt = (stamp - last).inMicroseconds / 1e6;
      if (dt > 0.004 && dt < 0.1) {
        final v = step / dt;
        _fling = Offset.lerp(
          _fling,
          v.distance > 30 ? v / v.distance * 30 : v,
          0.3,
        )!;
      }
    }
    _panning = true;
    setState(() => _cam += step);
  }

  void _letGo() {
    _panning = false;
    _lastStamp = null;
    // A pause before letting go means no glide.
    if (DateTime.now().difference(_lastPan).inMilliseconds > 80) {
      _fling = Offset.zero;
    }
    _target = Offset(_cam.dx.roundToDouble(), _cam.dy.roundToDouble());
  }

  /// A phone: the wall follows the finger and, let go, glides on at the
  /// flick's speed.
  void _touchStart(DragStartDetails _) {
    _touching = true;
    _fling = Offset.zero;
  }

  void _touchMove(DragUpdateDetails d) {
    _lastPan = DateTime.now();
    _panning = true;
    setState(() => _cam -= Offset(d.delta.dx / _dx, d.delta.dy / _dy));
  }

  void _touchEnd(DragEndDetails d) {
    _touching = false;
    final v = d.velocity.pixelsPerSecond;
    final f = Offset(-v.dx / _dx, -v.dy / _dy);
    _panning = false;
    _lastStamp = null;
    _fling = f.distance > 30 ? f / f.distance * 30 : f;
    _target = Offset(_cam.dx.roundToDouble(), _cam.dy.roundToDouble());
  }

  void _tick(Duration now) {
    final dt = _last == Duration.zero
        ? 0.016
        : (now - _last).inMicroseconds / 1e6;
    _last = now;
    // A swipe whose end never came (the pointer left the window): let go.
    // (A finger held still on a phone is still holding the wall.)
    if (_panning &&
        !_touching &&
        DateTime.now().difference(_lastPan).inMilliseconds > 250) {
      _letGo();
    }
    if (_panning) return;
    final stick = leftStick.value;
    var cam = _cam;
    if (_fling.distance > 0.6) {
      // Gliding: friction takes about 85% of the speed each second.
      cam += _fling * dt;
      _fling *= math.exp(-1.9 * dt);
      _target = Offset(cam.dx.roundToDouble(), cam.dy.roundToDouble());
    } else if (stick != Offset.zero) {
      // Drift: up to 4 covers a second at full tilt.
      cam += stick * 4 * dt;
      _target = Offset(cam.dx.roundToDouble(), cam.dy.roundToDouble());
    } else {
      // Glide to the chosen cover.
      final t = math.min(1.0, dt * 9);
      cam = Offset.lerp(cam, _target, t)!;
      if ((cam - _target).distance < 0.002) cam = _target;
    }
    if (cam != _cam) setState(() => _cam = cam);
  }

  MediaItem? get _centre => _items[_indexAt(_cam.dx.round(), _cam.dy.round())];

  void _move(TraversalDirection d) {
    // The stick drifts; its own step presses are ignored here.
    if (leftStick.value != Offset.zero) return;
    final step = switch (d) {
      TraversalDirection.left => const Offset(-1, 0),
      TraversalDirection.right => const Offset(1, 0),
      TraversalDirection.up => const Offset(0, -1),
      TraversalDirection.down => const Offset(0, 1),
    };
    _fling = Offset.zero;
    setState(() => _target += step);
  }

  /// Under the title: the year (films, series); artist and year (music).
  String? _subtitle(MediaItem item) {
    if (_books) {
      final line = [?item.author, if (item.year != null) '${item.year}'];
      return line.isEmpty ? null : line.join(' · ');
    }
    if (!_music) return item.years;
    final line = [?item.artist, if (item.year != null) '${item.year}'];
    return line.isEmpty ? null : line.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // The wall's middle: the screen's (540 on a 1080 screen).
    final screen = MediaQuery.sizeOf(context);
    final mid = screen.height / 2;
    // The TV's 1920 wide canvas; a phone's own width.
    final across = phoneLayout ? screen.width / 2 : 960.0;
    final reach = phoneLayout ? 3 : 2; // rows each way that can show
    final cx = _cam.dx.round(), cy = _cam.dy.round();
    final centre = _centre;
    final settled = (_cam - _target).distance < 0.05;
    final cells = <Widget>[];
    for (var row = cy - reach; row <= cy + reach; row++) {
      for (var col = cx - 4; col <= cx + 4; col++) {
        if (_total == null || _total == 0) break;
        final index = _indexAt(col, row);
        final item = _items[index];
        if (item == null) _loadPage(index ~/ _page);
        // Lift grows as a cover nears the centre.
        final dist = Offset(col - _cam.dx, row - _cam.dy).distance;
        final lift = (1 - dist).clamp(0.0, 1.0);
        final scale = 1 + 0.55 * lift;
        final x = across + (col - _cam.dx) * _dx;
        final y = mid + (row - _cam.dy) * _dy - 20;
        // Books come in a few sizes, like real ones.
        final size = _books && item != null
            ? _cover * (0.88 + (item.id.hashCode % 3).abs() * 0.08)
            : _cover;
        cells.add(
          Positioned(
            key: ValueKey((col, row)),
            left: x - size.width / 2,
            top: y - size.height / 2,
            width: size.width,
            height: size.height,
            // A click: on the centre cover, open it; on another, bring it
            // to the centre (a second click opens it).
            child: GestureDetector(
              onTap: () {
                if (col == cx && row == cy && settled) {
                  if (item != null) widget.onOpen(item);
                  return;
                }
                _fling = Offset.zero;
                setState(
                  () => _target = Offset(col.toDouble(), row.toDouble()),
                );
              },
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Transform.scale(
                  scale: scale,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // Music: the CD slides out from behind the centre cover
                      // once you've stopped on it (not on every cover passed).
                      // Only the centre one has a CD: the others' would be
                      // hidden behind their covers, and drawing (and
                      // colouring) one for every cover made the wall crawl.
                      if (_music && item != null && col == cx && row == cy)
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          left: settled && lift > 0.9 ? _cover.width * 0.3 : 0,
                          top: 3,
                          width: _cover.width - 6,
                          height: _cover.height - 6,
                          child: RepaintBoundary(
                            child: HonuDisc(tint: coverTint(_jf, item)),
                          ),
                        ),
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: c.surfaceGlass,
                            boxShadow: lift > 0.5 ? HonuEffects.lift(c) : null,
                          ),
                          // Its own layer: as the wall moves, the cover slides
                          // as drawn instead of being painted again each frame.
                          child: RepaintBoundary(
                            child: switch (widget.kind == ExploreKind.video
                                ? item?.poster
                                : item?.cover) {
                              null => null,
                              final art => HonuImage(
                                url: _jf.imageUrl(art, maxWidth: 360),
                                headers: _jf.headers,
                                width: 360,
                                blurHash: item?.blurHash(art),
                              ),
                            },
                          ),
                        ),
                      ),
                      // A book's spine: a soft shadow down its left edge
                      // (two-stop, like every gradient on the box).
                      if (_books)
                        const Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: 12,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [Color(0x66000000), Color(0x00000000)],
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
        );
      }
    }
    return Scaffold(
      // Actions above the focused node, so its presses reach them.
      body: Actions(
        actions: {
          DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
            onInvoke: (i) => _move(i.direction),
          ),
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => centre == null ? null : widget.onOpen(centre),
          ),
        },
        child: Focus(
          autofocus: true,
          child: Listener(
            // The whole page, gaps between covers too (and before they've
            // loaded): only covers would answer otherwise.
            behavior: HitTestBehavior.opaque,
            // Content follows the fingers (natural scrolling).
            onPointerPanZoomStart: (_) {
              _fling = Offset.zero;
              _lastStamp = null;
              _lastPan = DateTime.now();
            },
            onPointerPanZoomUpdate: _pan,
            onPointerPanZoomEnd: (_) => _letGo(),
            // A mouse wheel steps a cover per notch (a small drift would
            // only settle back where it was).
            onPointerSignal: (e) {
              if (e is! PointerScrollEvent) return;
              final d = e.scrollDelta;
              if (d.dx.abs() > d.dy.abs()) {
                _move(
                  d.dx > 0 ? TraversalDirection.right : TraversalDirection.left,
                );
              } else if (d.dy != 0) {
                _move(
                  d.dy > 0 ? TraversalDirection.down : TraversalDirection.up,
                );
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: phoneLayout ? _touchStart : null,
              onPanUpdate: phoneLayout ? _touchMove : null,
              onPanEnd: phoneLayout ? _touchEnd : null,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ...cells,
                  // Title and year under the lifted cover, once it settles.
                  if (centre != null)
                    Positioned(
                      // A caption about as wide as two covers.
                      left: phoneLayout ? 24 : 720,
                      right: phoneLayout ? 24 : 720,
                      top: mid - 20 + _cover.height * 1.55 / 2 + 12,
                      child: AnimatedOpacity(
                        opacity: settled ? 1 : 0,
                        duration: const Duration(milliseconds: 150),
                        child: Column(
                          spacing: 8,
                          children: [
                            Text(
                              centre.title,
                              textAlign: TextAlign.center,
                              // One line; a long title ends in "…".
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  (phoneLayout
                                          ? HonuPhoneText.body
                                          : HonuText.tileTitle)
                                      .copyWith(color: c.textPrimary),
                            ),
                            if (_subtitle(centre) case final line?)
                              Text(
                                HonuText.label(line),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    (phoneLayout
                                            ? HonuPhoneText.label
                                            : HonuText.labelStyle)
                                        .copyWith(color: c.textTertiary),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (phoneLayout) ...[
                    // The one back button left on the phone: the wall pans
                    // every way, so there's no swipe back here.
                    Positioned(
                      left: 24,
                      top: MediaQuery.paddingOf(context).top + 24,
                      child: PhoneIconButton(
                        icon: HonuIcons.back,
                        semanticLabel: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                    // Where you are, beside back.
                    Positioned(
                      left: 80,
                      top: MediaQuery.paddingOf(context).top + 24,
                      height: 40,
                      child: Center(
                        child: Text(
                          HonuText.label(widget.title),
                          style: HonuPhoneText.label.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ] else
                    Positioned(
                      left: backLeft,
                      top: 60,
                      child: Row(
                        spacing: 16,
                        children: [
                          // Desktop: a way out with the mouse (B or Esc too).
                          if (desktopLayout)
                            ExcludeFocus(
                              child: HonuIconButton(
                                icon: HonuIcons.back,
                                semanticLabel: 'Back',
                                onPressed: () =>
                                    Navigator.of(context).maybePop(),
                              ),
                            ),
                          // Where you are: a groove in the plastic, as the search
                          // field, as tall as the back button.
                          PlasticPill(
                            base: c.surfaceFloat,
                            child: Padding(
                              padding: EdgeInsets.all(
                                (controlHeight - controlFace) / 2,
                              ),
                              child: PlasticGroove(
                                child: Container(
                                  height: controlFace,
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 22,
                                  ),
                                  child: Text(
                                    widget.title,
                                    style: HonuText.tileTitle.copyWith(
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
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
      ),
    );
  }
}
