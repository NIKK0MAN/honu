// The phone's building blocks (Figma "Visual — Mobile"): the same plastic
// as the TV and desktop, drawn at half a TV pod's size (phone pods are 342
// wide where the TV's are 660), with the phone's own type on top.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../features/downloads/download_parts.dart';

import 'package:flutter/semantics.dart';

import '../core/downloads.dart' show Download;
import '../core/jellyfin/jellyfin_client.dart';
import '../core/layout_mode.dart' show isTablet, phoneWindow, screenReaderOn;
import '../core/playback/music.dart';
import '../features/music/album_page.dart' show MusicEqualiser;
import '../ui/blurhash.dart';
import '../ui/focusable.dart';
import '../ui/icons.dart';
import '../ui/media.dart' show spokenTile;
import '../ui/plastic.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_mini_player.dart';
import 'phone_now_playing.dart' show openPhoneNowPlaying;

/// TV plastic at half size: [child] laid out at twice [size], scaled down,
/// so its ridges, shadows and blurs keep the TV's proportions.
class PhoneHalf extends StatelessWidget {
  const PhoneHalf({super.key, required this.size, required this.child});
  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: size,
    child: FittedBox(
      child: SizedBox.fromSize(size: size * 2, child: child),
    ),
  );
}

/// How something shows it's under the mouse or the keyboard in a computer's
/// narrow window: as the desktop's own.
enum PhoneLook {
  /// Nothing for the mouse, a ring for the keyboard (a line of text).
  plain,

  /// Its art is rimmed in cream ([PhoneArtRim]).
  art,

  /// A cream face behind it and its text dark: what's in it draws that,
  /// asking [OnFocusFill].
  face,
}

/// A computer's narrow window: Tab and the arrows reach [child], Return does
/// [onTap], and there or under the mouse it lights up as [look] says.
class PhoneKeys extends StatefulWidget {
  const PhoneKeys({
    super.key,
    required this.onTap,
    this.look = PhoneLook.plain,
    required this.child,
  });
  final VoidCallback? onTap;
  final PhoneLook look;
  final Widget child;

  @override
  State<PhoneKeys> createState() => _PhoneKeysState();
}

class _PhoneKeysState extends State<PhoneKeys> {
  bool _on = false, _over = false;

  /// One thing at a time, as the desktop: what's under the mouse, or once a
  /// key is pressed what the keyboard is on.
  bool get _lit => pointerInUse.value ? _over : _on;

  @override
  void initState() {
    super.initState();
    pointerInUse.addListener(_pointer);
  }

  @override
  void dispose() {
    pointerInUse.removeListener(_pointer);
    super.dispose();
  }

  void _pointer() {
    if (_on || _over) setState(() {});
  }

  @override
  Widget build(BuildContext context) => !phoneWindow || widget.onTap == null
      ? widget.child
      : FocusableActionDetector(
          includeFocusSemantics: false,
          onShowFocusHighlight: (on) => setState(() => _on = on),
          onShowHoverHighlight: (over) => setState(() => _over = over),
          onFocusChange: (on) {
            if (on) {
              Scrollable.ensureVisible(
                context,
                alignment: 0.5,
                duration: const Duration(milliseconds: 180),
              );
            }
          },
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => widget.onTap?.call(),
            ),
          },
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border:
                  _on && !pointerInUse.value && widget.look == PhoneLook.plain
                  ? Border.all(color: context.colors.focusFill, width: 2)
                  : null,
            ),
            child: _ArtLit(
              on: widget.look == PhoneLook.art && _lit,
              child: OnFocusFill(
                active:
                    OnFocusFill.of(context) ||
                    widget.look == PhoneLook.face && _lit,
                child: widget.child,
              ),
            ),
          ),
        );
}

class _ArtLit extends InheritedWidget {
  const _ArtLit({required this.on, required super.child});
  final bool on;

  @override
  bool updateShouldNotify(_ArtLit old) => old.on != on;
}

/// Art's cream rim, as the desktop's, while what it's in is lit.
class PhoneArtRim extends StatelessWidget {
  const PhoneArtRim({super.key, this.round = false, required this.child});
  final bool round;
  final Widget child;

  @override
  Widget build(BuildContext context) => !phoneWindow
      ? child
      : DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            shape: round ? BoxShape.circle : BoxShape.rectangle,
            border:
                context.dependOnInheritedWidgetOfExactType<_ArtLit>()?.on ??
                    false
                ? Border.all(color: context.colors.focusFill, width: 2)
                : null,
          ),
          child: child,
        );
}

/// A row's insides over its cream face while it's lit, the face [reach]
/// past each end as the desktop's rows have it.
class PhoneRowFace extends StatelessWidget {
  const PhoneRowFace({
    super.key,
    this.reach = 12,
    this.pressed = false,
    required this.builder,
  });
  final double reach;

  /// Lit by a finger too.
  final bool pressed;
  final Widget Function(BuildContext context, bool lit) builder;

  @override
  Widget build(BuildContext context) {
    final lit = pressed || OnFocusFill.of(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -reach,
          right: -reach,
          top: 4,
          bottom: 4,
          child: lit
              ? const PhoneFace(lit: true, child: SizedBox.expand())
              : const SizedBox.shrink(),
        ),
        OnFocusFill(active: lit, child: builder(context, lit)),
      ],
    );
  }
}

