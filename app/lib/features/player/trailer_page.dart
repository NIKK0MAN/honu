// A trailer from the web, in Honu's own player: yt-dlp finds the
// stream, the video plays full screen with the same controls as the
// player: the scrub bar and the video pod (play/pause, back and forward
// 10 s, time, and settings for subtitles when the video has any). The
// controls fade after a few seconds; any press brings them back. B / Esc
// closes (a menu first). Trailers on the server itself play in the normal
// player instead.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../core/desktop_bridge.dart';
import '../../core/log.dart';
import '../../core/playback/volume.dart';
import '../../core/playback/keep_awake.dart';
import '../../core/playback/subtitles.dart';
import '../../core/playback/trailers.dart';
import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/message.dart';
import '../../ui/pod.dart';
import '../../ui/pod_lane.dart';
import '../../ui/layout.dart';
import '../../ui/pod_menu.dart';
import '../../ui/tokens.dart';
import '../note.dart';
import '../onboarding/services.dart';
import 'player_page.dart' show closePlayer;
import 'video_parts.dart';

/// The trailer's page in the YouTube app or the browser, where Honu can't
/// play it itself: on phones, and in the App Store's Mac version.
Future<void> openTrailerLink(BuildContext context, String url) async {
  final link = webLink(url);
  if (link == null) return;
  try {
    if (await launchUrl(link, mode: LaunchMode.externalApplication)) return;
  } on PlatformException {
    // Nothing opens it: say so.
  }
  if (!context.mounted) return;
  await showNote(
    context,
    eyebrow: 'Trailer',
    title: 'Couldn’t open the trailer',
    body: 'Nothing on this device opens YouTube links.',
  );
}

class TrailerPage extends StatefulWidget {
  const TrailerPage({
    super.key,
    required this.title,
    required this.url,
    this.tint,
  });

  /// The film's or show's name, shown with the pod.
  final String title;

  /// Its art's colour, for the pod (as on its details pod).
  final Color? tint;

  /// The trailer's page on the web (YouTube).
  final String url;

  @override
  State<TrailerPage> createState() => _TrailerPageState();
}

class _TrailerPageState extends State<TrailerPage> {
  VideoPlayerController? _video;
  TrailerStream? _stream;
  bool _failed = false;
  bool _controls = true;
  Timer? _hide;
  // Holds focus while the controls are away; never reached by moving, so
  // focus can't get lost in it while they show.
  final _wake = FocusNode(skipTraversal: true);
  final _play = FocusNode();
  final _settings = FocusNode();

  bool _menu = false; // a pod menu is open: subtitles, or volume when
  bool _volumeOpen = false;
  final _volumeButton = FocusNode();
  TrailerSubtitle? _subtitle; // the one shown, null: off
  List<Cue> _cues = const [];

  static const _skip = Duration(seconds: 10);

