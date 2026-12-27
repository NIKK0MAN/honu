// A details page's first screen: its art, title, facts and pod.
part of 'details_page.dart';

/// The page's art and text fade in together, slowly: on the box drawing
/// the page can lag a moment, and a slow fade makes that look meant.
const _reveal = Duration(milliseconds: 700);

/// Several backdrops take turns, 10 s each, fading into one another.
class _Backdrops extends StatefulWidget {
  const _Backdrops({required this.jellyfin, required this.item});
  final Jellyfin jellyfin;
  final MediaItem item;

  @override
  State<_Backdrops> createState() => _BackdropsState();
}

class _BackdropsState extends State<_Backdrops> {
  int _at = 0;
  late final Timer _turn = Timer.periodic(const Duration(seconds: 10), (_) {
    // Not under another page (a film playing, say).
    if (reduceMotion || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    setState(() => _at = (_at + 1) % widget.item.backdrops.length);
  });

  @override
  void initState() {
    super.initState();
    _turn; // starts it
  }

  @override
  void dispose() {
    _turn.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.item.backdrops;
    final image = all[_at % all.length];
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 900),
      // Filling the space, as the single picture does.
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: KeyedSubtree(
        key: ValueKey(image),
        child: _art(
          widget.jellyfin,
          image,
          null,
          context.colors,
          of: widget.item,
        ),
      ),
    );
  }
}

/// Who directed it; a name opens their page, as the cast's do.
class _DirectedBy extends StatelessWidget {
  const _DirectedBy({required this.jellyfin, required this.item});
  final Jellyfin jellyfin;
  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = HonuText.labelStyle;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          HonuText.label('Directed by'),
          style: style.copyWith(color: c.textTertiary),
        ),
        // Two fit the column.
        for (final p in item.directors.take(2))
          Flexible(
            child: HonuFocusable(
              semanticLabel: '${p.name}, director',
              onSelect: () => openPerson(context, jellyfin, p, job: 'Director'),
              builder: (context, focused) {
                final name = Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Text(
                    HonuText.label(p.name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.copyWith(
                      color: focused ? c.focusOn : c.textPrimary,
                    ),
                  ),
                );
                return focused
                    ? PlasticFace(
                        focused: true,
                        radius: HonuRadius.pill,
                        child: name,
                      )
                    : name;
              },
            ),
          ),
      ],
    );
  }
}

/// First screen: art (left 1080 px), facts and the pod.
class _Top extends StatelessWidget {
  const _Top({
    required this.tint,
    required this.jellyfin,
    required this.item,
    required this.next,
    required this.onPlay,
    required this.onFavorite,
    this.onDownload,
    this.onTrailer,
    required this.playNode,
    required this.settingsNode,
    required this.overviewNode,
    required this.ready,
    required this.versionNode,
    this.onVersions,
    this.versionLabel,
    this.onSettings,
    this.menuOpen = false,
    this.onArtHover,
  });

  /// The pointer over the art or off it (the back button shows over it).
  final ValueChanged<bool>? onArtHover;

  final FocusNode playNode;
  final FocusNode settingsNode;
  final FocusNode overviewNode;

  /// Several versions: the pod line opens their menu; [versionLabel] is
  /// the chosen one's ("4K HDR", "Director's cut").
  final VoidCallback? onVersions;
  final FocusNode versionNode;
  final String? versionLabel;

  /// Everything the text column shows has loaded: it fades in then.
  final bool ready;

  /// The settings button (null: nothing to play yet); its menu is open.
  final VoidCallback? onSettings;
  final bool menuOpen;
  final Jellyfin jellyfin;
  final MediaItem item;

  /// The pod's colour (the art's).
  final Color? tint;
  final MediaItem? next;
  final VoidCallback onPlay;
  final VoidCallback onFavorite;

  /// A show's download button.
  final VoidCallback? onDownload;