/// Something to tap, said out loud as one button: [label], in place of
/// what's drawn in it. What holding or swiping it does is in VoiceOver's
/// Actions ([onHold], [actions]).
class PhoneTap extends StatelessWidget {
  const PhoneTap({
    super.key,
    required this.label,
    required this.onTap,
    this.onHold,
    this.actions = const {},
    this.selected,
    this.look = PhoneLook.plain,
    required this.child,
  });
  final String label;
  final PhoneLook look;
  final VoidCallback? onTap, onHold;
  final Map<String, VoidCallback> actions;
  static const _more = 'More options';
  final bool? selected;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final more = {
      const CustomSemanticsAction(label: _more): ?onHold,
      for (final a in actions.entries)
        CustomSemanticsAction(label: a.key): a.value,
    };
    return Semantics(
      container: true,
      button: onTap != null,
      label: label,
      selected: selected,
      excludeSemantics: true,
      onTap: onTap,
      customSemanticsActions: more.isEmpty ? null : more,
      child: PhoneKeys(
        onTap: onTap,
        look: look,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          onLongPress: onHold,
          // A right-click: what holding does, or (a row that's held to be
          // dragged) its menu.
          onSecondaryTap: onHold ?? actions[_more],
          child: child,
        ),
      ),
    );
  }
}

/// Tapped by [onTap], and told while a finger's on it (a quick tap stays
/// lit long enough to be seen, as the TV and desktop's buttons).
class PhonePress extends StatefulWidget {
  const PhonePress({super.key, required this.onTap, required this.builder});
  final VoidCallback? onTap;
  final Widget Function(BuildContext context, bool down) builder;

  @override
  State<PhonePress> createState() => _PhonePressState();
}

class _PhonePressState extends State<PhonePress> {
  bool _down = false;
  Timer? _release;

  void _press(bool down) {
    _release?.cancel();
    if (down) {
      setState(() => _down = true);
    } else {
      _release = Timer(
        const Duration(milliseconds: 120),
        () => setState(() => _down = false),
      );
    }
  }

  @override
  void dispose() {
    _release?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    return PhoneKeys(
      onTap: widget.onTap,
      look: PhoneLook.face,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: on ? (_) => _press(true) : null,
        onTapUp: on ? (_) => _press(false) : null,
        onTapCancel: on ? () => _press(false) : null,
        child: Builder(
          builder: (context) =>
              widget.builder(context, _down || OnFocusFill.of(context)),
        ),
      ),
    );
  }
}

/// A film, episode, album or book out loud, [under] what's drawn under it.
String spokenItem(MediaItem i, [String? under]) => spokenTile(
  i.isEpisode ? i.title : i.name,
  subtitle: [
    if (i.isEpisode)
      'season ${i.parentIndexNumber ?? 'unknown'}, '
          'episode ${i.indexNumber ?? 'unknown'}',
    if (i.isAlbum || i.isTrack) ?i.artist,
    ?under,
  ].join(', '),
  progress: i.progress,
);

/// A song out loud: "Carefree, Kevin MacLeod, 3 minutes 25 seconds".
String spokenSong(MediaItem t, {bool playing = false, bool paused = false}) => [
  t.name,
  ?t.artist,
  spokenTime(t.runtime),
  if (playing) paused ? 'paused' : 'playing',
].join(', ');

/// A song's download beside its time: a ring while it comes, then the saved
/// mark.
class PhoneSaved extends StatelessWidget {
  const PhoneSaved(this.saved, {super.key, this.accent});
  final Download saved;
  final Color? accent;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 11,
    child: DownloadMark(
      progress: saved.done ? 1 : saved.progress ?? 0,
      color: OnFocusFill.of(context)
          ? context.colors.focusOn
          : accent ?? context.colors.accentSage,
    ),
  );
}

/// A song row's end: its length, then ⋯, which opens the menu holding the
/// row does (Figma "Works for everyone", 7). VoiceOver has that in Actions.
class PhoneSongEnd extends StatelessWidget {
  const PhoneSongEnd({
    super.key,
    required this.length,
    required this.color,
    required this.onMore,
  });
  final Duration length;
  final Color color;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: double.infinity,
    child: Stack(
      alignment: Alignment.centerRight,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(
              formatTime(length),
              style: HonuPhoneText.label.copyWith(color: color),
            ),
            Row(
              spacing: 3,
              children: [
                for (var i = 0; i < 3; i++)
                  Container(
                    width: 3.5,
                    height: 3.5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: OnFocusFill.of(context)
                          ? context.colors.focusOn
                          : context.colors.textSecondary,
                    ),
                  ),
              ],
            ),
          ],
        ),
        // A finger's width, over the length's end.
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: phoneControl,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onMore,
          ),
        ),
      ],
    ),
  );
}

/// A description: up to four lines; longer, three and "More" under them at
/// the left. A tap shows all of it, another folds it. VoiceOver reads all.
class PhoneLongText extends StatefulWidget {
  const PhoneLongText(this.text, {super.key, this.onToggle, this.lines = 4});
  final String text;

  /// Opened (true) or folded: its height is about to change.
  final ValueChanged<bool>? onToggle;

  /// How many show before it's opened.
  final int lines;

  @override
  State<PhoneLongText> createState() => _PhoneLongTextState();
}

class _PhoneLongTextState extends State<PhoneLongText> {
  bool _open = false;

  void _toggle() {
    setState(() => _open = !_open);
    widget.onToggle?.call(_open);
  }

  bool _long(double width, TextScaler scaler, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: widget.text, style: style),
      maxLines: widget.lines,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: width);
    final long = painter.didExceedMaxLines;
    painter.dispose();
    return long;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = DefaultTextStyle.of(context).style.merge(
      HonuPhoneText.body.copyWith(height: 1.45, color: c.textSecondary),
    );
    final scaler = MediaQuery.textScalerOf(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: phoneReadingWidth),
      child: LayoutBuilder(
        builder: (context, box) {
          final long = _long(box.maxWidth, scaler, style);
          return Semantics(
            label: widget.text,
            excludeSemantics: true,
            child: !long
                ? Text(widget.text, style: style)
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _toggle,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          widget.text,
                          style: style,
                          maxLines: _open ? null : widget.lines - 1,
                          overflow: _open ? null : TextOverflow.ellipsis,
                        ),
                        if (!_open)
                          // A tap just under the word counts too.
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              'More',
                              style: style.copyWith(
                                color: c.focusFill,
                                fontWeight: FontWeight.w500,
                                decoration: TextDecoration.underline,
                                decorationColor: c.focusFill,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
          );
        },
      ),
    );
  }
}

