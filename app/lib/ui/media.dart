// Media tiles from the Figma "Media" section. Posters and wide tiles are
// printed objects: square corners. Focus = 3 px focus outline + lift shadow
// on the artwork; the caption below never changes.
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'blurhash.dart';
import 'focusable.dart';
import 'plastic.dart';
import 'theme.dart';
import 'tokens.dart';

/// Movie / show poster: 240 wide, 2:3 art.
class HonuPoster extends StatelessWidget {
  const HonuPoster({
    super.key,
    required this.title,
    required this.art,
    this.subtitle,
    this.onSelect,
    this.autofocus = false,
    this.width = 240,
    this.badge,
    this.under,
    this.focusNode,
    this.onFocusChange,
  });

  /// Under the title, in the subtitle's place (friends who watched it).
  final Widget? under;

  final FocusNode? focusNode;

  /// Set when the page scrolls itself to follow focus.
  final ValueChanged<bool>? onFocusChange;

  /// A small label on the art's top-right corner ("3 new").
  final String? badge;
  final String title;
  final String? subtitle;
  final Widget art;
  final VoidCallback? onSelect;
  final bool autofocus;
  final double width;

  @override
  Widget build(BuildContext context) => _Tile(
    width: width,
    artHeight: width * 1.5,
    title: title,
    subtitle: subtitle,
    art: art,
    onSelect: onSelect,
    autofocus: autofocus,
    badge: badge,
    under: under,
    centered: true,
    focusNode: focusNode,
    reveal: onFocusChange == null,
    onFocusChange: onFocusChange,
  );
}

/// A tile out loud: "Dark, season 2, episode 7, half watched".
String spokenTile(String title, {String? subtitle, double? progress}) => [
  title,
  if (subtitle != null && subtitle.isNotEmpty)
    subtitle.replaceAllMapped(
      RegExp(r'\bS(\d+)[ ·]*E(\d+)'),
      (m) => 'season ${m[1]}, episode ${m[2]}',
    ),
  if (progress != null && progress > 0)
    progress > 0.995
        ? 'watched'
        : (progress - 0.5).abs() < 0.06
        ? 'half watched'
        : '${(progress * 100).round()}% watched',
].join(', ');

/// Landscape tile (Continue Watching, episodes): 400 wide, 16:9 art and an
/// optional played-progress bar.
class HonuWideTile extends StatelessWidget {
  const HonuWideTile({
    super.key,
    required this.title,
    required this.art,
    this.subtitle,
    this.progress,
    this.onSelect,
    this.autofocus = false,
    this.width = 400,
    this.focusNode,
    this.selected,
    this.status,
  });

  final FocusNode? focusNode;

  /// While choosing from the tiles: whether this one is chosen.
  final bool? selected;

  /// Said after the subtitle, not shown ("downloaded").
  final String? status;

  final String title;
  final String? subtitle;
  final Widget art;

  /// 0..1 of the item already watched; null hides the bar.
  final double? progress;
  final VoidCallback? onSelect;
  final bool autofocus;
  final double width;

