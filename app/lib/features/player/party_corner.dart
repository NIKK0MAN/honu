// Who's watching along, at the player's top right (Figma 09b), opposite the
// back button and as tall. As on Home, a face pops in as someone joins and
// shrinks away as they leave, their bead with it; a line says who.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/parties.dart';
import '../../ui/controls.dart';
import '../../ui/nav.dart' show MoreFace;
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../../ui/user_face.dart';
import '../social/friend_page.dart';
import '../social/presence.dart';
import 'video_parts.dart' show legibleShadows;

/// Between a round control at the player's top and the words beside it: the
/// back button and the title, the party's faces and its line.
const playerTopGap = 20.0;

class PartyCorner extends StatefulWidget {
  const PartyCorner({
    super.key,
    required this.jellyfin,
    required this.width,
    required this.onNews,
    required this.onMore,
  });

  final Jellyfin jellyfin;

  /// The room there is, the film's title included.
  final double width;

  /// Someone joined or left: the controls come up to show it.
  final VoidCallback onNews;

  /// The "+N" was pressed: everyone here.
  final VoidCallback onMore;

  @override
  State<PartyCorner> createState() => _PartyCornerState();
}

typedef _Someone = ({String id, String name});

class _PartyCornerState extends State<PartyCorner> {
  late final StreamSubscription<PartyNews> _sub;
  PartyNews? _news;
  Timer? _read, _due;

  /// The faces here, the host first (at the right end, where nobody pushes
  /// them along); those leaving stay until they've shrunk away.
  var _shown = <_Someone>[];
  final _leaving = <String>{};

  /// Where each one last sat, from the right end: they go from there.
  final _seats = <String, int>{};

  List<_Someone> get _now => [
    if (parties.current case final p?) ...[
      (id: p.hostId, name: p.hostName),
      ...p.members,
    ],
  ];

  @override
  void initState() {
    super.initState();
    _shown = _now;
    parties.addListener(_changed);
    _sub = parties.news.listen((news) {
      _read?.cancel();
      _read = Timer(const Duration(milliseconds: 3600), () {
        if (mounted) setState(() => _news = null);
      });
      setState(() => _news = news);
      widget.onNews();
      _changed();
    });
  }

