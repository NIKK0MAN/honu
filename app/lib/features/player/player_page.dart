// The video player (Figma 09): the picture full screen;
// controls on top that fade while watching: the title top-left, a
// full-width scrub bar and the video pod (play/pause, −10 s, +10 s, time,
// settings) at the bottom. Any press brings the controls back; B leaves.
// Playback is reported to Jellyfin so resume and watched state sync.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/desktop_bridge.dart';
import '../../core/playback/volume.dart';

import 'package:video_player/video_player.dart';

import '../../core/downloads.dart';
import '../../core/image_store.dart' show serverImage;
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/jellyfin/live.dart';
import '../../core/log.dart';
import '../../core/playback/engine.dart';
import '../../core/playback/keep_awake.dart';
import '../../core/playback/music.dart';
import '../../core/playback/parties.dart';
import '../../core/playback/remote.dart';
import '../../core/playback/sync_play.dart';
import '../../core/playback/subtitles.dart';
import '../../core/session/settings.dart';
import '../../phone/phone_ui.dart' show PhoneLoading;
import '../../ui/blurhash.dart';
import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/message.dart';
import '../../ui/pod.dart';
import '../../ui/reload_on_save.dart' show userDataChanged;
import '../../ui/layout.dart';
import '../../ui/pod_menu.dart';
import '../../ui/pod_lane.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../../ui/tv_canvas.dart';
import '../onboarding/services.dart';
import 'find_subtitles.dart';
import 'party_corner.dart';
import 'party_sheet.dart';
import 'video_parts.dart';

/// Quality choices, bits per second; null = original.
const videoQualities = <int?, String>{
  null: 'Original',
  20000000: '20 Mbps',
  10000000: '10 Mbps',
  4000000: '4 Mbps',
  2000000: '2 Mbps',
};

/// Text subtitles Honu draws itself (so Subtitle size applies). ASS/SSA
/// keep their own fonts and placement, so the engine draws them.
bool honuDrawsSubtitle(MediaTrack t) =>
    t.isText && t.codec != 'ass' && t.codec != 'ssa';

/// The end of a film: its page goes, once, with whatever is open on top of it
/// (Back would only hide the controls).
void closePlayer(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  route.navigator!
    ..popUntil((r) => r == route)
    ..pop();
}

class PlayerPage extends StatelessWidget {
  const PlayerPage({
    super.key,
    required this.jellyfin,
    required this.item,
    this.tracks,
    this.version,
    this.startAt,
  });

  final Jellyfin jellyfin;

  /// Where to start (a watch party's place); null: where it was left.
  final Duration? startAt;

  /// Which of the film's files to play (Figma 07d); null: its own.
  final String? version;

  /// A movie or episode; it starts where it was left.
  final MediaItem item;

  /// Tracks picked before playing (the details pod's settings); left out,
  /// the server picks. Subtitle −1 = off.
  final ({int? audio, int subtitle})? tracks;

  @override
  Widget build(BuildContext context) {
    final player = _Player(
      // Plays on as a computer's window changes layout.
      key: GlobalObjectKey(ModalRoute.of(context) ?? this),
      jellyfin: jellyfin,
      item: item,
      tracks: tracks,
      version: version,
      startAt: startAt,
    );
    return PodPage(
      lane: HonuServices.maybeOf(context)?.lane,
      mode: LaneMode.hidden,
      // Phones (Figma M05): the desktop player, sideways, scaled so the
      // pod's buttons are 44 points on every phone.
      child: phoneLayout
          ? TvCanvas(width: playerWidth(context), child: player)
          : player,
    );
  }
}

/// The width a video's controls are drawn at in the phone layout: its pod's
/// buttons come out 44 points.
double playerWidth(BuildContext context) =>
    // A tablet plays however it's held (in a narrow window, smaller).
    (isTablet || phoneWindow
        ? math.max(520, MediaQuery.sizeOf(context).width)
        : MediaQuery.sizeOf(context).longestSide) *
    PodButton.phoneSize *
    podScale /
    44;

