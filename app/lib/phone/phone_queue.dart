// Now Playing's tray: the queue, lyrics and subtitles.
part of 'phone_now_playing.dart';

/// The tray's contents: the tabs, then the queue or the lyrics.
class _Tray extends StatelessWidget {
  const _Tray({
    required this.music,
    required this.accent,
    required this.tab,
    required this.onTab,
    required this.lyrics,
    required this.position,
    required this.playingOn,
    required this.onPlayingOn,
  });
  final MusicPlayer music;
  final PlayingOnPage? playingOn;
  final ValueChanged<PlayingOnPage?> onPlayingOn;
  final Color accent;
  final _Tab tab;
  final ValueChanged<_Tab> onTab;
  final List<({Duration? at, String text})> lyrics;
  final Duration position;

  @override
  Widget build(BuildContext context) {
    // This phone's music, even when the page shows another device's.
    final here = HonuServices.maybeOf(context)?.music;
    // Playing on and the jam take the queue's place in the tray. All of it
    // sits on the tray's plastic.
    return PlasticScope(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: playingOn != null && here != null
            ? PhonePlayingOn(
                key: const ValueKey('playing on'),
                music: here,
                page: playingOn!,
                onPage: onPlayingOn,
                onClose: () => onPlayingOn(null),
              )
            : music is RemoteFilm
            ? _Subtitles(
                key: ValueKey(music.current?.id),
                film: music as RemoteFilm,
              )
            : Column(
                key: const ValueKey('queue'),
                children: [
                  // As far in from the tray's top as the tray is from the
                  // screen's sides.
                  const SizedBox(height: phoneArtSide),
                  PhoneTabsPill(
                    tabs: const [('queue', 'Queue'), ('lyrics', 'Lyrics')],
                    chosen: tab.name,
                    onChoose: (id) => onTab(_Tab.values.byName(id)),
                    margin: 0,
                    room: 22,
                    quiet: context.colors.textSecondary,
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: tab == _Tab.queue
                        ? PhoneQueueList(music: music, accent: accent)
                        : _Lyrics(lines: lyrics, position: position),
                  ),
                ],
              ),
      ),
    );
  }
}

/// The pod's round button (its shade and domed face), at 44.
class _TrayButton extends StatelessWidget {
  const _TrayButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.on = false,
  });
  final HonuIcons icon;
  final String label;
  final VoidCallback onPressed;
  final bool on;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 44,
    child: FittedBox(
      child: PodButton(
        icon: icon,
        semanticLabel: label,
        chosen: on,
        onPressed: onPressed,
      ),
    ),
  );
}

