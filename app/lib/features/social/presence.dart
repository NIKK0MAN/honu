// The top-right of Home (Figma 04, 15, 04d):
// online friends' avatars, then yours. Pressing one opens its pod: the
// avatar glides and grows into the pod's circle, the others shrink and sit
// on the pill, then the pill fades in (the mini player's disc moves the
// same way). A friend's pod: what they're watching. Yours: your status
// and Settings. Back closes it the other way round. A jam nearby, or an
// invite to one (Figma 11l), opens the same way as the host's pod
// with Join and Decline, without holding focus: the bumpers and Right from
// the nav bar reach it.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:material_ui/material_ui.dart';

import '../../core/image_store.dart' show serverImage;
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/jams.dart';
import '../../core/playback/parties.dart';
import '../../ui/controls.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/marquee.dart';
import '../../phone/phone_sort_sheet.dart' show PhoneSheet, showPhoneSheet;
import '../../ui/nav.dart';
import '../../ui/sheet.dart';
import '../../ui/message.dart';
import '../../ui/plastic.dart';
import '../../ui/pod.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../../ui/user_face.dart';
import 'social.dart';

// Places on the 1920×1080 canvas (Figma 04 and 04d).
// Your avatar: with its plastic collar (a sixth of it each side) as tall
// as the nav bar (82) and centred on it (y 95), the collar's right edge on
// the 96 margin.
// A phone: the beads at the pod's scale, so yours is 44 points, the
// phone's button size.
double get _k => phoneLayout ? podScale : 1;
double get _meSize => _meBead * 48 / 64;
Rect get _meRect => Rect.fromLTWH(
  1824 - _meBead + (_meBead - _meSize) / 2,
  95 - _meSize / 2,
  _meSize,
  _meSize,
);
// Friends in the row (Figma "Soft · Avatar beads", B cluster): each in a
// bead of plastic 64 across, 2 apart, joined to yours by a neck; the
// beads centred on the nav bar like yours.
double get _meBead => 82 * _k;
double get _bead => 64 * _k;
double get _beadStep => _bead + 2 * _k;
double get _rowSize => 48 * _k;
double get _meBeadLeft => 1824.0 - _meBead;
double _beadCentre(int k) => _meBeadLeft - 2 * _k - _bead / 2 - _beadStep * k;
// The pod's top lines up with the nav bar's (Figma had it at 70).
const _podTop = 54.0;
// Its right end stays at 1824 when pods are scaled ([podScale], desktop).
Offset get _podAt => Offset(1824 - podSize.width, _podTop);
// Inside the circle's plastic collar, as the play disc is.
Rect get _circle => Rect.fromLTWH(
  _podAt.dx + 19 * podScale,
  _podTop + 19 * podScale,
  112 * podScale,
  112 * podScale,
);
// Nested avatars perch on the pill (Figma "A3 · Perch between"): a third of
// them over its top edge, the last centred between the pill's last two
// buttons, others stepping left as the buttons do; as the mini player's disc
// does on a page's pod.
double get _nestSize => podPerchSize * podScale;
double get _nestStep => podPerchStep * podScale;
double get _nestRight => 1824 - (660 - podPerchX - podPerchSize / 2) * podScale;
double get _nestTop => _podTop + (13.667 - podPerchSize / 2) * podScale;

// As the mini player's disc and pill.
const _fade = Duration(milliseconds: 150);
const presenceMove = Duration(milliseconds: 300);
const presenceCurve = Curves.easeInOutCubic;

/// Your own avatar's id among the people shown.
const _meId = '';

class Presence extends StatefulWidget {
  const Presence({
    super.key,
    required this.social,
    required this.onSettings,
    required this.onOpen,
    required this.onProfile,
    this.onPodChanged,
    this.onPodClosed,
    this.onPodBottom,
  });

  final Social social;

  /// A pod opened (true) or closed: the phone dims the page under it.
  final ValueChanged<bool>? onPodChanged;

  /// A pod that was closing has fully closed: the pill gone and the
  /// avatars home (not called if it opens again on the way).
  final VoidCallback? onPodClosed;

  /// Where the open pod ends, down this 1920-wide canvas, as it really lays
  /// out (taller with a menu or perches), each time that changes: the
  /// phone's Music mode makes room under it.
  final ValueChanged<double>? onPodBottom;

  /// The canvas's own size (its avatars and pod are placed on it).
  static const canvas = Size(1920, 300);

  /// The pod's top on [canvas].
  static const podTop = _podTop;

  /// A friend's avatar pressed in their pod: their profile (user id). The
  /// pod is still open on return.
  final ValueChanged<String> onProfile;

  /// The status pod's settings button; the pod is still open on return.
  final Future<void> Function() onSettings;