/// The round Back button, on phone pages with no art to spoil (Downloads,
/// Settings, a friend's page); everywhere else the swipe back is enough.
class PhoneBack extends StatelessWidget {
  const PhoneBack({super.key, this.onPressed});

  /// Null: the page before.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => PhoneIconButton(
    icon: HonuIcons.back,
    semanticLabel: 'Back',
    onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
  );
}

/// A soft plastic pill (or circle, when square) in Glass A's frosted base,
/// [child] on top at phone size. On plastic already (a sheet, the ☰ tray),
/// a faint face.
class PhonePlastic extends StatelessWidget {
  const PhonePlastic({
    super.key,
    required this.size,
    this.child,
    this.blur = true,
    this.base,
    this.pod = false,
  });

  /// A pod's own plastic, with its ridge (the tab bar).
  final bool pod;
  final Size size;
  final Widget? child;
  final bool blur;

  /// The plastic's colour; Glass A's frosted base if null.
  final Color? base;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      PhoneHalf(
        size: size,
        child: PlasticScope.on(context)
            ? PlasticFace(
                focused: false,
                radius: size.height,
                child: const SizedBox.expand(),
              )
            : (pod ? PlasticPill.new : PlasticPill.soft)(
                base: base ?? context.colors.surfaceFloat,
                blur: blur,
                child: const SizedBox.expand(),
              ),
      ),
      ?child,
    ],
  );
}

/// A full-width button (Figma M15): [lit] is the cream face (the one thing
/// to press), otherwise plastic.
class PhoneButton extends StatelessWidget {
  const PhoneButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.lit = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool lit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: PhonePress(
        onTap: onPressed,
        builder: (context, down) => Opacity(
          opacity: onPressed == null ? 0.5 : 1,
          child: LayoutBuilder(
            builder: (context, box) {
              final cream = lit || down;
              final text = Text(
                label,
                style: (lit ? HonuPhoneText.button : HonuPhoneText.body)
                    .copyWith(color: cream ? c.focusOn : c.textPrimary),
              );
              final size = Size(box.maxWidth, phoneControl);
              return cream
                  ? Stack(
                      alignment: Alignment.center,
                      children: [
                        PhoneHalf(
                          size: size,
                          child: PlasticFace(
                            focused: true,
                            radius: phoneControl,
                            child: const SizedBox.expand(),
                          ),
                        ),
                        text,
                      ],
                    )
                  : PhonePlastic(size: size, child: text);
            },
          ),
        ),
      ),
    );
  }
}

/// Page controls (Figma "Soft · Page controls"): back and search
/// buttons, the search bar and the tab bar are one height; a face in one
/// is 48/64 of it, as the TV's. Every button on the phone is
/// this tall: Apple's 44-point smallest comfortable tap.
const phoneControl = 44.0;
const phoneControlFace = phoneControl * 48 / 64;

/// The pod's long part, at [width] (the pod's own): the tab bar is this
/// tall, the same weight as a pod.
double phonePodPill(double width) => phonePodBase(width) * 104 / 660;

/// The phone's one spacing step: the side margins, a plain page's top
/// (under the clock), and the room between a page's last item and what
/// floats at the bottom (pod, mini player, tab bar, or the home bar).
const phoneGap = 24.0;

/// Under the clock, the room a page's Back button takes with its gaps: in a
/// computer's window (and for VoiceOver) it's always there.
double get phoneBackRoom =>
    phoneWindow || screenReaderOn ? 8 + phoneControl + 12 : 24;

/// Where the floating bottom (pod, tab bar) stands: on the home bar, or
/// 16 up on a phone without one.
double phoneFloor(BuildContext context) {
  final bottom = MediaQuery.paddingOf(context).bottom;
  return bottom > 0 ? bottom : 16;
}

/// An iPad, or a window on one with room for more than a phone's page. A
/// narrow window beside another app is laid out as a phone.
bool phoneWide(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  // (A phone turned sideways is as wide, but only the video player is.)
  return size.width >= 600 && (size.height >= 500 || isTablet);
}

/// The pods', mini player's and tab bar's width: [phoneGap] in from both
/// sides, and on an iPad short enough to reach across.
/// [page]: how wide the page is, if not all of [context]'s.
double phonePodWidth(BuildContext context, {double? page}) {
  final width = (page ?? MediaQuery.sizeOf(context).width) - 2 * phoneGap;
  return phoneWide(context) ? math.min(width, 560) : width;
}

/// The width a pod [width] wide gets its height (and its buttons' size)
/// from: a phone's own; an iPad's pods are longer for their height, so the
/// words between their buttons have room.
/// (Never more than that: a window's pod would shrink again on getting wide.)
double phonePodBase(double width) => isTablet && width > 345
    ? (width * 0.88).clamp(345, 432)
    : math.min(width, 432);

/// How far in from both sides that puts them.
double phonePodSide(BuildContext context) =>
    (MediaQuery.sizeOf(context).width - phonePodWidth(context)) / 2;

double phonePodHeight(BuildContext context, {double? page}) =>
    phonePodBase(phonePodWidth(context, page: page)) * 150 / 660;

/// How wide a cover is fetched: an iPad shows it bigger.
int get phoneArtPixels => isTablet ? 1800 : 1200;