  @override
  Widget build(BuildContext context) => _Tile(
    width: width,
    artHeight: width * 9 / 16,
    title: title,
    subtitle: subtitle,
    art: art,
    progress: progress,
    onSelect: onSelect,
    autofocus: autofocus,
    focusNode: focusNode,
    selected: selected,
    status: status,
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.width,
    required this.artHeight,
    required this.title,
    required this.art,
    this.subtitle,
    this.progress,
    this.onSelect,
    this.autofocus = false,
    this.focusNode,
    this.reveal = true,
    this.onFocusChange,
    this.badge,
    this.under,
    this.centered = false,
    this.selected,
    this.status,
  });

  final bool? selected;
  final String? status;
  final FocusNode? focusNode;
  final bool reveal;
  final ValueChanged<bool>? onFocusChange;
  final String? badge;
  final Widget? under;

  /// Captions centred under the art (posters, as in Figma); wide tiles
  /// keep them on the left.
  final bool centered;
  final double width;
  final double artHeight;
  final String title;
  final String? subtitle;
  final Widget art;
  final double? progress;
  final VoidCallback? onSelect;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HonuFocusable(
      onSelect: onSelect,
      autofocus: autofocus,
      focusNode: focusNode,
      reveal: reveal,
      onFocusChange: onFocusChange,
      selected: selected,
      semanticLabel: spokenTile(
        title,
        subtitle: [?subtitle, ?status].join(', '),
        progress: progress,
      ),
      builder: (context, focused) => SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: centered
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          spacing: 12,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: width,
              height: artHeight,
              foregroundDecoration: BoxDecoration(
                border: focused
                    ? Border.all(color: c.focusFill, width: 3)
                    : null,
              ),
              decoration: BoxDecoration(
                boxShadow: focused ? HonuEffects.lift(c) : null,
              ),
              child: ClipRect(
                child: badge == null
                    ? art
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          art,
                          Positioned(
                            top: 10,
                            right: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: c.focusFill,
                                borderRadius: BorderRadius.circular(
                                  HonuRadius.pill,
                                ),
                              ),
                              child: Text(
                                HonuText.label(badge!),
                                style: HonuText.labelStyle.copyWith(
                                  color: c.focusOn,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            if (progress != null)
              Container(
                height: 3,
                color: c.track,
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: progress!.clamp(0, 1),
                  child: Container(color: c.accentSage),
                ),
              ),
            Text(
              title,
              textAlign: centered ? TextAlign.center : TextAlign.start,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: HonuText.tileTitle.copyWith(color: c.textPrimary),
            ),
            if (under case final under?)
              under
            else if (subtitle != null)
              Text(
                HonuText.label(subtitle!),
                textAlign: centered ? TextAlign.center : TextAlign.start,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: HonuText.labelStyle.copyWith(color: c.textTertiary),
              ),
          ],
        ),
      ),
    );
  }
}

/// An album as a CD (Figma "Soft · CDs and covers", A2): the bare cover,
/// and when focused the disc slides out to the right.
class HonuAlbum extends StatefulWidget {
  const HonuAlbum({
    super.key,
    required this.title,
    required this.art,
    this.subtitle,
    this.onSelect,
    this.width = 240,
    this.focusNode,
    this.onFocusChange,
    this.slideDisc = true,
    this.widen = true,
    this.discWait,
    this.discTint,
    this.blurHash,
  });

  final String title;
  final String? subtitle;
  final Widget art;
  final VoidCallback? onSelect;
  final double width;
  final FocusNode? focusNode;

  /// Set when the row scrolls itself to follow focus.
  final ValueChanged<bool>? onFocusChange;

  /// Off in tight grids (an artist's albums): no disc, no widening.
  final bool slideDisc;

  /// Widen for the disc, pushing the row along. Off where the gap already
  /// fits the disc (five across).
  final bool widen;

  /// True while the row is moving to bring this album into place: the disc
  /// waits for it, then slides out.
  final ValueListenable<bool>? discWait;

  /// The cover's colour, for the disc (a soft, muted tone of it). Asked
  /// only once the disc is drawn: it fetches and reads a tiny copy of the
  /// cover, which every album doing at once slowed the Music page.
  final Future<Color?> Function()? discTint;

  /// The cover's blur: its colour is the disc's until [discTint] answers.
  final String? blurHash;

  @override
  State<HonuAlbum> createState() => _HonuAlbumState();
}

class _HonuAlbumState extends State<HonuAlbum> {
  FocusNode? _own;

