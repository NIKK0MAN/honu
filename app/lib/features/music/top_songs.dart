// An artist's top songs, five to a page: swipe (or Left/Right on a row)
// for the next five, dots under them for the page. Desktop, TV and phone.
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/devices.dart';
import '../../core/playback/music.dart';
import '../../ui/motion.dart';
import '../../ui/theme.dart';

/// The song playing (here, or on the device the music went to) and whether
/// it's paused: which top song shows the equaliser.
({MediaItem? song, bool paused}) topSongPlaying(MusicPlayer? music) {
  final there = music?.active ?? false ? null : devices.elsewhere;
  return there == null
      ? (song: music?.current, paused: !(music?.playing ?? false))
      : (song: there.playing, paused: devices.pausedOf(there));
}

class TopSongsPager extends StatefulWidget {
  const TopSongsPager({
    super.key,
    required this.count,
    required this.rowHeight,
    required this.row,
    this.focusNodes,
    this.dot = 6,
    this.dotsInset = 0,
  });

  final int count;
  final double rowHeight;
  final Widget Function(int i) row;

  /// The rows' focus nodes (desktop, TV): Left/Right on a row turns the
  /// page, and a row taking focus brings its page in.
  final List<FocusNode>? focusNodes;
  final double dot;
  final double dotsInset;

  static const perPage = 5;

  @override
  State<TopSongsPager> createState() => _TopSongsPagerState();
}

class _TopSongsPagerState extends State<TopSongsPager> {
  final _pages = PageController();
  int _page = 0;

  int get _count =>
      (widget.count + TopSongsPager.perPage - 1) ~/ TopSongsPager.perPage;

  @override
  void initState() {
    super.initState();
    for (final n in widget.focusNodes ?? const <FocusNode>[]) {
      n.addListener(_follow);
    }
  }

  @override
  void dispose() {
    for (final n in widget.focusNodes ?? const <FocusNode>[]) {
      n.removeListener(_follow);
    }
    _pages.dispose();
    super.dispose();
  }

  /// A row on another page took focus: show its page.
  void _follow() {
    final i = widget.focusNodes!.indexWhere((n) => n.hasFocus);
    if (i < 0) return;
    final p = i ~/ TopSongsPager.perPage;
    if (p != _page && _pages.hasClients) _go(p);
  }

  Future<void> _go(int p) async {
    if (reduceMotion) return _pages.jumpToPage(p);
    await _pages.animateToPage(
      p,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  /// Left/Right on a row: the same row on the page beside, if there is one.
  Object? _turn(DirectionalFocusIntent intent) {
    final d = intent.direction;
    final nodes = widget.focusNodes!;
    final i = nodes.indexWhere((n) => n.hasFocus);
    final by = d == TraversalDirection.right
        ? 1
        : d == TraversalDirection.left
        ? -1
        : 0;
    final p = i ~/ TopSongsPager.perPage + by;
    if (i < 0 || by == 0 || p < 0 || p >= _count) {
      FocusManager.instance.primaryFocus?.focusInDirection(d);
      return null;
    }
    final to = math.min(
      p * TopSongsPager.perPage + i % TopSongsPager.perPage,
      widget.count - 1,
    );
    _go(p).then((_) {
      if (mounted) nodes[to].requestFocus();
    });
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final rows = math.min(widget.count, TopSongsPager.perPage);
    Widget pages = SizedBox(
      height: rows * widget.rowHeight,
      child: ScrollConfiguration(
        // A mouse drags it too, as a finger or trackpad does.
        behavior: ScrollConfiguration.of(context).copyWith(
          dragDevices: PointerDeviceKind.values.toSet(),
          scrollbars: false,
        ),
        child: PageView.builder(
          controller: _pages,
          itemCount: _count,
          // The pages beside stay built, so a row there can take focus.
          allowImplicitScrolling: true,
          onPageChanged: (p) => setState(() => _page = p),
          itemBuilder: (_, p) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (
                var i = p * TopSongsPager.perPage;
                i < math.min(widget.count, (p + 1) * TopSongsPager.perPage);
                i++
              )
                widget.row(i),
            ],
          ),
        ),
      ),
    );
    if (widget.focusNodes != null) {
      pages = Actions(
        actions: {
          DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
            onInvoke: _turn,
          ),
        },
        child: pages,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        pages,
        if (_count > 1)
          Padding(
            padding: EdgeInsets.fromLTRB(widget.dotsInset, 14, 0, 0),
            child: Row(
              spacing: widget.dot,
              children: [
                for (var p = 0; p < _count; p++)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _go(p),
                    child: Container(
                      width: widget.dot,
                      height: widget.dot,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: p == _page ? c.textPrimary : c.textTertiary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