/// A details page (a film, an album, an artist, a book) and its [art], laid
/// out by the window's shape, not the device: a wide one has the art big and
/// square down its left side and the page, a phone's, in the column beside
/// it; any other has the page alone, which draws the art at its top itself
/// ([topArt] tall).
class PhoneArtPage extends StatelessWidget {
  const PhoneArtPage({super.key, required this.art, required this.builder});
  final Widget art;
  final WidgetBuilder builder;

  /// The least room beside the art (a phone's page), or under it (the title,
  /// what it's about and the pod).
  static const _column = 420.0;

  /// How wide the art is on the left (0: it isn't there). Never in a
  /// computer's narrow window: any wider has the desktop's pages.
  static double side(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (phoneWindow) return 0;
    final left = math.min(size.height, size.width - _column);
    // (A window hardly wider than tall has no room for it to be big.)
    return phoneWide(context) && size.width > size.height && left >= 300
        ? left
        : 0;
  }

  /// [context] is in the column beside the art: how far in it starts.
  static double? beside(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BesideArt>()?.left;

  /// The art's height at the top of a tall iPad page, the clock over it:
  /// square where [under], the room it leaves, lets it.
  static double topArt(BuildContext context, {double under = _column}) {
    final size = MediaQuery.sizeOf(context);
    return math.min(size.width, size.height - under);
  }

  /// [child] laid out for the room right of [left] (0: all of it).
  static Widget column(BuildContext context, double left, Widget child) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        size: Size(media.size.width - left, media.size.height),
      ),
      child: BesideArt(left: left > 0 ? left : null, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = side(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (left > 0)
          SizedBox(
            width: left,
            child: Stack(
              fit: StackFit.expand,
              children: [art, const PhoneClockShade()],
            ),
          ),
        // Keyed: turning the iPad keeps the page's place.
        Expanded(
          key: const ValueKey('page'),
          child: column(context, left, Builder(builder: builder)),
        ),
      ],
    );
  }
}

/// The page's art is on its left, [left] wide: where its panels start.
class BesideArt extends InheritedWidget {
  const BesideArt({super.key, required this.left, required super.child});
  final double? left;

  @override
  bool updateShouldNotify(BesideArt old) => left != old.left;
}

/// Home's hero and a film's art, under the clock: less on a short screen (an
/// SE, a low window), so the title and story under it clear the pod.
double phoneArtHeight(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  if (!phoneWide(context)) {
    final room = size.height - MediaQuery.paddingOf(context).vertical - 320;
    return room.clamp(240, 420);
  }
  return math.min(size.width * 0.75, size.height * 0.52);
}

/// Posters, covers and cards in a row, [usual] wide or tall on a phone:
/// bigger on an iPad.
double phoneTile(BuildContext context, double usual) =>
    phoneWide(context) ? usual * 1.35 : usual;

/// The widest a paragraph runs on an iPad.
const phoneReadingWidth = 640.0;

/// How far in rows of settings (a name, its value far right) start on an
/// iPad, on top of a page's margins: they'd be too far apart to read across.
double phoneRowsSide(BuildContext context) => phoneWide(context)
    ? math.max(0, (MediaQuery.sizeOf(context).width - 680) / 2)
    : 0;

/// Room under a page's last item so it stops [phoneGap] above the page's
/// pod (an album, a film); [pod] false: above the home bar.
double phoneBottomRoom(BuildContext context, {bool pod = true}) => pod
    ? phoneFloor(context) + phonePodHeight(context) + phoneGap
    : MediaQuery.paddingOf(context).bottom + phoneGap;

/// The shell shows the mini player (or a watch party's pod) over the tab
/// bar: its sections leave room for both.
final phoneMiniShown = ValueNotifier(false);

/// The end of a section's scroll (Home, a library, Music): [phoneGap]
/// above the tab bar, or above the mini player beside it, folded.
// shortcut: assumes the bar is folded at a page's end; a page too short to
// scroll keeps it open, and its last row can sit under the mini player.
class PhoneShellRoom extends StatelessWidget {
  const PhoneShellRoom({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: phoneMiniShown,
    builder: (context, mini, _) => SizedBox(
      height:
          phoneFloor(context) +
          phonePodPill(phonePodWidth(context)) +
          (mini
              // The mini player beside the folded tab bar (a page scrolled
              // to its end has folded it), centred on it.
              ? (phonePodHeight(context) -
                        phonePodPill(phonePodWidth(context))) /
                    2
              : 0) +
          phoneGap,
    ),
  );
}

/// The page's colour, soft, behind the clock and battery: they stay readable
/// over a white picture. The last thing over the page in its [Stack], under
/// what floats on it.
class PhoneClockShade extends StatelessWidget {
  const PhoneClockShade({super.key, this.ground});

  /// The page's own colour (null: the ground).
  final Color? ground;

