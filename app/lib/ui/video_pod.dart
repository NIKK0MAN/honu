// The video player's pod, and lengths and times as Honu writes them.
part of 'pod.dart';

/// Video pod: play/pause circle; −10 s, +10 s, time and settings in the pill.
class HonuVideoPod extends StatelessWidget {
  const HonuVideoPod({
    super.key,
    required this.playing,
    required this.position,
    required this.duration,
    required this.onPlayPause,
    required this.onRewind,
    required this.onForward,
    this.onSettings,
    this.autofocus = true,
    this.playFocusNode,
    this.settingsFocusNode,
    this.menu,
    this.menuHeight = 0,
    this.tint,
    this.onVolume,
    this.volumeFocusNode,
    this.volumeOpen = false,
    this.onDismiss,
    this.lit = 0,
    this.skip,
  });

  /// −1 or 1: the −10 s or +10 s button lights up for a moment (the arrow
  /// keys skipped while the controls showed).
  final int lit;

  /// Skip intro (Figma 09f): a pill in place of the time while
  /// there's an intro, recap or credits to skip; [skip]'s node takes focus.
  final ({String label, VoidCallback onSkip, FocusNode node})? skip;

  /// See [HonuPod.onDismiss].
  final VoidCallback? onDismiss;

  final FocusNode? settingsFocusNode;

  /// Desktop: the speaker button, which opens the Volume menu ([menu] then
  /// holds it, and [volumeOpen] is true).
  final VoidCallback? onVolume;
  final FocusNode? volumeFocusNode;
  final bool volumeOpen;

  /// See [HonuPod.tint].
  final Color? tint;

  /// The play/pause circle's focus, so the player can return to it.
  final FocusNode? playFocusNode;

  /// The settings menu, grown out of the pill while open.
  final Widget? menu;
  final double menuHeight;

  final bool playing;
  final Duration position;
  final Duration duration;
  final VoidCallback onPlayPause;
  final VoidCallback onRewind;
  final VoidCallback onForward;

  /// Null: no settings button (a trailer has nothing to set).
  final VoidCallback? onSettings;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HonuPod(
      menu: menu,
      menuHeight: menuHeight,
      onDismiss: onDismiss,
      tint: tint,
      circle: PodCircleButton(
        icon: playing ? HonuIcons.pause : HonuIcons.play,
        semanticLabel: playing ? 'Pause' : 'Play',
        onPressed: onPlayPause,
        autofocus: autofocus,
        focusNode: playFocusNode,
      ),
      content: Row(
        spacing: 8,
        children: [
          PodButton(
            icon: HonuIcons.rw,
            semanticLabel: 'Rewind 10 seconds',
            selected: lit < 0,
            onPressed: onRewind,
          ),
          PodButton(
            icon: HonuIcons.ff,
            semanticLabel: 'Forward 10 seconds',
            selected: lit > 0,
            onPressed: onForward,
          ),
          Expanded(
            child: Center(
              // The pill fades and grows in over the time, and back.
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: ScaleTransition(
                    scale: Tween(begin: 0.9, end: 1.0).animate(anim),
                    child: child,
                  ),
                ),
                child: switch (skip) {
                  // A shade smaller where the time's space is tight (the TV
                  // pod has the least).
                  final s? => FittedBox(
                    key: ValueKey(s.label),
                    fit: BoxFit.scaleDown,
                    child: Semantics(
                      liveRegion: true,
                      child: HonuButton(
                        label: s.label,
                        icon: HonuIcons.next,
                        size: HonuButtonSize.small,
                        // Lit by focus (it takes it as it appears), like
                        // any button: not once focus moves on.
                        focusNode: s.node,
                        onPressed: s.onSkip,
                      ),
                    ),
                  ),
                  // One line: past an hour it only just fits a phone's pod.
                  null => FittedBox(
                    key: const ValueKey('time'),
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${formatTime(position)} / ${formatTime(duration)}',
                      style: HonuText.labelStyle.copyWith(
                        color: c.textOnPlastic,
                      ),
                    ),
                  ),
                },
              ),
            ),
          ),
          if (onVolume case final open?)
            PodButton(
              icon: HonuIcons.volume,
              semanticLabel: 'Volume',
              onPressed: open,
              selected: volumeOpen,
              focusNode: volumeFocusNode,
            ),
          if (onSettings case final open?)
            PodButton(
              icon: HonuIcons.settings,
              semanticLabel: 'Settings',
              onPressed: open,
              selected: menu != null && !volumeOpen,
              focusNode: settingsFocusNode,
            )
          else if (onVolume == null)
            // Balances the rewind and forward buttons: the time stays
            // centred.
            const SizedBox(width: 52),
        ],
      ),
    );
  }
}

/// 1:05:09 / 21:12 style time, as shown in the pod.
String formatTime(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// A seek bar out loud, each step 10 seconds.
SpokenSlider spokenSeek(
  Duration at,
  Duration length,
  ValueChanged<int> seconds,
) {
  String after(int s) {
    final to = at + Duration(seconds: s);
    return spokenTime(
      to < Duration.zero
          ? Duration.zero
          : to > length
          ? length
          : to,
    );
  }

  return (
    at: '${after(0)} of ${spokenTime(length)}',
    up: after(10),
    down: after(-10),
    more: () => seconds(10),
    less: () => seconds(-10),
  );
}

/// How long a film, episode or album is: "48 min", "1h", "2h 6m".
String shortLength(Duration d) {
  final h = d.inHours, m = d.inMinutes.remainder(60);
  return h == 0
      ? '$m min'
      : m == 0
      ? '${h}h'
      : '${h}h ${m}m';
}

/// The same out loud: "4 minutes 2 seconds".
String spokenTime(Duration d) {
  String of(int n, String unit) => '$n $unit${n == 1 ? '' : 's'}';
  final h = d.inHours, m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  return [
    if (h > 0) of(h, 'hour'),
    if (m > 0) of(m, 'minute'),
    if (s > 0 || d.inMinutes == 0) of(s, 'second'),
  ].join(' ');
}