  /// The trailer, when there is one.
  final VoidCallback? onTrailer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = c.textSecondary;
    final runtime = item.runtime;
    final seasons = item.childCount;
    // One line (about 50 characters fit; the length is in the pod), then
    // who directed it.
    final meta = [
      ?item.years,
      ?item.officialRating,
      if (item.rating != null) '★ ${item.rating!.toStringAsFixed(1)}',
      ?item.genres.firstOrNull,
    ];
    Widget line(List<String> parts, Color colour) => Text(
      HonuText.label(parts.join(' · ')),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: HonuText.labelStyle.copyWith(color: colour),
    );
    final left = runtime - item.position;
    final podLine = item.isCollection
        ? next == null
              ? ''
              : '${next!.progress != null ? 'Resume' : 'Play'} · ${next!.title}'
        : item.isSeries
        ? next == null
              ? ''
              : 'S${next!.parentIndexNumber ?? '?'} · E${next!.indexNumber ?? '?'}'
                    '${next!.runtime > Duration.zero ? ' · ${shortLength(next!.runtime)}' : ''}'
        : [
            if (item.progress != null && left > Duration.zero)
              '${shortLength(left)} left'
            else if (runtime > Duration.zero)
              shortLength(runtime),
            ?(versionLabel ?? item.videoLabel),
          ].join(' · ');
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: artSide(context),
          // An episode's own still, else the backdrops (taking turns when
          // there are several), else the poster. Full quality: it fills
          // half the screen.
          child: MouseRegion(
            onEnter: (_) => onArtHover?.call(true),
            onExit: (_) => onArtHover?.call(false),
            child: switch ((item.isEpisode ? item.wideImage : null)) {
              final still? => _art(jellyfin, still, null, c, of: item),
              null when item.backdrops.length > 1 => _Backdrops(
                jellyfin: jellyfin,
                item: item,
              ),
              null => _art(
                jellyfin,
                item.backdrop ?? item.poster,
                null,
                c,
                of: item,
              ),
            },
          ),
        ),
        Positioned(
          left: besideArt(context),
          right: podRight(context),
          top: HonuSpace.besideBack,
          // 40 above the pod: the description gives way (fewer lines) so
          // what's below it never runs into the pod.
          bottom: podTopFromBottom + 40,
          child: AnimatedOpacity(
            opacity: ready ? 1 : 0,
            duration: _reveal,
            curve: Curves.easeOut,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  HonuText.label(
                    item.isEpisode
                        ? 'Episode · S${item.parentIndexNumber ?? '?'} · E${item.indexNumber ?? '?'}'
                        : item.isSeries
                        ? 'TV show${seasons == null ? '' : ' · $seasons season${seasons == 1 ? '' : 's'}'}'
                        : item.isCollection
                        ? 'Collection${seasons == null ? '' : ' · $seasons movie${seasons == 1 ? '' : 's'}'}'
                        : 'Movie',
                  ),
                  style: HonuText.labelStyle.copyWith(color: label),
                ),
                const SizedBox(height: 20),
                _TitleOrLogo(jellyfin: jellyfin, item: item),
                // An episode: the show's name or logo, then its own name.
                if (item.isEpisode) ...[
                  const SizedBox(height: 16),
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: HonuText.section.copyWith(color: c.textPrimary),
                  ),
                ],
                const SizedBox(height: 24),
                if (meta.isNotEmpty) line(meta, label),
                if (item.directors.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  _DirectedBy(jellyfin: jellyfin, item: item),
                  const SizedBox(height: 24),
                ] else
                  const SizedBox(height: 32),
                if (item.overview case final overview?)
                  Flexible(
                    child: LongText(
                      overview,
                      focusNode: overviewNode,
                      // A window taller than a screen has room for more.
                      lines: 6 + math.max(0, splitHeight(context) - 1200) ~/ 38,
                    ),
                  ),
                const SizedBox(height: 40),
                if ((item.isSeries || item.isCollection) && next != null) ...[
                  Text(
                    HonuText.label(
                      item.isSeries ? 'Next episode' : 'Next movie',
                    ),
                    style: HonuText.labelStyle.copyWith(color: c.textTertiary),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.isSeries
                        ? 'S${next!.parentIndexNumber ?? '?'} · E${next!.indexNumber ?? '?'}  ${next!.name}'
                        : [next!.title, ?next!.years].join(' · '),
                    style: HonuText.body.copyWith(color: c.textPrimary),
                  ),
                ],
              ],
            ),
          ),
        ),
        Positioned(
          right: podRight(context),
          bottom: 50,
          child: HonuPod(
            tint: tint,
            circle: PodCircleButton(
              icon: HonuIcons.play,
              semanticLabel: item.progress != null ? 'Resume' : 'Play',
              onPressed: onPlay,
              autofocus: true,
              focusNode: playNode,
            ),
            content: Row(
              spacing: 8,
              children: [
                if (onTrailer case final play?)
                  PodButton(
                    icon: HonuIcons.trailer,
                    semanticLabel: 'Trailer',
                    onPressed: play,
                  ),
                PodButton(
                  icon: HonuIcons.heart,
                  semanticLabel: item.isFavorite
                      ? 'Remove from favourites'
                      : 'Add to favourites',
                  selected: item.isFavorite,
                  onPressed: onFavorite,
                ),
                Expanded(
                  // Long lines ("Play · Fantastic Beasts and Where to Find
                  // Them") scroll gently instead of cutting off, with room
                  // to breathe beside the buttons.
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Center(
                      // Several versions (Figma 07d): the line is a button
                      // that opens the Version menu out of the pod.
                      child: onVersions == null
                          ? HonuMarquee(
                              HonuText.label(podLine),
                              active: true,
                              style: podLabel(context),
                            )
                          : HonuFocusable(
                              focusNode: versionNode,
                              semanticLabel: 'Version, $podLine',
                              onSelect: onVersions,
                              builder: (context, focused) => PlasticControl(
                                focused: focused,
                                radius: HonuRadius.pill,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 10,
                                  ),
                                  child: Text(
                                    HonuText.label(podLine),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: HonuText.labelStyle.copyWith(
                                      color: focused
                                          ? c.focusOn
                                          : c.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
                // A show: choose the episodes first.
                if (canDownload && !item.isCollection)
                  DownloadButton(
                    jellyfin: jellyfin,
                    items: item.isSeries ? const [] : [item],
                    from: item.isSeries ? item : null,
                    onPressed: item.isSeries ? onDownload : null,
                  ),
                if (onSettings case final open?)
                  PodButton(
                    icon: HonuIcons.settings,
                    semanticLabel: 'Options',
                    selected: menuOpen,
                    focusNode: settingsNode,
                    onPressed: open,
                  )
                else if (!canDownload || item.isCollection)
                  // Balances the favourite button so the line sits centred.
                  const SizedBox(width: 52),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The title's logo artwork when the server has one (as on the Home hero),
/// otherwise the title as text.
class _TitleOrLogo extends StatelessWidget {
  const _TitleOrLogo({required this.jellyfin, required this.item});
  final Jellyfin jellyfin;
  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final text = FittedTitle(item.title, color: context.colors.textPrimary);
    final logo = item.logo;
    if (logo == null) return text;
    return Semantics(
      label: item.title,
      // At most the column's width and about two lines of title tall.
      child: HonuLogo(
        url: jellyfin.imageUrl(logo, maxWidth: 1300),
        headers: jellyfin.headers,
        width: 648,
        height: 180,
        alignment: Alignment.centerLeft,
        fallback: text,
      ),
    );
  }
}
