// What's under a details page's first screen: cast and episodes.
part of 'details_page.dart';

/// A labelled section below the first screen.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 56),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 20,
      children: [RowLabel(title), child],
    ),
  );
}

class _CastRow extends StatelessWidget {
  const _CastRow({required this.jellyfin, required this.item});
  final Jellyfin jellyfin;
  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    return TileRow(
      children: [
        for (final p in item.cast.take(20))
          HonuPoster(
            width: 150,
            title: p.name,
            subtitle: p.role,
            // Ordinary letters, up to two lines: capitals cut most of them.
            under: p.role == null
                ? null
                : Text(
                    p.role!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: HonuText.castRole.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
            art: p.imageTag == null
                ? ProfileTone(name: p.name)
                : HonuImage(
                    url: jellyfin.personImageUrl(
                      p.id,
                      p.imageTag!,
                      maxWidth: 300,
                    ),
                    headers: jellyfin.headers,
                    width: 300,
                    missing: ProfileTone(name: p.name),
                  ),
            onSelect: () => openPerson(context, jellyfin, p),
          ),
      ],
    );
  }
}

/// Season tabs and a grid of episodes (Figma 08b).
class _Episodes extends StatelessWidget {
  const _Episodes({
    required this.jellyfin,
    required this.seasons,
    required this.seasonId,
    required this.episodes,
    required this.onSeason,
    required this.onPlay,
    required this.onOpen,
    required this.nextId,
    required this.nextNode,
    required this.firstNode,
    required this.onChanged,
    required this.tint,
    required this.picks,
    required this.onPicks,
    required this.onCancel,
  });

  /// Episodes chosen to download; null: not choosing.
  final Picks? picks;

  /// Changes [picks].
  final void Function(void Function(Picks)) onPicks;
  final VoidCallback onCancel;

  /// The art's colour: the season pills take it, as the pod does.
  final Color? tint;
  final FocusNode firstNode;

  /// An episode marked watched (or not) from its menu.
  final VoidCallback onChanged;

  /// The next episode to watch: its tile gets [nextNode], where focus lands
  /// on entering Episodes.
  final String? nextId;
  final FocusNode nextNode;

  final Jellyfin jellyfin;
  final List<MediaItem> seasons;
  final String? seasonId;
  final List<MediaItem> episodes;
  final ValueChanged<String> onSeason;
  final ValueChanged<MediaItem> onPlay;

  /// Square → Episode details (or the show's).
  final ValueChanged<MediaItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // 5 across the 1728 between the margins (5 × 328 + 4 × 22), fewer in a
    // small desktop window.
    final room = MediaQuery.sizeOf(context).width - 2 * 96;
    final across = (room + 22) ~/ (300 + 22);
    final tile = (room - (across - 1) * 22) / across;
    return _Section(
      title: 'Episodes',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 28,
          children: [
            if (seasons.length > 1 && seasonId != null || picks != null)
              // No wider than the episode grid, margin to margin.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1728),
                child: Row(
                  spacing: 16,
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: seasons.length > 1 && seasonId != null
                            ? HonuSegmented<String>(
                                options: {
                                  for (final s in seasons) s.id: s.name,
                                },
                                selected: seasonId!,
                                onChanged: onSeason,
                                tint: tint,
                              )
                            : null,
                      ),
                    ),
                    if (picks case final picks?) ...[
                      if (episodes.any(canPick))
                        HonuButton(
                          label: picks.hasAll(episodes)
                              ? 'Select none'
                              : 'Select all',
                          size: HonuButtonSize.small,
                          onPressed: () =>
                              onPicks((p) => p.toggleAll(episodes)),
                        ),
                      HonuButton(
                        label: 'Cancel',
                        size: HonuButtonSize.small,
                        onPressed: onCancel,
                      ),
                    ],
                  ],
                ),
              ),
            Wrap(
              spacing: 22,
              runSpacing: 32,
              children: [
                for (final (i, e) in episodes.indexed)
                  ItemMenu(
                    jellyfin: jellyfin,
                    item: e,
                    onChanged: onChanged,
                    onOpen: onOpen,
                    onShowPage: true,
                    child: HonuWideTile(
                      width: tile,
                      title: 'E${e.indexNumber ?? '?'} · ${e.name}',
                      subtitle: _episodeLine(e),
                      progress: e.played ? 1 : e.progress,
                      // The first tile always has [firstNode] (bumpers focus it);
                      // the next episode's has [nextNode] (entering lands there).
                      focusNode: i == 0
                          ? firstNode
                          : e.id == nextId
                          ? nextNode
                          : null,
                      selected: picks?.containsKey(e.id),
                      status: canDownload && (downloads.of(e.id)?.done ?? false)
                          ? 'downloaded'
                          : null,
                      art: Stack(
                        fit: StackFit.expand,
                        children: [
                          _art(jellyfin, e.wideImage, 656, c, of: e),
                          if (canDownload)
                            Positioned(top: 10, right: 10, child: _mark(c, e)),
                        ],
                      ),
                      onSelect: () => picks == null
                          ? onPlay(e)
                          : onPicks((p) => p.toggle(e)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// On the still: chosen or not while choosing, else its download. A dark
  /// disc behind it, so it reads on any picture.
  Widget _mark(HonuColors c, MediaItem e) => ListenableBuilder(
    listenable: downloads,
    builder: (context, _) {
      final saved = !canPick(e);
      if (!saved && picks == null) return const SizedBox.shrink();
      return DecoratedBox(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Color(0x99000000),
        ),
        child: saved
            ? Padding(
                padding: const EdgeInsets.all(4),
                child: SavedMark(e.id, size: 24),
              )
            : PickMark(picks!.containsKey(e.id), size: 32),
      );
    },
  );

  /// "48 min · watched", "32 min left" or "49 min".
  static String _episodeLine(MediaItem e) {
    final total = shortLength(e.runtime);
    if (e.played) return '$total · watched';
    if (e.progress != null) {
      return '${shortLength(e.runtime - e.position)} left';
    }
    return total;
  }
}