  /// The disc is drawn only while out or sliding back: tucked in, the cover
  /// hides it, and its blurs on every album made the Music page scroll
  /// choppily.
  bool _discDrawn = false;
  Future<Color?>? _tint;
  FocusNode get _node => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  /// Focused, or was when another page opened over this one: the disc stays
  /// out while the album is open, so coming back doesn't replay it.
  bool get _out {
    if (!widget.slideDisc) return false;
    final scope = _node.enclosingScope;
    return _node.hasFocus ||
        (scope != null && !scope.hasFocus && scope.focusedChild == _node);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final HonuAlbum(:title, :subtitle, :art, :onSelect, :width) = widget;
    final wait = _out && (widget.discWait?.value ?? false);
    return HonuFocusable(
      onSelect: onSelect,
      focusNode: _node,
      reveal: widget.onFocusChange == null,
      onFocusChange: widget.onFocusChange,
      semanticLabel: spokenTile(title, subtitle: subtitle),
      // The disc slides out to the right and the case widens to make room,
      // so the rest of the row eases along instead of being covered.
      builder: (context, focused) {
        // With the mouse, the disc slides out under the pointer.
        final out = widget.slideDisc && (pointerInUse.value ? focused : _out);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          width: out && widget.widen ? width * 1.4 : width,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: Column(
              spacing: 12,
              children: [
                SizedBox(
                  width: width,
                  height: width,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      AnimatedPositioned(
                        duration: Duration(milliseconds: wait ? 440 : 220),
                        curve: wait
                            ? const Interval(0.5, 1, curve: Curves.easeOutCubic)
                            : Curves.easeOutCubic,
                        left: out ? width * 0.32 : 4,
                        top: 4,
                        width: width - 8,
                        height: width - 8,
                        onEnd: () {
                          if (!out && _discDrawn && mounted) {
                            setState(() => _discDrawn = false);
                          }
                        },
                        // Its own layer: sliding only moves it.
                        child: (_discDrawn |= out)
                            ? RepaintBoundary(
                                child: HonuDisc(
                                  tint: _tint ??= widget.discTint?.call(),
                                  first: blurHashColour(widget.blurHash),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            boxShadow: focused ? HonuEffects.lift(c) : null,
                          ),
                          // Bare: the art leads (Figma "Soft · CDs and
                          // covers", A2).
                          // Its own layer: neighbours widening only move it.
                          child: RepaintBoundary(
                            child: PlasticCover(
                              focused: focused,
                              child: ClipRect(child: art),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: HonuText.tileTitle.copyWith(color: c.textPrimary),
                ),
                if (subtitle != null)
                  Text(
                    HonuText.label(subtitle),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: HonuText.labelStyle.copyWith(color: c.textTertiary),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The CD behind an album case, toned from its cover: tinted plastic
/// (Figma "Soft · CDs and covers", A).
class HonuDisc extends StatelessWidget {
  const HonuDisc({super.key, this.tint, this.first});
  final Future<Color?>? tint;

  /// Its colour until [tint] is known, then it fades to that.
  final Color? first;

  @override
  Widget build(BuildContext context) {
    final cream = context.colors.focusFill;
    return FutureBuilder<Color?>(
      future: tint,
      builder: (context, cover) => TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: _tone(cover.data ?? first)),
        duration: const Duration(milliseconds: 350),
        builder: (context, tone, _) =>
            CustomPaint(painter: _DiscPainter(tone!, cream)),
      ),
    );
  }

  /// The cover's colour, muted, light enough to show through the plastic
  /// on the dark page.
  static Color _tone(Color? cover) {
    final hsl = cover == null
        ? const HSLColor.fromAHSL(1, 0, 0, 0)
        : HSLColor.fromColor(cover);
    return hsl
        .withSaturation(
          cover == null || isGreyArt(cover) ? 0 : hsl.saturation.clamp(0, 0.4),
        )
        .withLightness(0.42)
        .toColor();
  }
}

class _DiscPainter extends CustomPainter {
  _DiscPainter(this.tone, this.cream);
  final Color tone;
  final Color cream;

  @override
  void paint(Canvas canvas, Size size) =>
      paintPlasticDisc(canvas, size, tone, cream);

  @override
  bool shouldRepaint(_DiscPainter old) =>
      old.tone != tone || old.cream != cream;
}