  /// A friend's pod's details button: opens what they're playing (the
  /// show, film or album, by item id).
  final ValueChanged<String> onOpen;

  @override
  State<Presence> createState() => PresenceState();
}

class PresenceState extends State<Presence> {
  Social get _social => widget.social;
  Jellyfin get _jf => _social.jellyfin;
  final _me = FocusNode();

  /// Online friends' avatars, by user id.
  final _friendNodes = <String, FocusNode>{};

  /// The status pod: the four statuses, then Settings.
  final _statusNodes = List.generate(5, (_) => FocusNode());

  /// A friend's pod: details of what they're playing.
  final _details = FocusNode();

  /// The jam pod's buttons.
  final _join = FocusNode(), _notNow = FocusNode();

  /// A jam to join, shown as its host's pod (while no other pod is open).
  _Invite? get _offer => _open == null ? _invite() : null;

  /// A watch party invite first (Figma 16b), else a jam (11l). None in
  /// Do not disturb; a live one shows again when you're back.
  _Invite? _invite() {
    if (_social.mine == HonuStatus.doNotDisturb) return null;
    if (parties.offer case final p?) {
      return (
        hostId: p.hostId,
        hostName: p.hostName,
        line: p.title.isEmpty ? 'Watch party' : 'Watch party · ${p.title}',
        join: () async {
          final problem = await parties.join(p);
          if (problem == null || !mounted) return;
          // A phone: up from the bottom in its plastic, as its sheets.
          if (phoneLayout) {
            showPhoneSheet<void>(
              context,
              (_) => PhoneSheet(
                eyebrow: 'Watch party',
                title: 'Couldn’t join',
                children: [
                  Text(
                    problem,
                    style: HonuPhoneText.body.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            );
            return;
          }
          showHonuSheet<void>(
            context,
            HonuMessage(
              icon: HonuIcons.users,
              compact: true,
              title: 'Couldn’t join',
              body: problem,
            ),
          );
        },
        decline: () => parties.decline(p),
      );
    }
    if (jams.offer case final o?) {
      return (
        hostId: o.jam.hostId,
        hostName: o.jam.hostName,
        line: o.invited ? 'Started a jam' : 'Jam nearby',
        join: () => jams.join(o.jam),
        decline: () => jams.dismiss(o.jam),
      );
    }
    return null;
  }

  /// The invite on screen: trails [_invite] so it can come forward and
  /// fade away as the other pods do.
  _Invite? _shownOffer;

  /// Who sits in the circle: the open pod's person, or a jam's host.
  String? get _center => _open ?? _shownOffer?.hostId;

  /// Whose pod the avatars sit in. Trails [_open]: the beads fade first,
  /// then the avatars move, then the pill comes forward (and back again).
  String? _placed;

  /// Friends on screen, in order; ones going offline stay a moment to fade.
  final _shown = <Friend>[];
  final _leaving = <String>{};

  /// At most this many friends in the row; a "+N" bead past them shows
  /// the next ones (and, after the last, the first again).
  int get _max {
    if (phoneLayout) return 3;
    if (!narrowDesktop(context)) return 5;
    // What's left right of the nav, open to type in and with Downloads (912
    // in all), but for your bead and the "+N".
    final room = MediaQuery.sizeOf(context).width - 96 - _meBead - 912;
    return (room ~/ _beadStep - 1).clamp(1, 5);
  }

  int _page = 0;
  final _more = FocusNode();

  List<String> get _present => [
    for (final f in _shown)
      if (!_leaving.contains(f.id)) f.id,
  ];

  /// The friends in the row now (this page of [_present]).
  List<String> get _visible {
    final all = _present;
    if (all.length <= _max) return all;
    final start = _page * _max < all.length ? _page * _max : 0;
    return all.sublist(start, (start + _max).clamp(0, all.length));
  }

  bool get _overflow => _present.length > _max;

  void _nextPage() => setState(
    () => _page = (_page + 1) * _max < _present.length ? _page + 1 : 0,
  );

  /// Whose pod is open (a friend's id, or [_meId]); null: none.
  String? _open;

  /// The pill is showing (it trails [_open] so the parts move in turn).
  bool _pill = false;
  Timer? _step;

  @override
  void initState() {
    super.initState();
    _social.addListener(_changed);
    jams.addListener(_jamChanged);
    parties.addListener(_jamChanged);
    _sync();
    // An invite already waiting: shown as it is, no journey.
    _shownOffer = _invite();
    _hadOffer = _shownOffer != null;
    _placed = _shownOffer?.hostId;
    _pill = _hadOffer;
  }

  bool _hadOffer = false;
  void _jamChanged() {
    final has = _invite() != null;
    // Gone while its buttons had focus (joined, or over): back to the nav.
    if (_hadOffer && !has && _showing && (_join.hasFocus || _notNow.hasFocus)) {
      _me.requestFocus();
    }
    final came = has && !_hadOffer, went = !has && _hadOffer;
    _hadOffer = has;
    setState(() {
      if (has) _shownOffer = _invite();
      if (went && _open != null) _shownOffer = null;
    });
    if (_open != null) return;
    if (came) _comeForward(_shownOffer!.hostId);
    if (went) _goBack(() => _shownOffer = null);
  }

  /// The beads fade, then the avatars move round [id]'s circle, then the
  /// pill comes forward ([then] once it's there).
  void _comeForward(String id, [VoidCallback? then]) {
    _step?.cancel();
    setState(() => _pill = false);
    void pill() => _step = Timer(presenceMove, () {
      if (!mounted) return;
      setState(() => _pill = true);
      then?.call();
    });
    if (_placed == id) return pill();
    _step = Timer(_fade, () {
      if (!mounted) return;
      setState(() => _placed = id);
      pill();
    });
  }

  /// The reverse: the pill fades, the avatars go home, then [done] (the
  /// beads come back once nothing sits in the circle).
  void _goBack(VoidCallback done) {
    _step?.cancel();
    setState(() => _pill = false);
    _step = Timer(PodFade.time, () {
      if (!mounted) return;
      setState(() => _placed = null);
      _step = Timer(presenceMove, () {
        if (!mounted) return;
        setState(done);
        // An invite waiting behind the pod that just closed.
        final o = _shownOffer;
        if (_open == null && o != null) _comeForward(o.hostId);
      });
    });
  }

  void _changed() {
    setState(_sync);
    _jamChanged(); // your status may hide or bring back an invite
  }

  /// The bumpers' stops after the nav bar: online friends, then you.
  /// A jam to join: only its two buttons (the avatars wait).
  List<FocusNode> get order => [
    if (_offer != null) ...[
      _join,
      _notNow,
    ] else ...[
      if (_overflow) _more,
      for (final id in _visible) _friendNodes[id]!,
      _me,
    ],
  ];

  /// A pod is open: nothing else takes focus until Back.
  bool get statusOpen => _open != null;

  /// Back with a pod open closes it (true: Back was used).
  bool back() {
    if (_open == null) return false;
    _close();
    return true;
  }

  void _openPod(String id) {
    setState(() => _open = id);
    widget.onPodChanged?.call(true);
    _comeForward(id, () {
      // No focus to show on a touch screen (phone).
      if (id == _meId && !phoneLayout) {
        // Settings first (at the pill's right end).
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _statusNodes.last.requestFocus();
        });
      }
    });
  }

  /// This page is the one on screen (not under a profile or details).
  bool get _showing => ModalRoute.of(context)?.isCurrent ?? true;

  void _close() {
    final was = _open;
    widget.onPodChanged?.call(false);
    _step?.cancel();
    // Focus back to the avatar before the pill's buttons stop taking it:
    // in between it would fall to the nav bar (its pill flashed).
    // Only while Home is showing: a friend leaving while you're on their
    // profile mustn't pull focus to the page underneath.
    if (_showing && !phoneLayout) {
      (was == _meId ? _me : _friendNodes[was])?.requestFocus();
    }
    _goBack(() {
      _open = null;
      widget.onPodClosed?.call();
    });
  }

  /// Follows who's online: newcomers pop in, leavers fade out (a moment
  /// later they're gone), and a focused or open leaver hands back to you.
  void _sync() {
    final now = _social.available ? _social.online : const <Friend>[];
    final ids = {for (final f in now) f.id};
    for (final f in now) {
      _friendNodes.putIfAbsent(f.id, FocusNode.new);
      _leaving.remove(f.id);
    }
    final kept = [
      ...now,
      // Leavers keep their place in the list while they fade.
      for (final f in _shown)
        if (!ids.contains(f.id)) f,
    ];
    for (final f in kept) {
      if (ids.contains(f.id) || _leaving.contains(f.id)) continue;
      _leaving.add(f.id);
      if (_open == f.id) _close();
      if (_showing && (_friendNodes[f.id]?.hasFocus ?? false)) {
        _me.requestFocus();
      }
      Timer(presenceMove, () {
        if (!mounted || !_leaving.remove(f.id)) return;
        setState(() => _shown.removeWhere((s) => s.id == f.id));
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _friendNodes.remove(f.id)?.dispose(),
        );
      });
    }
    _shown
      ..clear()
      ..addAll(kept);
  }