  @override
  Widget build(BuildContext context) {
    final ground = this.ground ?? context.colors.ground;
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: MediaQuery.paddingOf(context).top + 36,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                ground.withValues(alpha: 0.75),
                ground.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A second line of a title under a poster or cover (13 pt): what a row of
/// them keeps room for.
const phoneTitleLine = 19.0;

/// How much bigger than usual the phone's text is set (never less than 1).
double _textScale(BuildContext context) =>
    math.max(1, MediaQuery.textScalerOf(context).scale(14) / 14);

/// The height [usual] of text takes at the phone's text size: a row or tile
/// with a fixed height leaves this much, so larger text isn't cut off.
double textRoom(BuildContext context, double usual) =>
    usual * _textScale(context);

/// Posters and covers across a page: three, or two once the text is so
/// large that a word wouldn't fit under one. As many as fit on an iPad.
int phoneAcross(BuildContext context) {
  final large = _textScale(context) > 1.5;
  if (!phoneWide(context)) return large ? 2 : 3;
  return (MediaQuery.sizeOf(context).width - 2 * phoneGap) ~/
      (large ? 230 : 170);
}

/// Text in plastic of a fixed height (page tops, tabs, pods) grows with the
/// phone's text size only as far as fits: 1.3 times.
class PhoneFixedText extends StatelessWidget {
  const PhoneFixedText({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child);
}

/// A round soft plastic icon button (back, search), [phoneControl] across;
/// in a [PhoneButtonGroup], its icon alone.
class PhoneIconButton extends StatelessWidget {
  const PhoneIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.size = phoneControl,
  });
  final HonuIcons icon;
  final String semanticLabel;
  final VoidCallback onPressed;
  final double size;

  /// The art's colour, as the page's pod takes it; Glass A if null.

  @override
  Widget build(BuildContext context) => HonuFocusable(
    semanticLabel: semanticLabel,
    onSelect: onPressed,
    builder: (context, lit) {
      // Under a finger: the cream dome, as a pod's button.
      final glyph = Stack(
        alignment: Alignment.center,
        children: [
          if (lit)
            PhoneHalf(
              size: Size.square(size),
              child: const PlasticFace(focused: true, child: SizedBox.expand()),
            ),
          HonuIcon(
            icon,
            size: size < phoneControl ? 16 : 20,
            color: lit ? context.colors.focusOn : context.colors.textPrimary,
          ),
        ],
      );
      // The whole square takes the tap, not just the icon.
      return ColoredBox(
        color: const Color(0x00000000),
        child: context.getInheritedWidgetOfExactType<_InGroup>() != null
            ? SizedBox.square(dimension: size, child: glyph)
            : PhonePlastic(size: Size.square(size), child: glyph),
      );
    },
  );
}

/// [PhoneIconButton]s sharing one plastic pill (Sort, Explore, search).
class PhoneButtonGroup extends StatelessWidget {
  const PhoneButtonGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PhonePlastic(
    size: Size(children.length * phoneControl, phoneControl),
    child: _InGroup(
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );
}

class _InGroup extends InheritedWidget {
  const _InGroup({required super.child});

  @override
  bool updateShouldNotify(_InGroup old) => false;
}

/// A small capital label over a field (SERVER, USERNAME).
class PhoneLabel extends StatelessWidget {
  const PhoneLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 6),
    child: Text(
      HonuText.label(text),
      style: HonuPhoneText.label.copyWith(color: context.colors.textSecondary),
    ),
  );
}

/// A text field on soft plastic (in a sheet, a faint face): the phone's own
/// keyboard types into it.
class PhoneField extends StatelessWidget {
  const PhoneField({
    super.key,
    required this.controller,
    required this.semanticLabel,
    this.focusNode,
    this.obscure = false,
    this.error = false,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.trailing,
  });

  final TextEditingController controller;
  final String semanticLabel;
  final FocusNode? focusNode;
  final bool obscure;
  final bool error;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return PhoneFixedText(
      child: LayoutBuilder(
        builder: (context, box) => Container(
          foregroundDecoration: error
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: c.error, width: 1.5),
                )
              : null,
          child: PhonePlastic(
            size: Size(box.maxWidth, 48),
            blur: false,
            child: SizedBox(
              height: 48,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      // Its name once the hint is gone, too.
                      child: ListenableBuilder(
                        listenable: controller,
                        builder: (context, field) => Semantics(
                          label: controller.text.isEmpty ? null : semanticLabel,
                          child: field,
                        ),
                        child: TextField(
                          controller: controller,
                          focusNode: focusNode,
                          autofocus: autofocus,
                          obscureText: obscure,
                          autocorrect: false,
                          enableSuggestions: !obscure,
                          keyboardType: keyboardType,
                          keyboardAppearance: Brightness.dark,
                          textInputAction: textInputAction,
                          autofillHints: autofillHints,
                          onChanged: onChanged,
                          onSubmitted: onSubmitted,
                          cursorColor: c.accentSage,
                          style: HonuPhoneText.body.copyWith(
                            color: c.textPrimary,
                          ),
                          decoration: InputDecoration.collapsed(
                            hintText: semanticLabel,
                            hintStyle: HonuPhoneText.body.copyWith(
                              color: c.textOnPlastic,
                            ),
                          ),
                        ),
                      ),
                    ),
                    ?trailing,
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

/// A resting plastic face behind [child] (the tab you're on), at half the
/// TV's size; [lit] is the cream face.
class PhoneFace extends StatelessWidget {
  const PhoneFace({
    super.key,
    required this.child,
    this.lit = false,
    this.chosen = false,
  });
  final Widget child;
  final bool lit;

  /// The tab you're on: rimmed in cream.
  final bool chosen;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, box) => PhoneHalf(
            size: box.biggest,
            child: PlasticFace(
              focused: lit,
              chosen: chosen,
              radius: box.maxHeight,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
      child,
    ],
  );
}

/// A tab's icon or name, on a cream face of [size] while it's lit.
class PhoneTabFace extends StatelessWidget {
  const PhoneTabFace({super.key, required this.size, required this.builder});
  final Size size;
  final Widget Function(bool lit) builder;

  @override
  Widget build(BuildContext context) {
    final lit = OnFocusFill.of(context);
    return Stack(
      alignment: Alignment.center,
      children: [
        if (lit) PhoneFace(lit: true, child: SizedBox.fromSize(size: size)),
        builder(lit),
      ],
    );
  }
}

/// A plastic chip (Figma M02 "Sort · Recently added", M17 genres): 36
/// tall, rimmed in cream when [lit] (chosen), cream under a finger.
class PhoneChip extends StatelessWidget {
  const PhoneChip({
    super.key,
    required this.label,
    required this.onPressed,
    this.lit = false,
    this.icon,
    this.control = false,
    this.flat = false,
  });
  final String label;
  final VoidCallback onPressed;

  /// A face drawn without its shadows: for a sheet of many
  /// (a library's genres), where each chip's blurs made it slow to open.
  final bool flat;
  final bool lit;
  final HonuIcons? icon;

  /// A page control (Sort, Figma "Soft · Page controls"): as tall as the
  /// back button, the tab pills' plastic.
  final bool control;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget content(Color color) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (icon != null) HonuIcon(icon!, size: 16, color: color),
          // A long genre ("Fiction / Fantasy / Epic, …") ends in an
          // ellipsis at the row's width instead of running off it.
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: HonuPhoneText.meta.copyWith(
                fontFamily: HonuPhoneText.body.fontFamily,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
    return PhoneFixedText(
      child: Semantics(
        // Its own stop for VoiceOver, not part of what it sits in.
        container: true,
        button: true,
        selected: lit,
        child: PhonePress(
          onTap: onPressed,
          builder: (context, down) {
            final inside = Center(
              widthFactor: 1,
              child: content(down ? c.focusOn : c.textPrimary),
            );
            final face = PhoneFace(lit: down, chosen: !down, child: inside);
            return control
                ? SizedBox(
                    height: phoneControl,
                    // The tab pills' plastic (the desktop's Explore and Sort
                    // match its tabs); a face in it only when lit.
                    child: _PlasticBehind(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: (phoneControl - phoneControlFace) / 2,
                        ),
                        child: SizedBox(
                          height: phoneControlFace,
                          child: lit || down ? face : inside,
                        ),
                      ),
                    ),
                  )
                : SizedBox(
                    height: phoneControl,
                    child: lit || down
                        ? face
                        : flat
                        ? DecoratedBox(
                            decoration: const ShapeDecoration(
                              shape: StadiumBorder(),
                              // A resting face's sheen.
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0x1FFFFFFF), Color(0x0FFFFFFF)],
                              ),
                            ),
                            child: inside,
                          )
                        : _PlasticBehind(child: inside),
                  );
          },
        ),
      ),
    );
  }
}