  @override
  void dispose() {
    _read?.cancel();
    _due?.cancel();
    _sub.cancel();
    parties.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {}); // (how many are watching)
    final ids = {for (final p in _now) p.id};
    final gone = _shown.any(
      (p) => !ids.contains(p.id) && !_leaving.contains(p.id),
    );
    final came = _now.any((p) => !_shown.any((s) => s.id == p.id));
    if (_due != null || !gone && !came) return;
    // Once the controls are up, and who's going has been seen.
    _due = Timer(
      _shown.isEmpty
          ? Duration.zero
          : Duration(milliseconds: gone ? 1200 : 350),
      _follow,
    );
  }

  void _follow() {
    _due = null;
    if (!mounted) return;
    final now = _now;
    final ids = {for (final p in now) p.id};
    final going = [
      for (final p in _shown)
        if (!ids.contains(p.id)) p,
    ];
    setState(() {
      _leaving
        ..removeAll(ids)
        ..addAll([for (final p in going) p.id]);
      // Leavers keep their place in the list while they go.
      _shown = [
        for (final p in _shown)
          if (!ids.contains(p.id)) p else now.firstWhere((n) => n.id == p.id),
        for (final p in now)
          if (!_shown.any((s) => s.id == p.id)) p,
      ];
    });
    if (going.isEmpty) return;
    Timer(presenceMove, () {
      if (!mounted) return;
      setState(() {
        _shown = [
          for (final p in _shown)
            if (!_leaving.contains(p.id)) p,
        ];
        _leaving.clear();
      });
      _changed(); // (someone else meanwhile)
    });
  }

  /// At most [most] of [all]: the host, who the line is about, then those
  /// who joined last.
  List<_Someone> _some(List<_Someone> all, int most) {
    if (all.length <= most) return all;
    final about = {for (final p in _news?.people ?? const <_Someone>[]) p.id};
    final keep = {
      ...all.where((p) => about.contains(p.id)),
      all.first,
      ...all.skip(1).toList().reversed,
    }.take(most).toSet();
    return all.where(keep.contains).toList();
  }

  @override
  Widget build(BuildContext context) {
    final people = _now.length, news = _news;
    if (people == 0 && news == null && _shown.isEmpty) return const SizedBox();
    final who = switch (news?.people) {
      [final one] => one.name,
      final many? => '${many.length} people',
      null => '',
    };
    final line = switch (news?.change) {
      PartyChange.joined => '$who joined the party',
      PartyChange.left => '$who left the party',
      PartyChange.ended => 'The party ended',
      null when people > 0 => '$people watching',
      null => '',
    };
    // As Home's row, whose beads are 64 with 48 faces, 2 apart.
    final bead = controlHeight, face = controlFace;
    final step = bead * 66 / 64, gap = step - bead;
    // A narrow window: the line goes under the faces.
    final narrow = widget.width < 400;
    // Beside them, the line keeps at least 200 (two lines for a name), and
    // the title a third.
    final width = narrow ? widget.width : widget.width * 0.66;
    final room = ((width + gap - (narrow ? 0 : playerTopGap + 200)) / step)
        .floor()
        .clamp(2, 6); // five and "+N", as on Home
    final here = [
      for (final p in _shown)
        if (!_leaving.contains(p.id)) p,
    ];
    final staying = _some(here, here.length > room ? room - 1 : room);
    final more = here.length - staying.length;
    final beads = staying.length + (more > 0 ? 1 : 0);
    for (final (k, p) in staying.indexed) {
      _seats[p.id] = k;
    }
    final out = {
      for (final p in _shown)
        if (!staying.contains(p)) p.id,
    };
    final style = HonuText.labelStyle.copyWith(
      color: context.colors.textPrimary,
      shadows: legibleShadows,
    );
    final says = Semantics(
      liveRegion: news != null,
      child: AnimatedSwitcher(
        // One goes, then the next comes: two lines at once can't be read.
        duration: const Duration(milliseconds: 300),
        switchInCurve: const Interval(0.5, 1),
        switchOutCurve: const Interval(0.5, 1),
        layoutBuilder: (now, before) => Stack(
          alignment: narrow ? Alignment.topRight : Alignment.centerRight,
          children: [...before, ?now],
        ),
        child: Text(
          HonuText.label(line),
          key: ValueKey(line),
          maxLines: 2,
          textAlign: TextAlign.right,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ),
    );
    final most = step * 6;
    // Placed from the right end, which stays where it is.
    final faces = AnimatedContainer(
      duration: presenceMove,
      // The line's out of the way before a face is in it, and back after.
      curve: out.isEmpty ? Curves.easeOutCubic : Curves.easeInCubic,
      width: math.max(0, beads * step - gap),
      // Nobody left: the line under them moves up, level with the button.
      height: narrow && staying.isEmpty ? bead / 2 - 21 : bead,
      child: OverflowBox(
        alignment: Alignment.topRight,
        minWidth: most,
        maxWidth: most,
        minHeight: bead,
        maxHeight: bead,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: beads.toDouble()),
          duration: presenceMove,
          curve: presenceCurve,
          builder: (context, n, child) => CustomPaint(
            painter: PresenceBeads(
              n,
              context.colors.surfaceFloat,
              radius: bead / 2,
              at: (k) => Offset(most - bead / 2 - step * k, bead / 2),
            ),
            child: child,
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (more > 0)
                Positioned(
                  right: step * staying.length + (bead - face) / 2,
                  top: (bead - face) / 2,
                  width: face,
                  height: face,
                  child: PresenceFace(
                    name: '',
                    status: null,
                    face: (_) => MoreFace(more),
                    focusNode: null,
                    grows: true,
                    semanticLabel: '$more more watching',
                    onSelect: widget.onMore,
                  ),
                ),
              for (final p in _shown)
                AnimatedPositioned(
                  key: ValueKey(p.id),
                  duration: presenceMove,
                  curve: presenceCurve,
                  right:
                      step * (_seats[p.id] ?? staying.length) +
                      (bead - face) / 2,
                  top: (bead - face) / 2,
                  width: face,
                  height: face,
                  child: IgnorePointer(
                    ignoring: out.contains(p.id),
                    child: PresenceFace(
                      name: p.name,
                      status: null,
                      face: (_) => UserFace(
                        url: widget.jellyfin.userImageUrl(p.id, maxWidth: 240),
                        headers: widget.jellyfin.headers,
                        name: p.name,
                      ),
                      focusNode: null,
                      grows: true,
                      leaving: out.contains(p.id),
                      semanticLabel: p.name,
                      onSelect: () =>
                          openProfile(context, widget.jellyfin, p.id),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (narrow) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [faces, const SizedBox(height: 8), says],
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // As wide at most as beside a full row, so it doesn't wrap anew as
        // people come and go.
        ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: bead,
            maxWidth: math.max(0, width - room * step + gap - playerTopGap),
          ),
          child: Align(
            widthFactor: 1,
            heightFactor: 1,
            alignment: Alignment.centerRight,
            child: says,
          ),
        ),
        AnimatedContainer(
          duration: presenceMove,
          width: staying.isEmpty ? 0 : playerTopGap,
        ),
        faces,
      ],
    );
  }
}