  @override
  void dispose() {
    _step?.cancel();
    _social.removeListener(_changed);
    jams.removeListener(_jamChanged);
    parties.removeListener(_jamChanged);
    _me.dispose();
    _more.dispose();
    for (final n in [
      ..._friendNodes.values,
      ..._statusNodes,
      _details,
      _join,
      _notNow,
    ]) {
      n.dispose();
    }
    super.dispose();
  }

  /// One size for every place an avatar sits (row, pill, circle): asking
  /// by the animated size fetched and decoded a new picture each frame.
  Widget _face(String id, String name, int _) => UserFace(
    url: _jf.userImageUrl(id, maxWidth: 240),
    headers: _jf.headers,
    name: name,
  );

  final _last = <String, Rect>{};

  /// Where each person sits: in the row, or (a pod open) in its circle
  /// and nested on the pill. Leavers fade where they were.
  Map<String, Rect> _places() {
    final present = _visible;
    final out = <String, Rect>{};
    final center = _placed;
    // Friends on another page wait inside the "+N" bead.
    for (final id in _present) {
      if (!present.contains(id)) out[id] = _moreRect;
    }
    if (center == null) {
      final n = present.length;
      for (final (i, id) in present.indexed) {
        out[id] = Rect.fromCenter(
          center: Offset(_beadCentre(n - 1 - i), 95),
          width: _rowSize,
          height: _rowSize,
        );
      }
      out[_meId] = _meRect;
    } else {
      final others = [
        for (final id in [...present, _meId])
          if (id != center) id,
      ];
      final m = others.length;
      for (final (k, id) in others.indexed) {
        out[id] = Rect.fromLTWH(
          _nestRight - _nestSize - _nestStep * (m - 1 - k),
          _nestTop,
          _nestSize,
          _nestSize,
        );
      }
      out[center] = _circle;
    }
    for (final id in _leaving) {
      out[id] = _last[id] ?? _meRect;
    }
    _last
      ..clear()
      ..addAll(out);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final places = _places();
    final open = _open;
    final offer = open == null ? _shownOffer : null;
    final center = _center;
    // The host isn't among the avatars (not online to you): their own face.
    final hostApart = offer != null && !_shown.any((f) => f.id == offer.hostId);
    final friend = _shown.where((f) => f.id == open).firstOrNull;
    final myName = _jf.userName ?? 'You';
    return Actions(
      // With a pod open, focus stays in it: arrows only walk the status
      // pod's buttons, and the bumpers wait.
      actions: {
        if (open != null) ...{
          DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
            onInvoke: (i) {
              if (open == _meId) {
                _moveInPod(i.direction);
              } else if (i.direction == TraversalDirection.right &&
                  (_friendNodes[open]?.hasPrimaryFocus ?? false) &&
                  _details.context != null) {
                _details.requestFocus();
              } else if (i.direction == TraversalDirection.left &&
                  _details.hasPrimaryFocus) {
                _friendNodes[open]?.requestFocus();
              }
              return null;
            },
          ),
          TabIntent: CallbackAction<TabIntent>(onInvoke: (_) => null),
        },
      },
      child: Stack(
        children: [
          // A click anywhere else closes the open pod (the click goes no
          // further, like any popover).
          if (open != null)
            Positioned.fill(
              child: Semantics(
                container: true,
                button: true,
                label: 'Close',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _close,
                  onSecondaryTap: _close,
                ),
              ),
            ),
          // The pod: the pill fades in once the avatar has arrived.
          if (open != null)
            Positioned(
              left: _podAt.dx,
              top: _podAt.dy,
              child: IgnorePointer(
                ignoring: !_pill,
                child: ExcludeFocus(
                  excluding: !_pill,
                  child: PodFade(
                    shown: _pill,
                    child: _Measured(
                      onHeight: (h) => widget.onPodBottom?.call(_podTop + h),
                      child: HonuPod(
                        circle: const SizedBox.square(dimension: 130),
                        // The others perch on the pill, as a disc does.
                        nestCount: () => _visible.length,
                        content: open == _meId
                            ? _StatusButtons(
                                mine: _social.mine,
                                nodes: _statusNodes,
                                // The pod stays open (Back closes it).
                                onPick: _social.setStatus,
                                onSettings: () async {
                                  await widget.onSettings();
                                  // Back from Settings: still open, there.
                                  if (mounted && _open == _meId) {
                                    _statusNodes.last.requestFocus();
                                  }
                                },
                              )
                            : friend == null
                            ? const SizedBox()
                            : _FriendLine(
                                friend: friend,
                                jellyfin: _jf,
                                details: _details,
                                onDetails: widget.onOpen,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          // A jam to join (Figma 11l): the host's pod.
          if (offer != null)
            Positioned(
              left: _podAt.dx,
              top: _podAt.dy,
              child: IgnorePointer(
                ignoring: !_pill,
                child: PodFade(
                  shown: _pill,
                  child: HonuPod(
                    circle: const SizedBox.square(dimension: 130),
                    // The others perch on the pill, as on an open pod.
                    nestCount: () => _visible.length,
                    content: _JamLine(
                      offer: offer,
                      join: _join,
                      notNow: _notNow,
                    ),
                  ),
                ),
              ),
            ),
          if (hostApart)
            Positioned.fromRect(
              rect: _circle,
              child: PodFade(
                shown: _pill,
                child: ClipOval(child: _face(offer.hostId, offer.hostName, 0)),
              ),
            ),
          // The beads the row sits in; they fade as a pod opens.
          Positioned(
            left: 0,
            top: 0,
            right: 0,
            height: 200,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: center == null ? 1 : 0,
                duration: _fade,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(
                    end: (_visible.length + (_overflow ? 1 : 0)).toDouble(),
                  ),
                  duration: presenceMove,
                  curve: presenceCurve,
                  builder: (context, n, _) => CustomPaint(
                    painter: PresenceBeads(
                      n,
                      context.colors.surfaceFloat,
                      radius: _bead / 2,
                      at: (k) => Offset(_beadCentre(k), 95),
                      yours: (
                        Offset(_meBeadLeft + _meBead / 2, 95),
                        _meBead / 2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          for (final f in _shown)
            _place(
              f.id,
              places[f.id]!,
              PresenceFace(
                key: ValueKey(f.id),
                name: f.name,
                status: f.status,
                face: (size) => _face(f.id, f.name, size),
                focusNode: _friendNodes[f.id],
                leaving: _leaving.contains(f.id) || !_visible.contains(f.id),
                grows: center == null,
                nested: center != null && center != f.id,
                semanticLabel: withStatus(f.name, f.status),
                // In their pod, their avatar opens their profile;
                // details are the pill's own button.
                onSelect: () =>
                    _open == f.id ? widget.onProfile(f.id) : _openPod(f.id),
              ),
            ),
          // More friends online than fit: "+N" shows the next ones.
          if (_overflow)
            _place(
              '+',
              _moreRect,
              PresenceFace(
                key: const ValueKey('+'),
                name: '',
                status: null,
                face: (_) => ColoredBox(
                  color: context.colors.surfaceFloat,
                  child: Center(
                    child: Text(
                      '+${_present.length - _visible.length}',
                      style:
                          (phoneLayout
                                  ? HonuPhoneText.body
                                  : HonuText.tileTitle)
                              .copyWith(color: context.colors.textPrimary),
                    ),
                  ),
                ),
                focusNode: _more,
                leaving: center != null,
                grows: true,
                semanticLabel:
                    '${_present.length - _visible.length} more friends online',
                onSelect: _nextPage,
              ),
            ),
          _place(
            _meId,
            places[_meId]!,
            PresenceFace(
              key: const ValueKey(_meId),
              name: myName,
              status: _social.available ? _social.mine : null,
              face: (size) => _face(_jf.userId ?? '', myName, size),
              focusNode: _me,
              grows: center == null,
              nested: center != null && center != _meId,
              // With Honu Social, your avatar opens your status pod
              // (Settings is in it); without, Settings directly.
              semanticLabel: !_social.available
                  ? 'Settings'
                  : _open == _meId
                  ? 'Your profile'
                  : withStatus('Your status', _social.mine),
              // In your pod, your avatar opens your own profile page.
              onSelect: !_social.available
                  ? widget.onSettings
                  : _open == _meId
                  ? () => widget.onProfile(_jf.userId ?? '')
                  : () => _openPod(_meId),
            ),
          ),
        ],
      ),
    );
  }

  /// The "+N" bead: just past the row's last friend.
  Rect get _moreRect => Rect.fromCenter(
    center: Offset(_beadCentre(_visible.length), 95),
    width: _rowSize,
    height: _rowSize,
  );

  Widget _place(String id, Rect rect, Widget child) =>
      AnimatedPositioned.fromRect(
        key: ValueKey('at $id'),
        rect: rect,
        duration: presenceMove,
        curve: presenceCurve,
        // A jam to join: only its buttons take focus.
        child: TouchArea(
          // Up and down only: friends sit side by side.
          reach: EdgeInsets.symmetric(vertical: phoneLayout ? 12 : 0),
          child: ExcludeFocus(excluding: _offer != null, child: child),
        ),
      );

  /// Left and right walk the status pod's buttons; left from the first
  /// reaches your avatar in the circle (A there opens your profile), and
  /// right from it comes back. Up and down stay put.
  void _moveInPod(TraversalDirection d) {
    if (_me.hasPrimaryFocus) {
      if (d == TraversalDirection.right) _statusNodes.first.requestFocus();
      return;
    }
    final at = _statusNodes.indexWhere((n) => n.hasPrimaryFocus);
    if (at < 0) return;
    if (at == 0 && d == TraversalDirection.left) return _me.requestFocus();
    final to =
        at +
        switch (d) {
          TraversalDirection.left => -1,
          TraversalDirection.right => 1,
          _ => 0,
        };
    if (to >= 0 && to < _statusNodes.length) _statusNodes[to].requestFocus();
  }
}

/// One avatar (here, and in the player's watch party): fills its place (which animates its size), keeps its status
/// ring, pops in when it arrives and fades as it leaves. Focus: a cream
/// ring outside a dark gap, and a slight grow in the row.
class PresenceFace extends StatefulWidget {
  const PresenceFace({
    super.key,
    required this.name,
    required this.status,
    required this.face,
    required this.focusNode,
    required this.grows,
    required this.semanticLabel,
    required this.onSelect,
    this.leaving = false,
    this.nested = false,
  });

  final String name;
  final HonuStatus? status;
  final Widget Function(int size) face;
  final FocusNode? focusNode;
  final bool grows;
  final String semanticLabel;
  final VoidCallback onSelect;
  final bool leaving;

  /// Perched on a pod (it grows a perch under them).
  final bool nested;

  @override
  State<PresenceFace> createState() => _PresenceFaceState();
}

class _PresenceFaceState extends State<PresenceFace> {
  bool _arrived = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _arrived = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final here = _arrived && !widget.leaving;
    return AnimatedOpacity(
      opacity: here ? 1 : 0,
      duration: presenceMove,
      child: AnimatedScale(
        scale: here ? 1 : 0.4,
        duration: presenceMove,
        // A small bounce arriving; leaving just shrinks away.
        curve: widget.leaving ? Curves.easeIn : Curves.easeOutBack,
        child: ExcludeFocus(
          // Avatars stay focusable while a pod is open (arrows and bumpers
          // are held above), so focus never drops to the nav bar mid-move.
          excluding: widget.leaving,
          child: HonuFocusable(
            focusNode: widget.focusNode,
            semanticLabel: widget.semanticLabel,
            onSelect: widget.onSelect,
            builder: (context, focused) => LayoutBuilder(
              builder: (context, box) => AnimatedScale(
                scale: focused && widget.grows ? 1.12 : 1,
                duration: const Duration(milliseconds: 150),
                child: Container(
                  foregroundDecoration: focused
                      ? BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: c.focusFill,
                            width: HonuEffects.ringWidth,
                            strokeAlign: BorderSide.strokeAlignOutside,
                          ),
                        )
                      : null,
                  decoration: focused && !widget.grows
                      ? BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: c.ground,
                            width: 3,
                            strokeAlign: BorderSide.strokeAlignOutside,
                          ),
                        )
                      : null,
                  child: HonuAvatar(
                    name: widget.name,
                    diameter: box.maxWidth,
                    status: widget.status,
                    image: widget.face(box.maxWidth.round().clamp(44, 130)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The row's beads (Figma "Soft · Avatar beads", B cluster): [yours], as
/// tall as the nav bar, and [n] friends' beads to its left ([at] their
/// centres), one soft layer joined by curved necks; an open one is the pod.
/// [n] animates: the outermost bead grows in or shrinks away. The player's
/// watch party has the same, without [yours].
class PresenceBeads extends CustomPainter {
  PresenceBeads(
    this.n,
    this.base, {
    required this.radius,
    required this.at,
    this.yours,
  });
  final double n;
  final Color base;
  final double radius;
  final Offset Function(int k) at;
  final (Offset, double)? yours;

  @override
  void paint(Canvas canvas, Size size) => paintBeads(canvas, [
    ?yours,
    for (var k = 0; k < n.ceil(); k++)
      (at(k), radius * (n - k).clamp(0.0, 1.0)),
  ], base);

  @override
  bool shouldRepaint(PresenceBeads old) =>
      old.n != n || old.base != base || old.radius != radius;
}

/// Figma 15, the pill. Playing something: its picture (the show's
/// poster, the album's cover), the title and a line under it (episode,
/// artist; long ones scroll), how far in, and Details on the right. Not
/// playing: their name and status.
class _FriendLine extends StatelessWidget {
  const _FriendLine({
    required this.friend,
    required this.jellyfin,
    required this.details,
    required this.onDetails,
  });
  final Friend friend;
  final Jellyfin jellyfin;
  final FocusNode details;
  final ValueChanged<String> onDetails;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final a = friend.activity;
    final playing = friend.playing;
    final progress = a == null || a.runtime <= Duration.zero
        ? null
        : (a.position.inSeconds / a.runtime.inSeconds).clamp(0.0, 1.0);
    // Condensed, as the mini player's lines.
    final title = HonuText.bodySmall.copyWith(
      fontWeight: FontWeight.w500,
      height: 1.3,
      color: c.textPrimary,
    );
    final label = HonuText.labelStyle.copyWith(
      height: 1.25,
      color: c.textOnPlastic,
    );
    if (a == null || playing == null) {
      // In from the neck, on the pill's face, as the mini player's lines.
      return Padding(
        padding: const EdgeInsets.only(left: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            HonuMarquee(friend.name, active: true, style: title),
            const SizedBox(height: 2),
            // The status's dot beside its name.
            Row(
              spacing: 8,
              children: [
                if (friend.status != null)
                  HonuStatusGlyph(friend.status!, size: 10),
                Text(
                  HonuText.label(presentStatus(friend.status)),
                  style: label,
                ),
              ],
            ),
          ],
        ),
      );
    }
    // Square for albums, a poster's shape for films and shows.
    final square = a.type == 'Audio';
    // The art in a window sunk into the plastic (Figma "Soft · Friend pod
    // art", A): most of the pill tall, square for albums, a poster's shape
    // otherwise. Then the lines, condensed as the mini player's.
    // On a phone the window is the 62 buttons' height, so it sits 8 inside
    // the ridge (78 tall); the ridge's left end is round (radius 39 round
    // x 203), so it starts where its rounded corners are 8 inside that.
    final h = phoneLayout ? 62.0 : 76.0;
    final r = 16 * h / 76;
    final inset = phoneLayout
        ? 203 -
              r -
              math.sqrt(
                math.max(0, math.pow(39 - 8 - r, 2) - math.pow(h / 2 - r, 2)),
              ) -
              172 // the content's left edge on a phone
        : 0.0;
    return Row(
      spacing: 18,
      children: [
        Padding(
          padding: EdgeInsets.only(left: inset),
          child: _ArtWindow(
            width: (square ? 76 : 56) * h / 76,
            height: h,
            radius: r,
            child: Image(
              image: serverImage(
                jellyfin.imageUrl((a.artId, 'Primary', ''), maxWidth: 160),
                jellyfin.headers,
                fresh: true,
              ),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => ColoredBox(color: c.surfaceGlass),
            ),
          ),
        ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              HonuMarquee(playing.title, active: true, style: title),
              if (playing.line case final line?) ...[
                const SizedBox(height: 2),
                HonuMarquee(HonuText.label(line), active: true, style: label),
              ],
              if (progress != null) ...[
                const SizedBox(height: 6),
                // A groove, as the seek bar's, the part played in sage.
                SizedBox(
                  width: 200,
                  height: 6,
                  child: PlasticGroove(
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: progress,
                          heightFactor: 1,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: c.accentSage,
                              borderRadius: BorderRadius.circular(1),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        PodButton(
          icon: HonuIcons.info,
          semanticLabel: 'Details',
          focusNode: details,
          onPressed: () => onDetails(playing.openId),
        ),
      ],
    );
  }
}

/// [child] (the art) in a window sunk into the pod's plastic: rounded,
/// shaded along its top edge, a faint light along its bottom one.
class _ArtWindow extends StatelessWidget {
  const _ArtWindow({
    required this.width,
    required this.child,
    this.height = 76,
    this.radius = 16,
  });
  final double width, height, radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.all(Radius.circular(radius)),
      boxShadow: [
        BoxShadow(
          color: Color(0x1FFFFFFF),
          offset: Offset(0, 1),
          blurRadius: 2,
        ),
      ],
    ),
    foregroundDecoration: _Inset(radius),
    child: ClipRRect(
      borderRadius: BorderRadius.all(Radius.circular(radius)),
      child: child,
    ),
  );
}

class _Inset extends Decoration {
  const _Inset(this.radius);
  final double radius;
  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _InsetPainter(radius);
}

class _InsetPainter extends BoxPainter {
  _InsetPainter(this.radius);
  final double radius;
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration config) {
    final shape = Path()
      ..addRRect(
        RRect.fromRectAndRadius(offset & config.size!, Radius.circular(radius)),
      );
    paintInnerShadow(
      canvas,
      shape,
      const Color(0x73000000),
      const Offset(0, 3),
      8,
    );
  }
}

/// An invite on Home: its host, a line (Watch party · Low Tide, Jam
/// nearby…), and what Join and Decline do.
typedef _Invite = ({
  String hostId,
  String hostName,
  String line,
  VoidCallback join,
  VoidCallback decline,
});

/// A jam's pod (Figma 11l): the host, nearby or inviting you; Join or
/// Decline.
class _JamLine extends StatelessWidget {
  const _JamLine({
    required this.offer,
    required this.join,
    required this.notNow,
  });
  final _Invite offer;
  final FocusNode join, notNow;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      spacing: 12,
      children: [
        Expanded(
          // In from the neck, on the pill's face, as the friend pod's lines.
          child: Padding(
            padding: const EdgeInsets.only(left: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Condensed, as the mini player's lines.
                HonuMarquee(
                  offer.hostName,
                  active: true,
                  align: TextAlign.start,
                  style: HonuText.bodySmall.copyWith(
                    fontWeight: FontWeight.w500,
                    height: 1.3,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                HonuMarquee(
                  HonuText.label(offer.line),
                  active: true,
                  align: TextAlign.start,
                  style: HonuText.labelStyle.copyWith(
                    height: 1.25,
                    color: c.textOnPlastic,
                  ),
                ),
              ],
            ),
          ),
        ),
        HonuButton(
          label: 'Join',
          size: HonuButtonSize.small,
          focusNode: join,
          onPressed: offer.join,
        ),
        HonuButton(
          label: 'Decline',
          size: HonuButtonSize.small,
          focusNode: notNow,
          onPressed: offer.decline,
        ),
      ],
    );
  }
}

/// Figma 04d, the pill: the four statuses (yours named) and Settings.
class _StatusButtons extends StatelessWidget {
  const _StatusButtons({
    required this.mine,
    required this.nodes,
    required this.onPick,
    required this.onSettings,
  });

  final HonuStatus mine;

  /// One per status, then Settings.
  final List<FocusNode> nodes;
  final ValueChanged<HonuStatus> onPick;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // A phone's are as tall as its pod buttons, set closer so the longest
    // name still leaves Settings its room.
    final phone = phoneLayout;
    final h = phone ? 62.0 : 52.0;
    final glyph = phone ? 17.0 : 14.0;
    final pad = phone ? 14.0 : 20.0;
    final gap = phone ? 8.0 : 10.0;
    return Row(
      children: [
        Expanded(
          child: Row(
            spacing: gap,
            children: [
              for (final (i, s) in HonuStatus.values.indexed)
                (phone ? podTouch : (Widget w) => w)(
                  HonuFocusable(
                    focusNode: nodes[i],
                    semanticLabel: statusName(s),
                    onSelect: () => onPick(s),
                    selected: s == mine,
                    // Plastic domes as the pod's buttons; cream is focus. Your
                    // current status is the one named.
                    builder: (context, focused) => _Named(
                      // The one that's yours says its name itself.
                      name: focused && !phone && s != mine
                          ? statusName(s)
                          : null,
                      child: PlasticFace(
                        focused: focused,
                        radius: h / 2,
                        child: Container(
                          height: h,
                          // On a phone the ones not chosen are circles.
                          width: phone && s != mine ? h : null,
                          alignment: Alignment.center,
                          padding: phone && s != mine
                              ? null
                              : EdgeInsets.symmetric(
                                  horizontal: s == mine ? pad : 18,
                                ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: gap,
                            children: [
                              HonuStatusGlyph(s, size: glyph, onFocus: focused),
                              if (s == mine)
                                Text(
                                  statusName(s),
                                  style: HonuText.body.copyWith(
                                    color: focused ? c.focusOn : c.textPrimary,
                                    fontSize: 20,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        PodButton(
          icon: HonuIcons.settings,
          semanticLabel: 'Settings',
          focusNode: nodes.last,
          onPressed: onSettings,
        ),
      ],
    );
  }
}

/// [child] with [name] on a small label under the pod (Figma "Works for
/// everyone", 2): what the choice you're on is called.
class _Named extends StatelessWidget {
  const _Named({required this.name, required this.child});
  final String? name;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      child,
      if (name case final name?)
        Positioned(
          top: 52 + 26 + 13, // the button, the pill's edge, a gap
          left: -120,
          right: -120,
          child: IgnorePointer(
            child: Center(
              child: PlasticPill.soft(
                base: context.colors.surfaceFloat,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 23,
                    vertical: 11,
                  ),
                  child: Text(
                    name,
                    style: HonuText.bodySmall.copyWith(
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Tells [onHeight] its child's laid-out height whenever that changes
/// (after the frame, so a listener may rebuild).
class _Measured extends SingleChildRenderObjectWidget {
  const _Measured({required this.onHeight, super.child});
  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasured(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured r) =>
      r.onHeight = onHeight;
}

class _RenderMeasured extends RenderProxyBox {
  _RenderMeasured(this.onHeight);
  ValueChanged<double> onHeight;
  double? _told;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h == _told) return;
    _told = h;
    WidgetsBinding.instance.addPostFrameCallback((_) => onHeight(h));
  }
}