class _Player extends StatefulWidget {
  const _Player({
    super.key,
    required this.jellyfin,
    required this.item,
    this.tracks,
    this.version,
    this.startAt,
  });
  final Jellyfin jellyfin;
  final MediaItem item;
  final ({int? audio, int subtitle})? tracks;
  final String? version;
  final Duration? startAt;

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> with SingleTickerProviderStateMixin {
  /// The music this film paused (quiet in the background until closed).
  MusicPlayer? _music;

  Jellyfin get _jf => widget.jellyfin;

  /// Where the picture comes from (the file, or the server's conversion)
  /// and the player for it; both change when the quality does.
  PlaybackSource? _source;
  VideoPlayerController? _video;

  /// The tracks in use (Jellyfin stream indexes; null subtitles = off).
  int? _audio;
  int? _subtitle;

  /// Up next (Figma 09c): the following episode, where the
  /// credits start, and the countdown once the card is up (null: not shown).
  MediaItem? _next;
  Duration? get _credits =>
      _segments.where((s) => s.type == 'Outro').firstOrNull?.start;
  int? _countdown;
  Timer? _tick;

  /// Runs the ring down smoothly over the 10 s (1 → 0 of it left).
  late final _ring = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 10),
    // A clock, not a flourish: as long with Reduce Motion.
    animationBehavior: AnimationBehavior.preserve,
  );
  bool _upNextCancelled = false;

  SubtitleStyle get _style =>
      HonuServices.maybeOf(context)?.settings.subtitleStyle ??
      defaultSubtitleStyle;

  /// The full item (chapters, scrub previews), fetched once playing.
  MediaItem? _details;

  Future<void> _loadDetails() async {
    try {
      final d = await _jf.item(widget.item.id);
      if (mounted) setState(() => _details = d);
    } on Object catch (e) {
      log('[details] $e');
    }
  }

  /// The server's preview thumbnail for [at], cut from its tile image.
  Widget Function(Duration at)? get _preview {
    final details = _details;
    final t = details?.trickplay();
    if (details == null || t == null) return null;
    return (at) {
      final spot = t.at(at);
      return ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: t.width.toDouble(),
            height: t.height.toDouble(),
            child: OverflowBox(
              alignment: Alignment.topLeft,
              maxWidth: double.infinity,
              maxHeight: double.infinity,
              child: Transform.translate(
                offset: Offset(
                  -spot.column * t.width.toDouble(),
                  -spot.row * t.height.toDouble(),
                ),
                child: Image(
                  image: serverImage(
                    _jf.trickplayTileUrl(details, t, spot.tile),
                    _jf.headers,
                    fresh: true,
                  ),
                  width: t.width * t.columns.toDouble(),
                  height: t.height * t.rows.toDouble(),
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox(),
                ),
              ),
            ),
          ),
        ),
      );
    };
  }

  /// The chapter playing now (its index), or null without chapters.
  int? get _chapterNow {
    final chapters = _details?.chapters ?? const [];
    final at = _v.position;
    final i = chapters.lastIndexWhere((c) => c.start <= at);
    return i < 0 ? null : i;
  }

  /// Text subtitles Honu draws itself (so the profile's style applies):
  /// the track and its cues once loaded.
  int? _drawn;
  List<Cue> _cues = const [];

  Future<void> _loadCues(MediaTrack track) async {
    final source = _source;
    if (source == null) return;
    _drawn = track.index;
    setState(() => _cues = const []);
    try {
      final text = await _jf.subtitleText(
        widget.item.id,
        source.mediaSourceId,
        track.index,
      );
      if (mounted && _drawn == track.index) {
        setState(() => _cues = parseCues(text));
        log('[subtitles] drawing ${_cues.length} cues of ${track.index}');
      }
    } on Object catch (e) {
      log('[subtitles] $e');
    }
  }

  /// Styled subtitles the engine has no font for: Honu draws their words.
  final _unreadable = <int>{};

  bool _honuDraws(MediaTrack t) =>
      honuDrawsSubtitle(t) || _unreadable.contains(t.index);

  /// A subtitle file loaded beside the video; it keeps drawing until it's
  /// unloaded, whatever the file's own tracks are set to.
  bool _subtitleFile = false;
  String? _problem;

  VideoPlayerValue get _v =>
      _video?.value ?? const VideoPlayerValue.uninitialized();

  /// Takes every press while the controls are hidden: it only wakes them.
  /// Never reached by moving around (skipTraversal).
  final _wake = FocusNode(skipTraversal: true);
  final _play = FocusNode();
  final _playNow = FocusNode(); // the up-next pod's Play now
  bool _controls = true;
  Object? _looks;
  Timer? _hide;
  Timer? _report;
  bool _wasPlaying = false;

  static const _skip = Duration(seconds: 10);

  int? get _maxBitrate =>
      HonuServices.maybeOf(context)?.settings.maxBitrate(_jf.baseUrl);

  bool get _hdrOnServer =>
      HonuServices.maybeOf(context)?.settings.hdrOnServer ?? false;

  /// Players open: Next episode opens the next one before this one closes,
  /// so only the last to close turns the phone upright again.
  static int _players = 0;

  @override
  void initState() {
    super.initState();
    holdSettingsMenu(this, true);
    _players++;
    if (onPhone) {
      turnScreen(sideways: true);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    appVolume.addListener(_volumeChanged);
    canFindSubtitles(_jf).then((ok) {
      if (ok && mounted) setState(() => _canFind = true);
    });
    // First open: the server picks tracks from the language settings.
    // Music playing in the background pauses for the film.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _music = HonuServices.maybeOf(context)?.music
        ?..pause()
        ..underVideo = true;
      final picked = widget.tracks;
      if (picked != null) {
        _audio = picked.audio;
        _subtitle = picked.subtitle < 0 ? null : picked.subtitle;
      }
      _open(widget.startAt ?? widget.item.position, keepTracks: picked != null);
    });
    // A watch party: this player follows the group.
    parties
      ..watching = widget.item.id
      ..watcher = this;
    parties.addListener(_partyChanged);
    _syncCommands = parties.sync?.commands.listen(_syncCommand);
    _syncQueues = parties.sync?.queues.listen(_syncQueue);
    filmCommands = _remote;
  }

  /// A command from your phone (its remote, Figma M09): play/pause, seek,
  /// stop, subtitles.
  void _remote(RemoteCommand c) {
    if (!mounted) return;
    final d = c.data;
    if (c.type == 'GeneralCommand') {
      if (d['Name'] != 'SetSubtitleStreamIndex') return;
      final args = (d['Arguments'] as Map?) ?? const {};
      final i = int.tryParse('${args['Index']}') ?? -1;
      i < 0 ? _chooseTracks(subtitleOff: true) : _chooseTracks(subtitle: i);
      setState(() {});
      return;
    }
    switch (d['Command']) {
      case 'PlayPause':
        _playPause();
      case 'Pause' when _v.isPlaying:
        _playPause();
      case 'Unpause' when !_v.isPlaying:
        _playPause();
      case 'Seek':
        _seekTo(fromTicks(d['SeekPositionTicks']));
      case 'Stop':
        closePlayer(context); // at once, the controls up or not
    }
  }

  // --- Skip intro (Figma 09f) -------------------------------------

  /// Intros, recaps and credits from the server (empty without a plugin).
  List<({String type, Duration start, Duration end})> _segments = const [];

  /// The part the pod offers to skip now, if any.
  ({String type, Duration start, Duration end})? _skippable;

  /// The part just skipped: not offered again while the seek lands.
  ({String type, Duration start, Duration end})? _skipped;
  final _skipNode = FocusNode();

  Future<void> _loadSegments() async {
    try {
      final all = await _jf.mediaSegments(widget.item.id);
      if (mounted) _segments = all;
    } on Object {
      // No segment plugin: nothing to skip.
    }
  }

  /// Follows the playhead into and out of skippable parts. Credits only
  /// where Up next doesn't take over (a film, a show's last episode).
  void _followSegments(Duration at) {
    final now = _segments
        .where(
          (s) =>
              s != _skipped &&
              (s.type != 'Outro' || _next == null) &&
              at >= s.start &&
              at < s.end - const Duration(seconds: 1),
        )
        .firstOrNull;
    if (now == _skippable) return;
    final wasFocused = _skipNode.hasFocus;
    setState(() => _skippable = now);
    if (now != null) {
      // The pod comes up with Skip lit and focused, for 10 s.
      _showControls(focus: _skipNode, stay: const Duration(seconds: 10));
    } else if (wasFocused) {
      _play.requestFocus();
    }
  }

  /// Skip: to the end of the part (for everyone in a party); the pod goes.
  void _skipPart() {
    final part = _skippable;
    if (part == null) return;
    setState(() {
      _skippable = null;
      _skipped = part;
    });
    _lastSeek = DateTime(0);
    _seekBy(part.end - _v.position, show: false);
    _hideControls();
  }

  String _skipLabel(String type) => switch (type) {
    'Recap' => 'Skip recap',
    'Outro' => 'Skip credits',
    _ => 'Skip intro',
  };

  // --- Watch party -------------------------------------

  StreamSubscription<SyncCommand>? _syncCommands;
  StreamSubscription<SyncQueue>? _syncQueues;
  bool _wasBuffering = false, _buffering = false, _askedNext = false;

  /// The server's pause for someone joining, until it proves to be one.
  Timer? _held;

  /// The group's "play", until its moment.
  Timer? _coming;

  /// Buffering that lasts, and easing back into step.
  Timer? _stuck, _easing;

  /// Just carried out a group command: the player's own buffering then
  /// isn't news to the group.
  DateTime _quietUntil = DateTime(0);

  bool get _inParty => parties.inParty;
  String? get _pid => parties.sync?.playlistItemId;

  void _partyChanged() {
    if (mounted) setState(() {});
  }

  /// Loaded (or lined up) and waiting for the group to play on.
  void _ready() {
    final video = _video, pid = _pid;
    if (video == null || pid == null) return;
    _quietUntil = partyNow().add(const Duration(seconds: 2));
    parties.sync?.state(pid, video.value.position, playing: false);
  }

  /// A group command, carried out at its moment.
  void _syncCommand(SyncCommand c) {
    _held?.cancel();
    if (c.forJoin) {
      // Someone's joining: play on, "play" follows in a moment. If not, they
      // use another app, which has everyone wait until it's loaded.
      _held = Timer(Parties.joinHold, () => _carryOut(c));
    } else {
      _carryOut(c);
    }
  }

  void _carryOut(SyncCommand c) {
    final wait = c.at.difference(partyNow());
    // A pause right after a "play" still to come: that one's off.
    _coming?.cancel();
    final timer = Timer(wait.isNegative ? Duration.zero : wait, () async {
      final video = _video;
      if (!mounted || video == null || !video.value.isInitialized) return;
      // Lining up already: it goes by the group's clock, this "play" in it.
      if (c.kind == 'Unpause' && _lining) return;
      _easing?.cancel();
      _quietUntil = partyNow().add(const Duration(seconds: 2));
      // Someone joined and this played on: nothing to show.
      final on = c.kind == 'Unpause' && video.value.isPlaying;
      if (on) return _keepStep();
      _lines++; // (it stops, if it was)
      _uncover();
      video.setPlaybackSpeed(1);
      switch (c.kind) {
        case 'Unpause':
          // Just opened: from where the others are by now.
          final off = (video.value.position - parties.at).abs();
          if (off > (_inStep ? _far : const Duration(milliseconds: 250))) {
            return _lineUp();
          }
          await video.play();
          _easing = Timer(const Duration(seconds: 1), _keepStep);
        case 'Pause':
          await video.pause();
          if ((video.value.position - c.position).abs() >
              const Duration(milliseconds: 300)) {
            await video.seekTo(c.position);
          }
        case 'Seek':
          _inStep = _askedNext = false;
          _headed(c.position);
          await video.pause();
          await video.seekTo(c.position);
          _ready();
        case 'Stop':
          await video.pause();
      }
      if (mounted) _showControls(); // (closed meanwhile)
    });
    if (c.kind == 'Unpause') _coming = timer;
  }

  /// Past this, easing back would take too long to bear.
  static const _far = Duration(seconds: 2);

  /// In step since it opened, or since the group last jumped.
  bool _inStep = false;

  /// Getting into step: silent, under the loading mark, until it is.
  late bool _covered = parties.inParty;
  bool _lining = false;
  int _lines = 0;

  void _uncover() {
    _lining = false;
    if (!_covered) return;
    _video?.setVolume(appVolume.value);
    setState(() => _covered = false);
  }

  /// Into step: jumps a little ahead of the group and plays, then, once the
  /// picture really moves, makes up what's left by speed. Nobody sees or
  /// hears it, so that's quick, and it's shown only when it holds. [lead]:
  /// how far ahead, about as long as loading takes.
  Future<void> _lineUp([Duration lead = const Duration(seconds: 1)]) async {
    final video = _video;
    if (video == null) return;
    final mine = ++_lines;
    bool over() =>
        !mounted ||
        video != _video ||
        mine != _lines ||
        !_inParty ||
        !parties.groupPlaying;
    Future<void> wait(int ms) =>
        Future<void>.delayed(Duration(milliseconds: ms));
    _easing?.cancel();
    _lining = true;
    if (!_covered) setState(() => _covered = true);
    await video.setVolume(0);
    final began = partyNow();
    // A line too slow for this film: shown as it is, in the end.
    bool late() => partyNow().difference(began) > const Duration(seconds: 25);
    var jumps = 0;
    var here = await video.position ?? Duration.zero;
    lining:
    while (!over() && !late()) {
      final asked = partyNow();
      // (A bit off after a pause or a jump: no need for another.)
      final jump = (here - parties.at).abs() > _far;
      final to = jump ? parties.at + lead : here;
      await video.setPlaybackSpeed(parties.rate);
      if (jump) {
        jumps++;
        _headed(to);
        await video.seekTo(to);
        if (over()) break;
      }
      await video.play();
      // It says where it's going until it's there: wait for it to move.
      Duration? before;
      while (true) {
        await wait(100);
        if (over() || late()) break lining;
        here = await video.position ?? Duration.zero;
        final there = here > to - const Duration(milliseconds: 300);
        if (before != null && there && here > before) break;
        before = here;
      }
      // Next time, as far ahead as this took.
      lead = partyNow().difference(asked) + const Duration(milliseconds: 500);
      var good = 0;
      while (!over() && !late()) {
        here = await video.position ?? Duration.zero;
        final ahead = here - parties.at, off = ahead.abs();
        if (off > _far * 2) continue lining;
        if (off <= _near) {
          if (++good == 2) {
            _inStep = true;
            break lining;
          }
          await wait(250);
          continue;
        }
        good = 0;
        await video.setPlaybackSpeed(ahead.isNegative ? 1.5 : 0.5);
        await wait(off.inMilliseconds * 2);
        if (over()) break lining;
        await video.setPlaybackSpeed(parties.rate);
        await wait(250); // (until that shows in where it is)
      }
    }
    if (!mounted || video != _video || mine != _lines) return;
    log(
      '[party] ${_inStep ? 'in step' : 'gave up'} after '
      '${partyNow().difference(began).inMilliseconds} ms, $jumps jumps',
    );
    _uncover();
    if (over()) return;
    _quietUntil = partyNow().add(const Duration(seconds: 2));
    _easing = Timer(const Duration(seconds: 1), _keepStep);
    _showControls();
  }

  /// As good as in step: about a picture, which is as fine as it's told.
  static const _near = Duration(milliseconds: 40);

  /// Keeps in step with the group while it plays: a touch faster or slower
  /// for a while, as a jump, however small, is seen. Far off, it jumps.
  Future<void> _keepStep() async {
    if (_lining) return;
    _easing?.cancel();
    final video = _video;
    final here = await video?.position;
    if (here == null || !mounted || video != _video || !_inParty) return;
    if (!parties.groupPlaying || !video!.value.isPlaying || _lining) return;
    _easing?.cancel(); // (one set while waiting)
    final ahead = here - parties.at, off = ahead.abs();
    log('[party] ${ahead.inMilliseconds} ms ahead');
    // After a jump of the group's, a guest may still be loading.
    if (off > _far ||
        !_inStep &&
            parties.hosting == null &&
            off > const Duration(milliseconds: 250)) {
      return _lineUp();
    }
    _inStep = true;
    // Looked at again when the group's clock is the server's, or in 15 s.
    var next = const Duration(seconds: 15);
    final gliding = parties.gliding;
    if (gliding > Duration.zero && gliding < next) next = gliding;
    if (off < _near) {
      await video.setPlaybackSpeed(parties.rate);
      _easing = Timer(next, _keepStep);
      return;
    }
    await video.setPlaybackSpeed(
      parties.rate + (ahead.isNegative ? .08 : -.08),
    );
    final need = off * (1 / 0.08);
    _easing = Timer(need < next ? need : next, () {
      if (!mounted || video != _video || _lining) return;
      video.setPlaybackSpeed(parties.rate);
      _easing = Timer(const Duration(seconds: 1), _keepStep);
    });
  }

  /// A moment's buffering is this device's own business: it catches up. The
  /// host's holds the party up once it lasts; a guest's never does.
  void _buffers(bool on) {
    _stuck?.cancel();
    if (on) {
      if (parties.hosting == null) return;
      _stuck = Timer(const Duration(seconds: 3), () => _tellBuffering(true));
    } else if (_buffering) {
      _tellBuffering(false);
    } else if (partyNow().isAfter(_quietUntil)) {
      _keepStep();
    }
  }

  void _tellBuffering(bool on) {
    final video = _video, pid = _pid;
    if (!mounted || video == null || pid == null) return;
    _buffering = on;
    parties.sync?.state(
      pid,
      video.value.position,
      playing: video.value.isPlaying,
      buffering: on,
    );
  }

  /// The group's queue: another item (the next episode) opens in its own
  /// player; this one (just started, or rejoined) lines up and says ready.
  Future<void> _syncQueue(SyncQueue q) async {
    if (q.items.isEmpty) return;
    final id = q.items[q.index.clamp(0, q.items.length - 1)].itemId;
    if (!sameId(id, widget.item.id)) {
      final item = await parties.itemOf(q);
      if (!mounted || item == null) return;
      _giveWayTo(PlayerPage(jellyfin: _jf, item: item, startAt: q.start));
      return;
    }
    _askedNext = false;
    final video = _video;
    if (video == null) return; // still opening: it says ready itself
    // Back after the connection dropped: into step as when joining.
    if (parties.joining) {
      _inStep = false;
      if (parties.groupPlaying) return _lineUp();
    }
    // Started here: it plays on, and is at the group's start when that plays.
    if (parties.starting && video.value.isPlaying) {
      final pid = _pid;
      if (pid != null) parties.sync?.state(pid, q.start, playing: false);
      return;
    }
    await video.pause();
    if ((video.value.position - q.start).abs() > const Duration(seconds: 1)) {
      await video.seekTo(q.start);
    }
    _ready();
  }

  /// The player's settings: start a party, or its people (Figma 16c, 16d).
  void _partySheet() {
    _openMenu(null);
    showPartySheet(context, onStart: _startParty);
  }

  /// The group plays this and (an episode) the rest of its season.
  Future<String?> _startParty(List<String> invites) async {
    final item = widget.item;
    var queue = [item.id];
    final series = item.seriesId, season = item.raw['SeasonId'] as String?;
    if (item.isEpisode && series != null && season != null) {
      try {
        final all = await _jf.episodes(series, season);
        final at = all.indexWhere((e) => e.id == item.id);
        if (at >= 0) queue = [for (final e in all.skip(at)) e.id];
      } on JellyfinException {
        // Just this episode.
      }
    }
    return parties.start(
      item,
      queue: queue,
      index: 0,
      at: () => _v.position,
      invites: invites,
      paused: !_v.isPlaying,
    );
  }

  /// Asks the server how to play, then starts at [at]. Also used to switch
  /// quality mid-film (the old stream is stopped first).
  Future<void> _open(Duration at, {bool keepTracks = true}) async {
    final mine = ++_opens;
    // Closed, or opened again meanwhile (which closed this one's player).
    bool over() => !mounted || mine != _opens;
    _at = _last = at;
    _lines++;
    _lining = _inStep = false;
    _covered = _inParty;
    final old = _video;
    if (old != null) {
      _stopReporting();
      old.removeListener(_changed);
      setState(() => _video = null);
      await old.dispose();
      if (over()) return;
    }
    try {
      // A copy saved on this device plays from it; the server (when it can
      // be reached) still says what tracks it has.
      final saved = downloads.fileOf(widget.item.id);
      PlaybackSource source;
      try {
        source = await _jf.playbackSource(
          widget.item,
          maxBitrate: saved != null ? null : _maxBitrate,
          audioIndex: keepTracks ? _audio : null,
          subtitleIndex: keepTracks ? (_subtitle ?? -1) : null,
          version: widget.version,
          convertHdr: _hdrOnServer,
        );
      } on JellyfinException {
        if (saved == null) rethrow;
        // Offline: the file as it is, its own tracks.
        source = (
          url: saved.path,
          direct: true,
          mediaSourceId: widget.item.id,
          playSessionId: null,
          audio: const [],
          subtitles: const [],
          audioIndex: null,
          subtitleIndex: null,
        );
      }
      if (over()) return;
      _audio = source.audioIndex;
      _subtitle = source.subtitleIndex;
      _subtitleFile = false; // a new player starts with none
      log(
        '[play] ${saved != null && source.direct
            ? 'saved copy'
            : source.direct
            ? 'direct'
            : 'converted'} session='
        '${source.playSessionId} ${Uri.parse(source.url).replace(queryParameters: {for (final e in Uri.parse(source.url).queryParameters.entries)
          if (!e.key.toLowerCase().contains('key')) e.key: e.value}).toString().replaceFirst(_jf.baseUrl, '')}',
      );
      final video = saved != null && source.direct
          ? VideoPlayerController.file(saved)
          : VideoPlayerController.networkUrl(
              Uri.parse(source.url),
              httpHeaders: _jf.headers,
            );
      _source = source;
      _video = video;
      final asked = partyNow();
      await video.initialize();
      if (over()) return;
      final took = partyNow().difference(asked);
      await video.setVolume(_covered ? 0 : appVolume.value);
      _applyTracks();
      // In a party the group says when to play, or has played on meanwhile.
      final joining = _inParty && parties.groupPlaying;
      if (!joining && at > Duration.zero) await video.seekTo(at);
      if (over()) return;
      if (joining) {
        // A jump loads about as long as opening did.
        const least = Duration(seconds: 1);
        unawaited(_lineUp(took < least ? least : took));
      } else if (_inParty) {
        _ready();
        // Just joined, the group's "play" may be a moment away.
        _held?.cancel();
        _held = Timer(
          parties.joining ? Parties.joinHold : Duration.zero,
          _uncover,
        );
      } else {
        _uncover(); // (the party was over by then)
        await video.play();
      }
      if (over()) return;
      _wasPlaying = video.value.isPlaying; // so the first pause is noticed
      keepAwake(this, _wasPlaying);
      video.addListener(_changed);
    } on Object catch (e) {
      if (over()) return;
      setState(
        () => _problem = e is JellyfinException
            ? e.error == JellyfinError.unreachable
                  ? 'Your server isn’t answering. Your place is kept.'
                  : 'Try again, or pick another version.'
            : _v.errorDescription ?? 'The file wouldn’t start.',
      );
      return;
    }
    _started = true;
    _sendReport(PlaybackPhase.started);
    if (widget.item.isEpisode && _next == null) _findNext();
    if (_segments.isEmpty) _loadSegments();
    if (_details == null) _loadDetails();
    _report = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _sendReport(PlaybackPhase.progress),
    );
    setState(() {});
    _showControls();
  }

  /// Points the player at the chosen tracks. Track numbers in the player
  /// count each kind in file order; a subtitle file is loaded on its own.
  /// [nudge]: seek to where we are, which makes the player apply a change
  /// mid-film (it otherwise keeps decoding the old track).
  void _applyTracks({bool nudge = false}) {
    final video = _video, source = _source;
    if (video == null || source == null) return;
    // Subtitles Honu draws don't depend on the engine calls below.
    final chosen = source.subtitles
        .where((t) => t.index == _subtitle)
        .firstOrNull;
    if (chosen != null &&
        chosen.deliveryMethod != 'Encode' &&
        _honuDraws(chosen)) {
      if (_drawn != chosen.index) _loadCues(chosen);
    } else {
      _drawn = null;
      _cues = const [];
    }
    try {
      log(
        '[tracks] want audio=$_audio subtitle=$_subtitle direct=${source.direct}; '
        'server audio=${[for (final t in source.audio) '${t.index}${t.external ? 'x' : ''}']} '
        'subs=${[for (final t in source.subtitles) '${t.index}${t.external ? 'x' : ''}${t.isText ? '' : 'img'}:${t.deliveryMethod}']}',
      );
      // Off, burned into the picture by the server, or drawn by Honu: the
      // engine shows none.
      final sub =
          chosen == null ||
              chosen.deliveryMethod == 'Encode' ||
              _honuDraws(chosen)
          ? null
          : chosen;
      final file =
          sub?.deliveryUrl != null &&
          (sub!.external || sub.deliveryMethod == 'External');
      // Where a track is among the file's own of its kind.
      int? inFile(List<MediaTrack> tracks, int? index) {
        final at = [
          for (final t in tracks)
            if (!t.external) t.index,
        ].indexOf(index ?? -1);
        return source.direct && at >= 0 ? at : null;
      }

      chooseTracks(
        video,
        audio: inFile(source.audio, _audio),
        subtitle: inFile(source.subtitles, sub?.index),
        subtitleFile: file ? '${_jf.baseUrl}${sub.deliveryUrl}' : null,
        hadFile: _subtitleFile,
        nudge: nudge,
        onUnreadable: sub == null
            ? null
            : () {
                if (!mounted || _subtitle != sub.index) return;
                _unreadable.add(sub.index);
                _applyTracks();
              },
      );
      _subtitleFile = file;
    } on Object catch (e) {
      log('[tracks] $e'); // the film still plays
    }
  }

  /// This user may download subtitles.
  bool _canFind = false;

  /// Find subtitles: once one is downloaded, the server lists it a moment
  /// later; then it plays as the subtitle track.
  Future<void> _findSubtitles() async {
    _openMenu(null);
    String key(MediaTrack t) => '${t.external}|${t.title}|${t.codec}';
    final before = [
      for (final t in _source?.subtitles ?? <MediaTrack>[]) key(t),
    ];
    if (!await findSubtitles(context, _jf, widget.item)) return;
    for (var i = 0; i < 10 && mounted; i++) {
      try {
        final now = await _jf.playbackSource(
          widget.item,
          maxBitrate: _maxBitrate,
          audioIndex: _audio,
          subtitleIndex: _subtitle ?? -1,
          version: widget.version,
        );
        final left = [...before];
        final added = now.subtitles
            .where((t) => !left.remove(key(t)))
            .firstOrNull;
        if (added != null) {
          _subtitle = added.index;
          await _open(_place);
          return;
        }
      } on JellyfinException {
        // Try again in a moment.
      }
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    }
  }

  /// Switches audio or subtitles: in the player when it can, otherwise by
  /// asking the server again (image subtitles, or a converted stream).
  void _chooseTracks({int? audio, int? subtitle, bool subtitleOff = false}) {
    final source = _source;
    if (source == null) return;
    MediaTrack? track(int? i) =>
        source.subtitles.where((t) => t.index == i).firstOrNull;
    final newSubtitle = subtitleOff ? null : (subtitle ?? _subtitle);
    final viaServer =
        !source.direct ||
        track(newSubtitle)?.isText == false ||
        track(_subtitle)?.isText == false;
    _audio = audio ?? _audio;
    _subtitle = newSubtitle;
    if (viaServer) {
      _open(_place);
    } else {
      _applyTracks(nudge: true);
      setState(() {});
    }
  }

  /// How many times the film was opened here: only the newest goes on.
  int _opens = 0;

  /// Where it was last told to start, until it does.
  Duration _at = Duration.zero;

  /// Playing, and the server knows.
  bool _started = false;

  /// Where it last really was: an engine that gives up mid-film says 0:00,
  /// one that lost the connection the film's end.
  Duration _last = Duration.zero;

  /// Broken off, not over; and where that was opened again before.
  bool _cut = false;
  Duration? _reopened;

  /// Where the film is, also while it opens again.
  Duration get _place => _started ? _v.position : _at;

  /// Tells the server it stopped; not for a film that never started, which
  /// would lose its place (a stop at 0:00).
  void _stopReporting() {
    _report?.cancel();
    // Then the pages underneath show your new place.
    if (_started) {
      _sendReport(PlaybackPhase.stopped)
          .whenComplete(() => userDataChanged.value++);
    }
    _started = _cut = false;
  }

  /// This player gives way to another item's: whatever is open on top of it
  /// (Find subtitles, the party's sheet) closes first.
  void _giveWayTo(PlayerPage next) {
    _tick?.cancel();
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    route.navigator!
      ..popUntil((r) => r == route)
      ..pushReplacement(MaterialPageRoute<void>(builder: (_) => next));
  }

  Future<void> _sendReport(PlaybackPhase phase) {
    final v = _v;
    // Fire and forget: a missed report must never interrupt playback.
    return _jf
        .reportPlayback(
          phase,
          widget.item,
          _cut || v.hasError ? _last : v.position,
          paused: !v.isPlaying,
          source: _source,
        )
        .catchError((Object _) {});
  }

  void _changed() {
    final v = _v;
    if (!v.isCompleted && !v.hasError) _last = v.position;
    // Well before its end the connection went: opened again from there. The
    // same place twice is its end (a file that says it's longer). A jump
    // there (Skip credits) is its end too, though it was far off just before.
    if (v.isCompleted &&
        mounted &&
        v.duration - _last > const Duration(seconds: 30) &&
        v.duration - (_seekTarget ?? Duration.zero) >
            const Duration(seconds: 30) &&
        (_reopened == null ||
            (_last - _reopened!).abs() > const Duration(seconds: 5))) {
      log('[play] broke off at ${_last.inSeconds} s');
      _reopened = _last;
      _cut = true;
      _open(_last);
      return;
    }
    if (v.isPlaying != _wasPlaying) {
      _wasPlaying = v.isPlaying;
      keepAwake(this, v.isPlaying);
      _sendReport(PlaybackPhase.progress); // paused / resumed
      _showControls();
    }
    if (_inParty && v.isBuffering != _wasBuffering) {
      _wasBuffering = v.isBuffering;
      _buffers(v.isBuffering);
    }
    if (v.isCompleted && mounted && _inParty) {
      return _groupNext();
    }
    if (v.isCompleted && mounted) {
      // The end: straight on to the next episode unless it was cancelled.
      if (_next != null && !_upNextCancelled) return _playNext();
      closePlayer(context);
      return;
    }
    _maybeUpNext(v);
    _followSegments(v.position);
    // About 10 times a second: with the controls away only what still shows.
    final looks = (
      v.isInitialized,
      v.hasError,
      v.aspectRatio,
      v.isPlaying,
      v.isBuffering,
    );
    if (!_controls && _drawn == null && looks == _looks) return;
    _looks = looks;
    setState(() {});
  }

  /// This is over for the group: on together to the next episode (Figma
  /// 09c), or, after the last one, closed as when alone.
  void _groupNext() {
    if (_askedNext) return;
    _askedNext = true;
    final sync = parties.sync, on = sync?.itemId;
    // Moved on already: the next one's player is on its way.
    if (sync == null || on == null || !sameId(on, widget.item.id)) return;
    sync.hasNext ? sync.next(_pid!) : closePlayer(context);
  }

  Future<void> _findNext() async {
    try {
      _next = await _jf.episodeAfter(widget.item);
    } on Object catch (e) {
      log('[up next] $e');
    }
    // Away from the server: only what's saved here can follow.
    if (!_jf.reachable.value && downloads.fileOf(_next?.id ?? '') == null) {
      _next = downloads.episodeAfter(widget.item);
    }
  }

  /// Puts the up-next card up at the credits (or 30 s before the end
  /// when the server doesn't know where they start), counting down 10 s.
  void _maybeUpNext(VideoPlayerValue v) {
    if (_next == null || _upNextCancelled || _countdown != null) return;
    // A party stops where its queue does (the season's end).
    if (_inParty && !(parties.sync?.hasNext ?? false)) return;
    if (v.duration < const Duration(minutes: 2)) return;
    final at = _credits ?? v.duration - const Duration(seconds: 30);
    if (v.position < at) return;
    _countdown = 10;
    _ring.forward(from: 0);
    _showControls();
    // Focus moves into the pod (the play button it replaces is gone).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _playNow.requestFocus();
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (_countdown! <= 1) {
        t.cancel();
        _playNext();
      } else {
        setState(() => _countdown = _countdown! - 1);
      }
    });
  }

  void _cancelUpNext() {
    _tick?.cancel();
    _ring.stop();
    setState(() {
      _countdown = null;
      _upNextCancelled = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _play.requestFocus();
    });
  }

  /// Swaps this player for the next episode's (this one reports Stopped
  /// as it closes, so the episode counts as watched).
  void _playNext() {
    final next = _next;
    if (next == null || !mounted) return;
    if (_inParty) {
      // For everyone: the group's queue moves on, and this player follows.
      _tick?.cancel();
      return _groupNext();
    }
    _giveWayTo(PlayerPage(jellyfin: _jf, item: next));
  }

  /// Fades the controls away now (Back); any press brings them back.
  void _hideControls() {
    _hide?.cancel();
    setState(() => _controls = false);
    _wake.requestFocus();
  }

  /// A tap on the picture. A phone: the controls go, or come back; not
  /// when it closed a menu (that tap's job), nor over Up next. With a
  /// pointer they only come: moving it has just shown them.
  void _tapped() {
    final closedMenu =
        DateTime.now().difference(_menuDismissed) <
        const Duration(milliseconds: 500);
    onPhone && _controls && _countdown == null && !closedMenu
        ? _hideControls()
        : _showControls();
  }

  DateTime _menuDismissed = DateTime(0);

  /// Shows the controls and hides them again after a few quiet seconds
  /// (only while playing; paused keeps them up).
  /// [focus]: where focus goes (play/pause unless said); [stay]: how long
  /// they stay up while playing.
  void _showControls({
    FocusNode? focus,
    Duration stay = const Duration(seconds: 4),
  }) {
    _hide?.cancel();
    if (!_controls || focus != null) {
      setState(() => _controls = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) (focus ?? _play).requestFocus();
      });
    }
    _hide = Timer(stay, () {
      // Not while paused, the up-next card or the menu is up, or a sheet.
      if (!mounted ||
          !_v.isPlaying ||
          _countdown != null ||
          _menu != null ||
          screenReaderOn) {
        return;
      }
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return _showControls();
      setState(() => _controls = false);
      _wake.requestFocus();
    });
  }

  DateTime _lastSeek = DateTime(0);
  Duration? _seekTarget; // where a seek is heading, until playback is there

  /// Which skip button is lit after an arrow key (see [HonuVideoPod.lit]).
  int _lit = 0;
  Timer? _unlight;

  /// An arrow key: 10 s back or on. Hidden controls stay hidden; showing,
  /// the button lights up.
  void _arrowSkip(int way) {
    final shown = _controls;
    _seekBy(_skip * way, show: shown);
    if (!shown) return;
    _unlight?.cancel();
    setState(() => _lit = way);
    _unlight = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _lit = 0);
    });
  }

  /// The group takes it [to] there: its end, reached so, is no lost
  /// connection. Presses here still adding up go on from their own.
  void _headed(Duration to) {
    if (DateTime.now().difference(_lastSeek) > const Duration(seconds: 1)) {
      _seekTarget = to;
    }
  }

  void _seekBy(Duration by, {bool show = true}) {
    final v = _v;
    // Still loading, its length is zero: a party would all go to the start.
    if (!v.isInitialized) {
      if (show) _showControls();
      return;
    }
    // Quick presses add up from where the last one was heading (the player
    // reports the new position only once it gets there).
    final from =
        _seekTarget != null &&
            DateTime.now().difference(_lastSeek) < const Duration(seconds: 1)
        ? _seekTarget!
        : v.position;
    _lastSeek = DateTime.now();
    var to = from + by;
    if (to < Duration.zero) to = Duration.zero;
    if (to > v.duration) to = v.duration;
    _seekTarget = to;
    if (_inParty) {
      // Everyone seeks together.
      parties.sync?.seek(to);
      if (show) _showControls();
      return;
    }
    _video?.seekTo(to);
    _sendReport(PlaybackPhase.progress);
    if (show) _showControls();
  }

  /// A moment picked with the pointer (not added to quick presses).
  void _seekTo(Duration to) {
    _lastSeek = DateTime(0);
    _seekBy(to - _v.position);
  }

  void _playPause() {
    if (_inParty) {
      // Everyone pauses and plays together.
      _v.isPlaying ? parties.sync?.pause() : parties.sync?.unpause();
    } else {
      _v.isPlaying ? _video?.pause() : _video?.play();
    }
    _showControls();
  }

  /// The pod's settings menu (Figma 09b, 09e): grows out of the pill.
  /// null: closed.
  _Menu? _menu;

  /// The level we came back from, so Back lands on its row (Subtitles,
  /// Quality, …) rather than nowhere.
  _Menu? _menuFrom;

  /// The pod's settings button: down from the last menu row goes here, so
  /// A closes the menu again.
  final _settingsButton = FocusNode();

  /// The pod's volume button: Volume closes back to it.
  final _volumeButton = FocusNode();

  void _volumeChanged() => _video?.setVolume(_covered ? 0 : appVolume.value);

  void _openMenu(_Menu? menu) {
    final from = _menu;
    setState(() {
      _menuFrom = menu == _Menu.root && _menu != _Menu.root ? _menu : null;
      _menu = menu;
    });
    if (menu == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        (from == _Menu.volume ? _volumeButton : _settingsButton).requestFocus();
      });
    }
    _showControls();
  }

  List<PodMenuRow> _menuRows() {
    final source = _source;
    MediaTrack? current(List<MediaTrack> list, int? index) =>
        list.where((t) => t.index == index).firstOrNull;
    switch (_menu) {
      case null || _Menu.volume:
        return const [];
      case _Menu.root:
        return [
          if (source != null && source.subtitles.isNotEmpty)
            PodMenuRow(
              label: 'Subtitles',
              value: current(source.subtitles, _subtitle)?.name ?? 'Off',
              more: true,
              start: (_menuFrom ?? _Menu.subtitles) == _Menu.subtitles,
              onSelect: () => _openMenu(_Menu.subtitles),
            ),
          if (source != null && source.audio.length > 1)
            PodMenuRow(
              label: 'Audio',
              value: current(source.audio, _audio)?.name ?? '',
              more: true,
              start:
                  _menuFrom == _Menu.audio ||
                  (_menuFrom == null && source.subtitles.isEmpty),
              onSelect: () => _openMenu(_Menu.audio),
            ),
          if (source != null && source.subtitles.any(_honuDraws))
            PodMenuRow(
              label: 'Subtitle style',
              value: _style.size.label,
              more: true,
              start: _menuFrom == _Menu.subtitleStyle,
              onSelect: () => _openMenu(_Menu.subtitleStyle),
            ),
          if (_details?.chapters.isNotEmpty ?? false)
            PodMenuRow(
              label: 'Chapters',
              value: '${_details!.chapters.length}',
              more: true,
              start: _menuFrom == _Menu.chapters,
              onSelect: () => _openMenu(_Menu.chapters),
            ),
          PodMenuRow(
            label: 'Quality',
            value: videoQualities[_maxBitrate] ?? '',
            more: true,
            start:
                _menuFrom == _Menu.quality ||
                (_menuFrom == null &&
                    (source == null ||
                        (source.subtitles.isEmpty && source.audio.length < 2))),
            onSelect: () => _openMenu(_Menu.quality),
          ),
          // Watch party (Figma 16c, 16d): start one, or its people and end.
          if (parties.current case final party?) ...[
            PodMenuRow(
              label: 'Watch party',
              value:
                  '${party.people} ${party.people == 1 ? 'person' : 'people'}',
              more: true,
              onSelect: _partySheet,
            ),
            PodMenuRow(
              label: party == parties.hosting
                  ? 'End watch party'
                  : 'Leave watch party',
              onSelect: () {
                _openMenu(null);
                party == parties.hosting ? parties.end() : parties.leave();
              },
            ),
          ] else if (parties.available)
            PodMenuRow(
              label: 'Start a watch party',
              more: true,
              onSelect: _partySheet,
            ),
        ];
      case _Menu.subtitles:
        return [
          if (_canFind)
            PodMenuRow(
              label: 'Find subtitles',
              more: true,
              onSelect: _findSubtitles,
            ),
          PodMenuRow(
            label: 'Off',
            checked: _subtitle == null,
            start: _subtitle == null,
            onSelect: () {
              _openMenu(null);
              if (_subtitle != null) _chooseTracks(subtitleOff: true);
            },
          ),
          for (final t in source?.subtitles ?? const <MediaTrack>[])
            PodMenuRow(
              label: t.name,
              value: t.detail,
              checked: t.index == _subtitle,
              start: t.index == _subtitle,
              onSelect: () {
                _openMenu(null);
                if (t.index != _subtitle) _chooseTracks(subtitle: t.index);
              },
            ),
        ];
      case _Menu.audio:
        return [
          for (final t in source?.audio ?? const <MediaTrack>[])
            PodMenuRow(
              label: t.name,
              value: t.detail,
              checked: t.index == _audio,
              start: t.index == _audio,
              onSelect: () {
                _openMenu(null);
                if (t.index != _audio) _chooseTracks(audio: t.index);
              },
            ),
        ];
      case _Menu.chapters:
        final now = _chapterNow;
        return [
          for (final (i, c) in (_details?.chapters ?? const []).indexed)
            PodMenuRow(
              label: c.name,
              value: formatTime(c.start),
              checked: i == now,
              start: i == (now ?? 0),
              onSelect: () {
                _openMenu(null);
                _seekTo(c.start);
              },
            ),
        ];
      case _Menu.subtitleStyle:
        // Size here; colour, background and position are in Settings.
        return [
          for (final size in SubtitleSize.values)
            PodMenuRow(
              label: size.label,
              checked: size == _style.size,
              start: size == _style.size,
              onSelect: () {
                HonuServices.maybeOf(context)?.settings.subtitleSize = size;
                _openMenu(_Menu.root);
              },
            ),
        ];
      case _Menu.quality:
        final now = _maxBitrate;
        return [
          for (final e in videoQualities.entries)
            PodMenuRow(
              label: e.value,
              checked: e.key == now,
              start: e.key == now,
              onSelect: () {
                _openMenu(null);
                if (e.key == now) return;
                HonuServices.maybeOf(context)?.settings
                    .setMaxBitrate(_jf.baseUrl, e.key);
                _open(_place);
              },
            ),
        ];
    }
  }

  /// The subtitles, clear of the pod and scrub bar while they're up. On a
  /// phone, on a 1500 canvas of their own: the size they were chosen at,
  /// whatever size the buttons are.
  Widget _subtitles(BuildContext context, Duration at) {
    Widget lines(double lift) => VideoSubtitles(
      cues: cuesAt(_cues, at),
      style:
          HonuServices.maybeOf(context)?.settings.subtitleStyle ??
          defaultSubtitleStyle,
      lift: _controls ? lift : 0,
    );
    if (!phoneLayout) return lines(300);
    const wide = 1500.0;
    final lift = (_scrub + 20) * wide / MediaQuery.sizeOf(context).width - 80;
    return IgnorePointer(
      child: TvCanvas(
        width: wide,
        child: Stack(children: [lines(lift)]),
      ),
    );
  }

  /// The film's name and its year or episode, at the top.
  Widget _title(MediaItem item) {
    final ink = context.colors.textPrimary;
    return LayoutBuilder(
      // Beside a party in a narrow window there's no room for even a word.
      builder: (context, box) => box.maxWidth < 80
          ? const SizedBox()
          : ConstrainedBox(
              constraints: BoxConstraints(minHeight: controlHeight),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HonuText.button.copyWith(
                      color: ink,
                      shadows: legibleShadows,
                    ),
                  ),
                  if (item.episodeLine ?? item.years case final sub?)
                    Text(
                      HonuText.label(sub),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HonuText.labelStyle.copyWith(
                        color: ink,
                        shadows: legibleShadows,
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  // Closer to the screen's edges on a phone, which has less room, but clear
  // of the Dynamic Island: it hid the scrub bar's dot.
  double get _side {
    if (!phoneLayout) return backLeft;
    final p = MediaQuery.paddingOf(context);
    return math.max(64, math.max(p.left, p.right) + 20);
  }

  double get _top => phoneLayout ? 36 : 60;
  double get _low => phoneLayout ? 36 : 50; // under the pod

  /// The scrub bar's top, up from the bottom.
  double get _scrub => phoneLayout ? 222 : 268;

  /// How many of the menu's rows the screen has room for (a phone: about
  /// three and a half, the half one showing there's more to scroll to).
  double _fit(BuildContext context) => phoneLayout
      ? PodMenuPanel.rowsIn(
          (MediaQuery.sizeOf(context).height - _low - 16) / podScale -
              HonuSize.pod.height,
        )
      : PodMenuPanel.maxRows;

  /// "Settings" or "Settings · Subtitles" above the rows.
  String get _menuTitle => switch (_menu) {
    _Menu.subtitles => 'Settings  ›  Subtitles',
    _Menu.audio => 'Settings  ›  Audio',
    _Menu.quality => 'Settings  ›  Quality',
    _Menu.subtitleStyle => 'Settings  ›  Subtitle size',
    _Menu.chapters => 'Settings  ›  Chapters',
    _ => 'Settings',
  };

  @override
  void dispose() {
    holdSettingsMenu(this, false);
    if (--_players == 0) {
      _music?.underVideo = false;
      if (onPhone) {
        turnScreen(sideways: false);
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
    }
    if (filmCommands == _remote) filmCommands = null;
    _syncCommands?.cancel();
    _held?.cancel();
    _coming?.cancel();
    _stuck?.cancel();
    _easing?.cancel();
    _syncQueues?.cancel();
    parties.removeListener(_partyChanged);
    if (parties.watcher == this) parties.watching = null;
    appVolume.removeListener(_volumeChanged);
    keepAwake(this, false);
    _hide?.cancel();
    _report?.cancel();
    _tick?.cancel();
    _ring.dispose();
    _settingsButton.dispose();
    _unlight?.cancel();
    _volumeButton.dispose();
    final video = _video;
    if (video != null) {
      video.removeListener(_changed);
      _stopReporting();
      video.dispose();
    }
    _wake.dispose();
    _skipNode.dispose();
    _play.dispose();
    _playNow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final v = _v;
    final item = widget.item;
    if (_problem != null || v.hasError) {
      return Scaffold(
        backgroundColor: const Color(0xFF000000),
        body: HonuMessage(
          icon: HonuIcons.alert,
          iconColor: c.error,
          title: 'Couldn’t play this',
          body: _problem ?? v.errorDescription ?? 'The file wouldn’t start.',
          actions: [
            HonuButton(
              label: 'Try again',
              autofocus: true,
              onPressed: () {
                setState(() => _problem = null);
                _open(_last);
              },
            ),
            HonuButton(
              label: 'Back',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ],
        ),
      );
    }
    // B with the menu open goes back a level, then closes it; with the
    // controls up, it fades them away; then it leaves the video.
    return PopScope(
      // (Still opening: Back just leaves.)
      canPop: _video == null || (_menu == null && !_controls),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_menu != null) {
          _openMenu(
            _menu == _Menu.root || _menu == _Menu.volume ? null : _Menu.root,
          );
        } else {
          _hideControls();
        }
      },
      // Esc is Back on a keyboard, like B on the controller.
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.of(context).maybePop(),
          // Space plays and pauses, wherever focus is.
          const SingleActivator(LogicalKeyboardKey.space): _playPause,
          // Desktop: the arrow keys skip 10 s (menus keep them).
          if (desktopLayout && _menu == null && _countdown == null) ...{
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                _arrowSkip(-1),
            const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                _arrowSkip(1),
          },
        },
        child: Scaffold(
          backgroundColor: const Color(0xFF000000),
          body: MouseRegion(
            // The pointer moving brings the controls back (desktop); it
            // hides with them.
            onHover: (_) => _showControls(),
            cursor: _controls ? MouseCursor.defer : SystemMouseCursors.none,
            child: GestureDetector(
              // The black bars too, where there's nothing to hit.
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: _tapped,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Center(
                    child: _video != null && v.isInitialized
                        ? AspectRatio(
                            aspectRatio: v.aspectRatio,
                            child: VideoPlayer(_video!),
                          )
                        : const SizedBox(),
                  ),
                  if (_drawn != null) _subtitles(context, v.position),
                  // Joining a party: seen and heard once it's in step.
                  if (_inParty)
                    IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: _covered ? 1 : 0,
                        // Gone gently; there at once.
                        duration: Duration(milliseconds: _covered ? 0 : 400),
                        child: ColoredBox(
                          color: const Color(0xFF000000),
                          child: Center(
                            child: PhoneLoading(
                              size: 64 * podScale,
                              moving: _covered,
                              color: artAccent(
                                context,
                                blurHashColour(widget.item.artBlurHash),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  // While hidden, this holds focus: any press just wakes controls.
                  // (Actions above the focused node, so its presses reach them.)
                  Actions(
                    actions: {
                      DirectionalFocusIntent:
                          CallbackAction<DirectionalFocusIntent>(
                            onInvoke: (_) => _showControls(),
                          ),
                      ActivateIntent: CallbackAction<ActivateIntent>(
                        onInvoke: (_) => _showControls(),
                      ),
                    },
                    child: Focus(
                      focusNode: _wake,
                      child: ShowControls(hidden: !_controls, _showControls),
                    ),
                  ),
                  IgnorePointer(
                    ignoring: !_controls,
                    child: AnimatedOpacity(
                      opacity: _controls ? 1 : 0,
                      duration: const Duration(milliseconds: 250),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Desktop: a back button, where every page has one.
                          if (desktopLayout)
                            Positioned(
                              left: _side,
                              top: _top,
                              child: ExcludeFocus(
                                child: HonuIconButton(
                                  icon: HonuIcons.back,
                                  // Takes the art's colour, as the pod does.
                                  tint: blurHashColour(widget.item.artBlurHash),
                                  semanticLabel: 'Back',
                                  // Leaves at once (a Back key hides the controls first).
                                  onPressed: () => Navigator.of(context).pop(),
                                ),
                              ),
                            ),
                          // The title beside the back button, the party
                          // opposite: both as tall as the button, and
                          // centred on it.
                          Positioned(
                            left: desktopLayout
                                ? _side + controlHeight + playerTopGap
                                : _side,
                            right: _side,
                            top: _top,
                            child: LayoutBuilder(
                              builder: (context, box) => Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: _title(item)),
                                  const SizedBox(width: playerTopGap),
                                  PartyCorner(
                                    jellyfin: _jf,
                                    width: box.maxWidth - playerTopGap,
                                    onNews: _showControls,
                                    onMore: _partySheet,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_countdown == null)
                            Positioned(
                              left: _side,
                              right: _side,
                              // 268 above the bottom: on a 1080 screen, 812.
                              top: MediaQuery.sizeOf(context).height - _scrub,
                              // Out of reach while the pod menu is open, so
                              // moving down a menu stays in the pod.
                              child: ExcludeFocus(
                                excluding: _menu != null,
                                child: ScrubBar(
                                  position: v.position,
                                  duration: v.duration,
                                  onSeek: _seekBy,
                                  onSeekTo: _seekTo,
                                  preview: _preview,
                                ),
                              ),
                            ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: _low,
                            child: Center(
                              // Between the pod's buttons isn't the picture.
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: _showControls,
                                child: Actions(
                                  // Any move on the pod keeps the controls up.
                                  actions: {
                                    DirectionalFocusIntent:
                                        CallbackAction<DirectionalFocusIntent>(
                                          onInvoke: (i) {
                                            _showControls();
                                            // The up-next pod keeps focus: only
                                            // left and right, between its buttons.
                                            if (_countdown != null &&
                                                (i.direction ==
                                                        TraversalDirection.up ||
                                                    i.direction ==
                                                        TraversalDirection
                                                            .down)) {
                                              return null;
                                            }
                                            FocusManager.instance.primaryFocus
                                                ?.focusInDirection(i.direction);
                                            return null;
                                          },
                                        ),
                                  },
                                  child: _countdown != null && _next != null
                                      ? _UpNextPod(
                                          jellyfin: _jf,
                                          next: _next!,
                                          ring: _ring,
                                          playNow: _playNow,
                                          onPlay: _playNext,
                                          onCancel: _cancelUpNext,
                                        )
                                      : HonuVideoPod(
                                          tint: blurHashColour(
                                            widget.item.artBlurHash,
                                          ),
                                          playFocusNode: _play,
                                          settingsFocusNode: _settingsButton,
                                          skip: switch (_skippable) {
                                            final s? => (
                                              label: _skipLabel(s.type),
                                              onSkip: _skipPart,
                                              node: _skipNode,
                                            ),
                                            null => null,
                                          },
                                          playing: v.isPlaying,
                                          position: v.position,
                                          duration: v.duration,
                                          onPlayPause: _playPause,
                                          onRewind: () => _seekBy(-_skip),
                                          onForward: () => _seekBy(_skip),
                                          onSettings: () => _openMenu(
                                            _menu == null ||
                                                    _menu == _Menu.volume
                                                ? _Menu.root
                                                : null,
                                          ),
                                          onVolume: () => _openMenu(
                                            _menu == _Menu.volume
                                                ? null
                                                : _Menu.volume,
                                          ),
                                          volumeFocusNode: _volumeButton,
                                          volumeOpen: _menu == _Menu.volume,
                                          onDismiss: () {
                                            _menuDismissed = DateTime.now();
                                            _openMenu(null);
                                          },
                                          lit: _lit,
                                          menu: _menu == null
                                              ? null
                                              : _menu == _Menu.volume
                                              ? PodVolumePanel(
                                                  onDown: _volumeButton
                                                      .requestFocus,
                                                )
                                              : PodMenuPanel(
                                                  // One panel per level: fresh rows
                                                  // and focus each time.
                                                  key: ValueKey(_menu),
                                                  title: _menuTitle,
                                                  onBack: _menu == _Menu.root
                                                      ? null
                                                      : () => _openMenu(
                                                          _Menu.root,
                                                        ),
                                                  rows: _menuRows(),
                                                  fit: _fit(context),
                                                  onDownFromLast:
                                                      _settingsButton
                                                          .requestFocus,
                                                ),
                                          menuHeight: _menu == _Menu.volume
                                              ? PodVolumePanel.height
                                              : PodMenuPanel.heightFor(
                                                  _menuRows().length,
                                                  fit: _fit(context),
                                                ),
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ],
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

enum _Menu { root, subtitles, audio, quality, subtitleStyle, chapters, volume }

/// Figma 09c: the next episode's still in the circle with a ring that
/// runs down with the countdown; Play now (focused) and Cancel in the pill.
class _UpNextPod extends StatelessWidget {
  const _UpNextPod({
    required this.jellyfin,
    required this.next,
    required this.ring,
    required this.playNow,
    required this.onPlay,
    required this.onCancel,
  });

  final Jellyfin jellyfin;
  final MediaItem next;
  final FocusNode playNow;

  /// 0 → 1 over the countdown; the ring shows what's left, smoothly.
  final Animation<double> ring;
  final VoidCallback onPlay;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final still = next.wideImage;
    return HonuPod(
      tint: blurHashColour(next.artBlurHash),
      circle: SizedBox(
        width: 126,
        height: 126,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.all(6),
              child: ClipOval(
                child: still == null
                    ? ColoredBox(color: c.surfaceGlass)
                    : Image(
                        image: serverImage(
                          jellyfin.imageUrl(still, maxWidth: 240),
                          jellyfin.headers,
                        ),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            ColoredBox(color: c.surfaceGlass),
                      ),
              ),
            ),
            CustomPaint(painter: _Ring(ring, c.accentSage)),
          ],
        ),
      ),
      content: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              // Condensed, as the mini player's lines.
              spacing: 2,
              children: [
                Text(
                  HonuText.label('Next up'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: HonuText.labelStyle.copyWith(
                    height: 1.25,
                    color: c.textOnPlastic,
                  ),
                ),
                Text(
                  next.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: HonuText.bodySmall.copyWith(
                    fontWeight: FontWeight.w500,
                    height: 1.3,
                    color: c.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          HonuButton(
            label: 'Play now',
            icon: HonuIcons.play,
            size: HonuButtonSize.small,
            autofocus: true,
            focusNode: playNow,
            onPressed: onPlay,
          ),
          HonuButton(
            label: 'Cancel',
            size: HonuButtonSize.small,
            onPressed: onCancel,
          ),
        ],
      ),
    );
  }
}

/// The countdown ring around the circle, shrinking smoothly as [progress]
/// runs 0 → 1 (redrawn every frame, not once a second).
class _Ring extends CustomPainter {
  _Ring(this.progress, this.color) : super(repaint: progress);
  final Animation<double> progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawArc(
    (Offset.zero & size).deflate(2),
    -1.5708, // from the top
    6.2832 * (1 - progress.value),
    false,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round,
  );

  @override
  bool shouldRepaint(_Ring old) =>
      old.progress != progress || old.color != color;
}