/// The queue, as the desktop's: the playing song with the equaliser in the
/// art's colour, then Up next. Hold a song to lift it; drag it up or down
/// and let go to drop it there, or let go where it is for its menu. Swipe a
/// song left to take it out.
class PhoneQueueList extends StatelessWidget {
  const PhoneQueueList({super.key, required this.music, required this.accent});
  final MusicPlayer music;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final q = music.queue;
    final now = music.index;
    final next = now + 1;
    final upcoming = q.length - next;
    final jf = music.jellyfin;
    void menu(int i) {
      if (jf == null || i >= q.length) return;
      showPhoneSongMenu(
        context,
        jf,
        q[i],
        onPlayNow: () => music.jumpTo(i),
        queueIndex: i,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (now >= 0 && now < q.length)
          PhoneRowLine(
            child: PhoneQueueRow(
              track: q[now],
              jf: music.jellyfin,
              playing: true,
              paused: !music.playing,
              accent: accent,
              onTap: () {},
              onHold: () => menu(now),
              onMore: () => menu(now),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 4),
          child: Text(
            HonuText.label(
              'Up next · $upcoming song${upcoming == 1 ? '' : 's'}',
            ),
            style: HonuPhoneText.label.copyWith(color: c.textOnPlastic),
          ),
        ),
        Expanded(
          // Clipped so a swiped song slides away inside the tray.
          child: ClipRect(
            child: HoldOrDrag(
              onHold: (i) => menu(next + i),
              builder: (start, end) => ReorderableListView.builder(
                padding: EdgeInsets.zero,
                // Held anywhere, on a computer too (it would add handles).
                buildDefaultDragHandles: false,
                itemCount: upcoming,
                onReorderStart: start,
                onReorderEnd: end,
                proxyDecorator: (child, _, _) =>
                    PlasticFace(focused: false, radius: 14, child: child),
                onReorderItem: (from, to) =>
                    music.reorder(next + from, next + to),
                // shortcut: keyed by song and place, so the same song twice in
                // a row can clash after a swipe; key queue entries if it shows.
                itemBuilder: (_, i) => ReorderableDelayedDragStartListener(
                  key: ValueKey((q[next + i].id, next + i)),
                  index: i,
                  child: PhoneRowLine(
                    child: Dismissible(
                      key: ValueKey((q[next + i].id, next + i)),
                      direction: DismissDirection.endToStart,
                      onDismissed: (_) => music.removeAt(next + i),
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 32),
                        color: c.error.withValues(alpha: 0.18),
                        child: HonuIcon(
                          HonuIcons.del,
                          size: 20,
                          color: c.error,
                        ),
                      ),
                      child: PhoneQueueRow(
                        track: q[next + i],
                        jf: jf,
                        onTap: () => music.jumpTo(next + i),
                        onMore: () => menu(next + i),
                        actions: {
                          'Remove from queue': () => music.removeAt(next + i),
                        },
                      ),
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
}

/// A song as the queue lists it: art, name, artist, length.
class PhoneQueueRow extends StatelessWidget {
  const PhoneQueueRow({
    super.key,
    required this.track,
    required this.jf,
    required this.onTap,
    required this.onMore,
    this.actions = const {},
    this.playing = false,
    this.paused = false,
    this.accent,
    this.onHold,
    this.subtitle,
    this.number,
    this.quiet,
    this.saved,
  });

  /// The number, artist and length; the plastic's text colour if null.
  final Color? quiet;

  /// Its download, if any: a ring while it comes, then the saved mark, left
  /// of its time, as tall as the time's figures.
  final Download? saved;

  /// Its place in a numbered list (an artist's top songs): shown in the
  /// bars' column, beside square art.
  final int? number;

  /// Under the name; its artist if null.
  final String? subtitle;
  final MediaItem track;
  final Jellyfin? jf;
  final VoidCallback onTap;

  /// Its menu, from ⋯.
  final VoidCallback onMore;

  /// What swiping it does, for VoiceOver.
  final Map<String, VoidCallback> actions;

  /// Holding the song (its menu), where the row isn't dragged to reorder.
  final VoidCallback? onHold;
  final bool playing, paused;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dim = quiet ?? c.textOnPlastic;
    final cover = track.cover;
    Widget bars(bool lit) => MusicEqualiser(
      moving: !paused,
      color: lit ? c.focusOn : accent ?? c.accentSage,
      fps: 30,
    );
    return PhoneTap(
      look: PhoneLook.face,
      label: spokenSong(track, playing: playing, paused: paused),
      onTap: onTap,
      onHold: onHold,
      actions: {if (onHold == null) 'More options': onMore, ...actions},
      child: PhoneRowFace(
        builder: (context, lit) {
          final ink = lit ? c.focusOn : c.textPrimary;
          final quiet = lit ? c.focusOn : dim;
          return SizedBox(
            height: math.max(60, textRoom(context, 40)),
            child: Row(
              spacing: 12,
              children: [
                // Numbered (an artist's top songs): its number, or the bars
                // while it plays.
                if (number != null)
                  SizedBox(
                    width: 26,
                    child: playing
                        ? bars(lit)
                        : Text(
                            '$number',
                            textAlign: TextAlign.center,
                            style: HonuPhoneText.label.copyWith(color: quiet),
                          ),
                  ),
                SizedBox.square(
                  dimension: 40,
                  child: ColoredBox(
                    color: c.surfaceGlass,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (cover != null && jf != null)
                          HonuImage(
                            url: jf!.imageUrl(cover, maxWidth: 120),
                            headers: jf!.headers,
                            width: 120,
                            blurHash: track.artBlurHash,
                          ),
                        // The queue: the equaliser over its art.
                        if (playing && number == null)
                          ColoredBox(
                            color: const Color(0x8C000000),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: bars(false),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            (playing
                                    ? HonuPhoneText.bodyMedium
                                    : HonuPhoneText.body)
                                .copyWith(color: ink),
                      ),
                      if (subtitle ?? track.artist case final under?)
                        Text(
                          HonuText.label(under),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: HonuPhoneText.label.copyWith(color: quiet),
                        ),
                    ],
                  ),
                ),
                if (saved case final d?) PhoneSaved(d, accent: accent),
                PhoneSongEnd(
                  length: track.runtime,
                  color: quiet,
                  onMore: onMore,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A film's MENU: its subtitles where the queue is, in the queue's rows.
class _Subtitles extends StatefulWidget {
  const _Subtitles({super.key, required this.film});
  final RemoteFilm film;

  @override
  State<_Subtitles> createState() => _SubtitlesState();
}

class _SubtitlesState extends State<_Subtitles> {
  List<MediaTrack>? _tracks;
  int? _chosen; // shortcut: only what was picked here, the box doesn't say

  @override
  void initState() {
    super.initState();
    final jf = widget.film.jellyfin, id = widget.film.current?.id;
    if (jf == null || id == null) return;
    jf
        .item(id)
        .then((i) => i.subtitleTracks, onError: (_) => const <MediaTrack>[])
        .then((t) => mounted ? setState(() => _tracks = t) : null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget row(String name, String detail, int index) => PhoneTap(
      look: PhoneLook.face,
      label: detail.isEmpty ? name : '$name, $detail',
      selected: _chosen == index,
      onTap: () {
        widget.film.setSubtitles(index);
        setState(() => _chosen = index);
      },
      child: Container(
        height: math.max(60, textRoom(context, 40)),
        margin: const EdgeInsets.symmetric(horizontal: 24),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.borderHairline)),
        ),
        child: PhoneRowFace(
          builder: (context, lit) => Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          (_chosen == index
                                  ? HonuPhoneText.bodyMedium
                                  : HonuPhoneText.body)
                              .copyWith(color: lit ? c.focusOn : c.textPrimary),
                    ),
                    if (detail.isNotEmpty)
                      Text(
                        HonuText.label(detail),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: HonuPhoneText.label.copyWith(
                          color: lit ? c.focusOn : c.textOnPlastic,
                        ),
                      ),
                  ],
                ),
              ),
              SheetRadio(_chosen == index),
            ],
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 4),
          child: Text(
            HonuText.label('Subtitles'),
            style: HonuPhoneText.label.copyWith(color: c.textOnPlastic),
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              row('Off', '', -1),
              for (final t in _tracks ?? const <MediaTrack>[])
                row(t.name, t.detail, t.index),
            ],
          ),
        ),
      ],
    );
  }
}

/// The lyrics where the queue was: the line being sung brighter and
/// bigger, kept in view (synced lyrics); otherwise all alike.
class _Lyrics extends StatefulWidget {
  const _Lyrics({required this.lines, required this.position});
  final List<({Duration? at, String text})> lines;
  final Duration position;

  @override
  State<_Lyrics> createState() => _LyricsState();
}

class _LyricsState extends State<_Lyrics> {
  final _keys = <int, GlobalKey>{};
  int _shown = -1;

  int get _current {
    var i = -1;
    for (final (j, l) in widget.lines.indexed) {
      if (l.at == null) return -1;
      if (l.at! <= widget.position) i = j;
    }
    return i;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (widget.lines.isEmpty) {
      return Center(
        child: Text(
          'No lyrics for this song',
          style: HonuPhoneText.body.copyWith(color: c.textOnPlastic),
        ),
      );
    }
    final now = _current;
    if (now != _shown && now >= 0) {
      _shown = now;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _keys[now]?.currentContext;
        if (ctx != null && ctx.mounted) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.4,
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
    // All the lines at once (a few dozen), so any of them can be scrolled to.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, line) in widget.lines.indexed)
            Padding(
              key: _keys.putIfAbsent(i, GlobalKey.new),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 300),
                style: HonuPhoneText.body.copyWith(
                  fontSize: i == now ? 22 : 18,
                  color: i == now || now < 0 ? c.textPrimary : c.textTertiary,
                ),
                child: Text(line.text.isEmpty ? '♪' : line.text),
              ),
            ),
        ],
      ),
    );
  }
}