  @override
  void initState() {
    super.initState();
    holdSettingsMenu(this, true);
    appVolume.addListener(_volumeChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      HonuServices.maybeOf(context)?.music?.pause();
    });
    _start();
  }

  Future<void> _start() async {
    final stream = await trailerStream(widget.url);
    if (!mounted) {
      await stream?.close();
      return;
    }
    if (stream == null) return setState(() => _failed = true);
    _stream = stream;
    final video = VideoPlayerController.networkUrl(Uri.parse(stream.url));
    try {
      await video.initialize();
      if (!mounted) return await video.dispose();
      await video.setVolume(appVolume.value);
      video.addListener(_changed);
      await video.play();
      setState(() => _video = video);
      _showControls();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _play.requestFocus();
      });
    } on Object {
      await video.dispose();
      if (mounted) setState(() => _failed = true);
    }
  }

  void _changed() {
    if (!mounted) return;
    keepAwake(this, _video?.value.isPlaying ?? false);
    // The end: back to the details.
    if (_video?.value.isCompleted ?? false) {
      closePlayer(context);
      return;
    }
    setState(() {});
  }

  void _showControls() {
    _hide?.cancel();
    if (!_controls) {
      setState(() => _controls = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _play.requestFocus();
      });
    }
    _hide = Timer(const Duration(seconds: 4), () {
      if (!mounted || !(_video?.value.isPlaying ?? false) || _menu) return;
      if (screenReaderOn) return;
      setState(() => _controls = false);
      _wake.requestFocus();
    });
  }

  void _playPause() {
    final v = _video;
    if (v == null) return;
    v.value.isPlaying ? v.pause() : v.play();
    _showControls();
  }

  void _seekBy(Duration by, {bool show = true}) {
    final v = _video;
    if (v == null) return;
    var to = v.value.position + by;
    if (to < Duration.zero) to = Duration.zero;
    if (to > v.value.duration) to = v.value.duration;
    v.seekTo(to);
    if (show) _showControls();
  }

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

  void _volumeChanged() => _video?.setVolume(appVolume.value);

  void _setMenu(bool open, {bool volume = false}) {
    final wasVolume = _volumeOpen;
    setState(() {
      _menu = open;
      _volumeOpen = open && volume;
    });
    if (!open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) (wasVolume ? _volumeButton : _settings).requestFocus();
      });
    }
    _showControls();
  }

  Future<void> _pick(TrailerSubtitle? subtitle) async {
    _setMenu(false);
    setState(() {
      _subtitle = subtitle;
      _cues = const [];
    });
    if (subtitle == null) return;
    try {
      final client = HttpClient();
      final res = await (await client.getUrl(Uri.parse(subtitle.url))).close();
      final text = await res.transform(utf8.decoder).join();
      client.close();
      if (mounted && _subtitle == subtitle) {
        setState(() => _cues = parseCues(text));
      }
    } on Object catch (e) {
      log('[trailer] subtitles: $e');
    }
  }

  @override
  void dispose() {
    holdSettingsMenu(this, false);
    appVolume.removeListener(_volumeChanged);
    _volumeButton.dispose();
    _unlight?.cancel();
    keepAwake(this, false);
    _hide?.cancel();
    _video
      ?..removeListener(_changed)
      ..dispose();
    _wake.dispose();
    _play.dispose();
    _settings.dispose();
    _stream?.close();
    super.dispose();
  }

  List<PodMenuRow> _rows() => [
    PodMenuRow(
      label: 'Off',
      checked: _subtitle == null,
      start: _subtitle == null,
      onSelect: () => _pick(null),
    ),
    for (final s in _stream?.subtitles ?? const <TrailerSubtitle>[])
      PodMenuRow(
        label: s.name,
        checked: s == _subtitle,
        start: s == _subtitle,
        onSelect: () => _pick(s),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    const c = HonuColors.dark;
    final video = _video;
    final v = video?.value;
    final subtitles = _stream?.subtitles ?? const [];
    return PodPage(
      lane: HonuServices.maybeOf(context)?.lane,
      mode: LaneMode.hidden,
      child: PopScope(
        // B closes the subtitles menu first, then fades the controls,
        // then leaves.
        // (Still finding it, or it failed: Back just leaves.)
        canPop: _failed || _video == null || (!_menu && !_controls),
        onPopInvokedWithResult: (popped, _) {
          if (popped) return;
          if (_menu) return _setMenu(false);
          _hide?.cancel();
          setState(() => _controls = false);
          _wake.requestFocus();
        },
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(context).maybePop(),
            const SingleActivator(LogicalKeyboardKey.space): _playPause,
            // Desktop: the arrow keys skip 10 s (menus keep them).
            if (desktopLayout && !_menu) ...{
              const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                  _arrowSkip(-1),
              const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                  _arrowSkip(1),
            },
          },
          child: Scaffold(
            backgroundColor: const Color(0xFF000000),
            body: _failed
                ? HonuMessage(
                    icon: HonuIcons.trailer,
                    title: 'Couldn’t play the trailer',
                    body:
                        'It may have been taken down, or the connection is '
                        'having a moment.',
                    actions: [
                      HonuButton(
                        label: 'Back',
                        autofocus: true,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ],
                  )
                : MouseRegion(
                    // The pointer moving brings the controls back (desktop); it
                    // hides with them.
                    onHover: (_) => _showControls(),
                    cursor: _controls
                        ? MouseCursor.defer
                        : SystemMouseCursors.none,
                    child: GestureDetector(
                      onTap: _showControls,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Center(
                            child: v != null && v.isInitialized
                                ? AspectRatio(
                                    aspectRatio: v.aspectRatio,
                                    child: VideoPlayer(video!),
                                  )
                                : Text(
                                    HonuText.label('Finding the trailer…'),
                                    style: HonuText.labelStyle.copyWith(
                                      color: c.textOnPlastic,
                                    ),
                                  ),
                          ),
                          if (v != null && _subtitle != null)
                            VideoSubtitles(
                              cues: cuesAt(_cues, v.position),
                              style:
                                  HonuServices.maybeOf(context)
                                      ?.settings
                                      .subtitleStyle ??
                                  defaultSubtitleStyle,
                              lift: _controls ? 300 : 0,
                            ),
                          // While the controls are away, this holds focus:
                          // any press brings them back.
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
                              autofocus: true,
                              child: ShowControls(
                                hidden: !_controls,
                                _showControls,
                              ),
                            ),
                          ),
                          if (v != null && v.isInitialized)
                            IgnorePointer(
                              ignoring: !_controls,
                              child: AnimatedOpacity(
                                opacity: _controls ? 1 : 0,
                                duration: const Duration(milliseconds: 250),
                                child: ExcludeFocus(
                                  excluding: !_controls,
                                  child: Stack(
                                    children: [
                                      // Desktop: a back button, where every page has one.
                                      if (desktopLayout)
                                        Positioned(
                                          left: backLeft,
                                          top: 60,
                                          child: ExcludeFocus(
                                            child: HonuIconButton(
                                              icon: HonuIcons.back,
                                              // Takes the art's colour, as the pod does.
                                              tint: widget.tint,
                                              semanticLabel: 'Back',
                                              onPressed: () =>
                                                  Navigator.of(context).pop(),
                                            ),
                                          ),
                                        ),
                                      Positioned(
                                        left: desktopLayout
                                            ? backLeft + 64 + 24
                                            : 96,
                                        top: 60,
                                        child: Text(
                                          '${widget.title} · Trailer',
                                          style: HonuText.button.copyWith(
                                            color: c.textPrimary,
                                            shadows: legibleShadows,
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        left: 96,
                                        right: 96,
                                        // 268 above the bottom: on a 1080 screen, 812.
                                        top:
                                            MediaQuery.sizeOf(context).height -
                                            268,
                                        child: ExcludeFocus(
                                          excluding: _menu,
                                          child: ScrubBar(
                                            position: v.position,
                                            duration: v.duration,
                                            onSeek: _seekBy,
                                            onSeekTo: (to) =>
                                                _seekBy(to - v.position),
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        bottom: 50,
                                        child: Center(
                                          // Any move on the pod keeps the
                                          // controls up.
                                          child: Actions(
                                            actions: {
                                              DirectionalFocusIntent:
                                                  CallbackAction<
                                                    DirectionalFocusIntent
                                                  >(
                                                    onInvoke: (i) {
                                                      _showControls();
                                                      FocusManager
                                                          .instance
                                                          .primaryFocus
                                                          ?.focusInDirection(
                                                            i.direction,
                                                          );
                                                      return null;
                                                    },
                                                  ),
                                            },
                                            child: HonuVideoPod(
                                              tint: widget.tint,
                                              playFocusNode: _play,
                                              settingsFocusNode: _settings,
                                              playing: v.isPlaying,
                                              position: v.position,
                                              duration: v.duration,
                                              onPlayPause: _playPause,
                                              onRewind: () => _seekBy(-_skip),
                                              onForward: () => _seekBy(_skip),
                                              // Settings only when the video
                                              // has subtitles to choose.
                                              onSettings: subtitles.isEmpty
                                                  ? null
                                                  : () => _setMenu(
                                                      !_menu || _volumeOpen,
                                                    ),
                                              onVolume: () => _setMenu(
                                                !_volumeOpen,
                                                volume: true,
                                              ),
                                              volumeFocusNode: _volumeButton,
                                              volumeOpen: _volumeOpen,
                                              onDismiss: () => _setMenu(false),
                                              lit: _lit,
                                              menu: _volumeOpen
                                                  ? PodVolumePanel(
                                                      onDown: _volumeButton
                                                          .requestFocus,
                                                    )
                                                  : _menu
                                                  ? PodMenuPanel(
                                                      title: 'Subtitles',
                                                      rows: _rows(),
                                                      onDownFromLast: _settings
                                                          .requestFocus,
                                                    )
                                                  : null,
                                              menuHeight: _volumeOpen
                                                  ? PodVolumePanel.height
                                                  : PodMenuPanel.heightFor(
                                                      _rows().length,
                                                    ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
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
      ),
    );
  }
}