/// Glass A plastic sized to [child] (chips, whose width comes from text).
class _PlasticBehind extends StatelessWidget {
  const _PlasticBehind({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, box) =>
              PhonePlastic(size: box.biggest, blur: false),
        ),
      ),
      child,
    ],
  );
}

/// An item's art, or a quiet block while there's none (Figma tiles).
class PhoneArt extends StatelessWidget {
  const PhoneArt({
    super.key,
    required this.jellyfin,
    required this.item,
    required this.image,
    required this.width,
  });
  final Jellyfin jellyfin;
  final MediaItem item;
  final (String, String, String)? image;

  /// Laid-out width; decoded at 3× for sharp phone screens.
  final double width;

  /// In steps: a window being resized would ask for a new size each pixel.
  int get _pixels => (width / 40).ceil() * 120;

  @override
  // Square corners, as the live build's art.
  Widget build(BuildContext context) => PhoneArtRim(
    child: ClipRect(
      child: image == null
          ? ColoredBox(color: context.colors.surfaceGlass)
          : HonuImage(
              url: jellyfin.imageUrl(image!, maxWidth: _pixels),
              headers: jellyfin.headers,
              width: _pixels,
              blurHash: item.blurHash(image),
            ),
    ),
  );
}

/// A row heading (Figma "Continue watching").
class PhoneHeading extends StatelessWidget {
  const PhoneHeading(this.text, {super.key, this.onTap, this.top = 28});
  final String text;

  /// Room over it (less for the first thing on a page).
  final double top;

  /// Tappable (a chevron after it): goes where the row comes from.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = HonuPhoneText.title.copyWith(
      fontSize: 19,
      color: c.textPrimary,
    );
    final heading = Padding(
      padding: EdgeInsets.fromLTRB(24, top, 24, 12),
      child: onTap == null
          ? Text(text, style: style)
          : Row(
              spacing: 6,
              children: [
                Flexible(child: Text(text, style: style)),
                HonuIcon(HonuIcons.chev, size: 16, color: c.textTertiary),
              ],
            ),
    );
    // One of its own out loud, and VoiceOver can go from heading to heading.
    return Semantics(
      container: true,
      header: true,
      button: onTap != null,
      child: onTap == null
          ? heading
          : PhoneKeys(
              onTap: onTap,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: heading,
              ),
            ),
    );
  }
}

/// The TV's pod (a play circle joined to a pill), fitted to [width]: the
/// same plastic, tint and buttons, about half the TV's size.
class PhonePod extends StatelessWidget {
  const PhonePod({
    super.key,
    required this.width,
    required this.pod,
    this.nest = false,
    this.fullWidth,
  });
  final double width;
  final HonuPod pod;

  /// The width its height is figured from, when narrower than that (the
  /// mini player beside the folded tab bar): as tall, its pill shorter.
  final double? fullWidth;

  /// A page's own pod: with music playing, the mini player's disc sits on
  /// it (as on the desktop, Figma "A3 · Perch between"), flying here from
  /// the mini player and back.
  final bool nest;

  @override
  Widget build(BuildContext context) {
    // A page behind another keeps its old size as the window grows, and can
    // leave this no room at all.
    if (width <= 0) return const SizedBox.shrink();
    // A nesting pod is this much taller, empty above the pill (taps go
    // through it), so the perched disc's tap zone fits inside its box:
    // taps outside a widget's box never reach it.
    final room = nest ? _discRoom : 0.0;
    final scale = phonePodBase(fullWidth ?? width) / 660;
    return SizedBox(
      width: width,
      height: scale * (150 + room),
      child: PhoneFixedText(
        child: FittedBox(
          child: SizedBox(
            width: width / scale,
            height: 150 + room,
            child: nest
                ? ValueListenableBuilder(
                    valueListenable: phoneMiniMusic,
                    builder: (context, music, _) => music == null
                        ? Padding(
                            padding: EdgeInsets.only(top: room),
                            child: pod,
                          )
                        : ListenableBuilder(
                            listenable: music,
                            builder: (context, _) => _perched(context, music),
                          ),
                  )
                : pod,
          ),
        ),
      ),
    );
  }

