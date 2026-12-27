// A song's row, and the equaliser that shows it playing.
part of 'album_page.dart';

/// A song: number (or the equaliser while playing), name, length.
class TrackRow extends StatelessWidget {
  const TrackRow({
    super.key,
    required this.focusNode,
    required this.number,
    required this.title,
    required this.length,
    required this.playing,
    required this.paused,
    required this.onSelect,
    required this.onMenu,
    this.cover,
    this.subtitle,
    this.showArt = false,
    this.numbered = false,
    this.accent,
    this.songId,
  });

  /// Whose download shows beside the time, as on the phone.
  final String? songId;

  /// A row's height with its second line.
  static const tallHeight = _tallRow;

  /// An artist's top songs: the number beside square art.
  final bool numbered;

  /// The equaliser's colour (the playing song's art).
  final Color? accent;
  final FocusNode focusNode;
  final Widget? cover;
  final bool showArt;
  final String? subtitle;
  final int number;
  final String title;
  final Duration length;
  final bool playing;
  final bool paused;
  final VoidCallback onSelect;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Actions(
      actions: {
        MenuIntent: CallbackAction<MenuIntent>(onInvoke: (_) => onMenu()),
      },
      child: HonuFocusable(
        focusNode: focusNode,
        onSelect: onSelect,
        semanticLabel: [
          title,
          if (subtitle?.isNotEmpty ?? false) subtitle!,
          spokenTime(length),
          if (playing) paused ? 'paused' : 'playing',
          if (canDownload && (downloads.of(songId ?? '')?.done ?? false))
            'downloaded',
        ].join(', '),
        builder: (context, focused) {
          final ink = focused ? c.focusOn : c.textPrimary;
          final dim = focused ? c.focusOn : c.textTertiary;
          final overArt = showArt && !numbered;
          final bars = MusicEqualiser(
            moving: !paused,
            // On the art's dark scrim: the song's colour even when focused.
            color: focused && !overArt ? c.focusOn : accent ?? c.accentSage,
          );
          return CustomPaint(
            painter: focused
                ? PlasticFace.painter(context, radius: HonuRadius.pill)
                : null,
            child: Container(
              height: subtitle == null ? _rowHeight : _tallRow,
              padding: const EdgeInsets.symmetric(horizontal: 16),

              child: DecoratedBox(
                position: DecorationPosition.foreground,
                // From the text's margin to its margin, not the fill's.
                decoration: BoxDecoration(
                  border: focused
                      ? null
                      : Border(bottom: BorderSide(color: c.borderHairline)),
                ),
                child: Row(
                  spacing: 18,
                  children: [
                    // Art alone (a playlist, the queue): the equaliser sits on
                    // it, and the art takes the number's place.
                    if (!overArt)
                      SizedBox(
                        width: 30,
                        child: playing
                            ? bars
                            : Text(
                                number.toString().padLeft(2, '0'),
                                style: HonuText.labelStyle.copyWith(color: dim),
                              ),
                      ),
                    // Square, as on the phone.
                    if (showArt || numbered)
                      ClipRect(
                        child: SizedBox.square(
                          dimension: 48,
                          child: ColoredBox(
                            color: c.surfaceGlass,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ?cover,
                                if (overArt && playing)
                                  ColoredBox(
                                    color: const Color(0x8C000000),
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: bars,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: HonuText.bodyMedium.copyWith(
                              color: playing && !focused ? c.textPrimary : ink,
                              fontWeight: playing ? FontWeight.w600 : null,
                            ),
                          ),
                          if (subtitle != null && subtitle!.isNotEmpty)
                            Text(
                              HonuText.label(subtitle!),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: HonuText.labelStyle.copyWith(color: dim),
                            ),
                        ],
                      ),
                    ),
                    if (canDownload && songId != null)
                      SavedMark(
                        songId!,
                        size: 16,
                        color: focused ? c.focusOn : accent ?? c.accentSage,
                      ),
                    Text(
                      formatTime(length),
                      style: HonuText.labelStyle.copyWith(color: dim),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The "playing" mark on a song: a ring of short bars that pulse like a
/// level meter (round, to match the pod's circle); still while paused.
class MusicEqualiser extends StatefulWidget {
  const MusicEqualiser({
    super.key,
    required this.moving,
    required this.color,
    this.fps = 30,
  });
  final bool moving;

  /// How often it's redrawn a second (null: on every frame). A small one,
  /// there as long as the song plays, moves half a point a step at 30.
  final double? fps;
  final Color color;

  @override
  State<MusicEqualiser> createState() => _MusicEqualiserState();
}

class _MusicEqualiserState extends State<MusicEqualiser>
    with PacedTickerProvider {
  @override
  double? get fps => widget.fps;

  late final _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(MusicEqualiser old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() => widget.moving ? _beat.repeat() : _beat.stop();

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(30, 30),
    painter: _EqualiserPainter(_beat, widget.color),
  );
}

class _EqualiserPainter extends CustomPainter {
  _EqualiserPainter(this.beat, this.color) : super(repaint: beat);
  final Animation<double> beat;
  final Color color;

  static const _bars = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final inner = size.shortestSide * 0.22;
    final reach = size.shortestSide / 2 - inner - 1;
    final paint = Paint()
      ..color = color
      ..strokeWidth =
          2.2 *
          size.shortestSide /
          30 // thicker when bigger
      ..strokeCap = StrokeCap.round;
    final t = beat.value * 2 * math.pi;
    for (var i = 0; i < _bars; i++) {
      // Each bar beats at its own whole-number speed, so the loop is seamless.
      final level =
          0.3 + 0.7 * (0.5 + 0.5 * math.sin(t * (2 + i % 3) + i * 1.7));
      final a = i * 2 * math.pi / _bars - math.pi / 2;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        centre + dir * inner,
        centre + dir * (inner + reach * level),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_EqualiserPainter old) => old.color != color;
}