  /// Room above a nesting pod's pill, and how far the disc's tap zone
  /// reaches past the disc: up, and to each side (pod units, ~0.52 pt).
  /// Hardly up: a description's "More" or a song's ⋯ can be just above.
  static const _discRoom = 60.0, _discUp = 6.0, _discSide = 28.0;

  Widget _perched(BuildContext context, MusicPlayer music) {
    final shown = music.current != null;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          top: _discRoom,
          child: HonuPod(
            circle: pod.circle,
            content: pod.content,
            menu: pod.menu,
            menuHeight: pod.menuHeight,
            onDismiss: pod.onDismiss,
            tint: pod.tint,
            nest: pod.nest,
            nestCount: pod.nestCount,
            nestChanges: pod.nestChanges,
            disc: shown,
          ),
        ),
        // On the perch: near the pod's right end, however long the pod, a
        // third of it over the pill's top edge (the desktop's nested disc).
        if (shown)
          Positioned(
            right: 660 - podPerchX - podPerchSize / 2 - _discSide,
            top: _discRoom + 13.667 - podPerchSize / 2 - _discUp,
            width: podPerchSize + 2 * _discSide,
            height: podPerchSize + _discUp,
            // A bigger tap zone, beside it (not over the pill's buttons
            // below, or what's just above).
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: () => openPhoneNowPlaying(context, music),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox.square(
                  dimension: podPerchSize,
                  child: PhoneMiniDisc(music: music, nested: true),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Search: a soft plastic bar with the search icon and "Search". Closed,
/// it's the round search button, or a pill shared with [tools] (Sort,
/// Explore) to its left; [open] grows it into the bar from its right end, over
/// [behind] (a page's title), both fading away.
class PhoneSearchBar extends StatefulWidget {
  const PhoneSearchBar({
    super.key,
    required this.controller,
    required this.open,
    required this.onOpen,
    required this.onClose,
    this.onChanged,
    this.onSubmitted,
    this.behind,
    this.closable = true,
    this.autofocus = true,
    this.leading = 14,
    this.gap = 10,
    this.tools = const [],
  });

  /// [PhoneIconButton]s in the same pill while it's closed.
  final List<Widget> tools;

  /// Open: the icon this far into the bar's face, the words [gap] after it
  /// (the ☰ menu lines them up with its rows).
  final double leading, gap;

  /// Its ✕ (off where something else closes it, the ☰ menu).
  final bool closable;

  /// Open from the start, the keyboard comes up.
  final bool autofocus;

  final TextEditingController controller;
  final bool open;

  /// The end the button sits at, closed (the bar grows from there).
  final VoidCallback onOpen;
  final VoidCallback onClose;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? behind;

  /// Open or closed: it only grows sideways.
  static const height = phoneControl;

  @override
  State<PhoneSearchBar> createState() => _PhoneSearchBarState();
}

class _PhoneSearchBarState extends State<PhoneSearchBar>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: widget.open ? 1 : 0,
  );
  late final _t = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  final _focus = FocusNode();
  bool _pressed = false; // closed, under a finger

  @override
  void initState() {
    super.initState();
    if (widget.open && widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => mounted ? _focus.requestFocus() : null,
      );
    }
  }

  @override
  void didUpdateWidget(PhoneSearchBar old) {
    super.didUpdateWidget(old);
    if (widget.open == old.open) return;
    if (widget.open) {
      // The keyboard comes up as the bar grows.
      _c.forward();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.open) _focus.requestFocus();
      });
    } else {
      _focus.unfocus();
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _t.dispose();
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return PhoneFixedText(
      child: LayoutBuilder(
        builder: (context, box) => AnimatedBuilder(
          animation: _t,
          builder: (context, _) {
            final t = _t.value;
            final tools = widget.tools.length * phoneControl;
            final w = lerpDouble(tools + phoneControl, box.maxWidth, t)!;
            const h = phoneControl;
            const inset = (phoneControl - phoneControlFace) / 2;
            final typing = widget.open || t > 0.6;
            final lit = _pressed && !widget.open && t == 0;
            final shown = ((t - 0.6) / 0.4).clamp(0.0, 1.0);
            final bar = SizedBox(
              width: w,
              height: h,
              child: Stack(
                children: [
                  PhonePlastic(size: Size(w, h)),
                  // Always in the list: coming and going would rebuild the
                  // button after it, losing the tap.
                  Positioned(
                    right: 0,
                    child: lit
                        ? const PhoneHalf(
                            size: Size.square(h),
                            child: PlasticFace(
                              focused: true,
                              child: SizedBox.expand(),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  // Past the tools while they show.
                  Positioned.fill(
                    left: tools * (1 - t),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (_) => setState(() => _pressed = true),
                      onTapUp: (_) => setState(() => _pressed = false),
                      onTapCancel: () => setState(() => _pressed = false),
                      onTap: widget.open ? null : widget.onOpen,
                      child: Semantics(
                        button: !widget.open,
                        label: widget.open ? null : 'Search',
                        child: Padding(
                          padding: const EdgeInsets.all(inset),
                          child: ClipRect(
                            // Laid out as wide as when open, the bar growing
                            // to show it.
                            child: OverflowBox(
                              alignment: Alignment.centerLeft,
                              minWidth: box.maxWidth - 2 * inset,
                              maxWidth: box.maxWidth - 2 * inset,
                              child: Row(
                                children: [
                                  // Centred in the button; then [leading].
                                  SizedBox(
                                    width: lerpDouble(
                                      (phoneControlFace - 20) / 2,
                                      widget.leading,
                                      t,
                                    ),
                                  ),
                                  HonuIcon(
                                    HonuIcons.search,
                                    size: 20,
                                    color: Color.lerp(
                                      lit ? c.focusOn : c.textPrimary,
                                      c.textSecondary,
                                      t,
                                    ),
                                  ),
                                  if (typing) ...[
                                    SizedBox(width: widget.gap),
                                    Expanded(
                                      child: Opacity(
                                        opacity: shown,
                                        child: TextField(
                                          controller: widget.controller,
                                          focusNode: _focus,
                                          autocorrect: false,
                                          keyboardAppearance: Brightness.dark,
                                          textInputAction:
                                              TextInputAction.search,
                                          onChanged: widget.onChanged,
                                          onSubmitted: widget.onSubmitted,
                                          cursorColor: c.accentSage,
                                          style: HonuPhoneText.button.copyWith(
                                            color: c.textPrimary,
                                          ),
                                          decoration: InputDecoration.collapsed(
                                            hintText: 'Search',
                                            hintStyle: HonuPhoneText.button
                                                .copyWith(
                                                  color: c.textOnPlastic,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Close: back to the button (a plus, turned).
                                    if (widget.closable)
                                      Semantics(
                                        button: true,
                                        label: 'Close search',
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: widget.onClose,
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                            ),
                                            // As tall as the bar, for a finger.
                                            child: Center(
                                              widthFactor: 1,
                                              child: Opacity(
                                                opacity: shown,
                                                child: Transform.rotate(
                                                  angle: 0.785398,
                                                  child: HonuIcon(
                                                    HonuIcons.plus,
                                                    size: 20,
                                                    color: c.textSecondary,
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
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (t < 1 && tools > 0)
                    IgnorePointer(
                      ignoring: widget.open,
                      child: ExcludeSemantics(
                        excluding: widget.open,
                        child: Opacity(
                          opacity: (1 - t * 2.5).clamp(0.0, 1.0),
                          child: _InGroup(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: widget.tools,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
            // As wide as the row: the button sits at its right end.
            return SizedBox(
              width: box.maxWidth,
              height: PhoneSearchBar.height,
              child: Stack(
                alignment: Alignment.centerRight,
                children: [
                  if (widget.behind case final behind? when t < 1)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: 1 - t,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: behind,
                          ),
                        ),
                      ),
                    ),
                  bar,
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A poster with its title and one line under it.
class PhonePoster extends StatelessWidget {
  const PhonePoster({
    super.key,
    required this.jellyfin,
    required this.item,
    this.under,
    this.width = 110,
  });
  final double width;
  final Jellyfin jellyfin;
  final MediaItem item;
  final String? under;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      width: width,
      child: Column(
        spacing: 2,
        children: [
          SizedBox(
            width: width,
            height: width * 1.5,
            child: PhoneArt(
              jellyfin: jellyfin,
              item: item,
              image: item.poster,
              width: width,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: HonuPhoneText.body.copyWith(
              fontSize: 13,
              color: c.textPrimary,
            ),
          ),
          if (under != null)
            Text(
              under!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: HonuPhoneText.label.copyWith(
                letterSpacing: 0,
                color: c.textTertiary,
              ),
            ),
        ],
      ),
    );
  }
}

/// Honu's loading mark: the green equaliser, beating while [moving].
class PhoneLoading extends StatelessWidget {
  const PhoneLoading({
    super.key,
    this.size = 44,
    this.moving = true,
    this.color,
  });
  final double size;
  final bool moving;

  /// Sage unless given (an album's own colour).
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: SizedBox.square(
      dimension: size,
      child: MusicEqualiser(
        moving: moving,
        color: color ?? context.colors.accentSage,
      ),
    ),
  );
}

/// Pull down to refresh, with the equaliser in place of the spinner:
/// still while pulling, beating once let go until [onRefresh] is done.
class PhoneRefresh extends StatefulWidget {
  const PhoneRefresh({super.key, required this.onRefresh, required this.child});
  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  State<PhoneRefresh> createState() => _PhoneRefreshState();
}

class _PhoneRefreshState extends State<PhoneRefresh> {
  RefreshIndicatorStatus? _status;

  @override
  Widget build(BuildContext context) {
    final s = _status;
    final shown =
        s != null &&
        s != RefreshIndicatorStatus.done &&
        s != RefreshIndicatorStatus.canceled;
    return Stack(
      children: [
        RefreshIndicator.noSpinner(
          onRefresh: widget.onRefresh,
          onStatusChange: (s) => setState(() => _status = s),
          child: widget.child,
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + 8,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: shown ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: Center(
                child: PhoneLoading(
                  // Hidden, it rests: beating unseen redraws the screen
                  // on every frame.
                  moving: shown && s != RefreshIndicatorStatus.drag,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A reorderable list where holding a row lifts it: dragged, it moves;
/// let go without moving, it was a hold ([onHold], the song's menu).
class HoldOrDrag extends StatefulWidget {
  const HoldOrDrag({super.key, required this.onHold, required this.builder});
  final void Function(int index) onHold;

  /// The list, given its onReorderStart and onReorderEnd.
  final Widget Function(
    void Function(int index) onStart,
    void Function(int index) onEnd,
  )
  builder;

  @override
  State<HoldOrDrag> createState() => _HoldOrDragState();
}

class _HoldOrDragState extends State<HoldOrDrag> {
  Offset? _down;
  bool _moved = false;
  int? _lifted;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      _down = e.position;
      _moved = false;
    },
    onPointerMove: (e) {
      if (_down case final d? when (e.position - d).distance > 8) {
        _moved = true;
      }
    },
    child: widget.builder((i) => _lifted = i, (_) {
      final i = _lifted;
      _lifted = null;
      if (i != null && !_moved) widget.onHold(i);
    }),
  );
}
