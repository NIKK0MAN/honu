// Movie and series details on a phone (Figma M03, M04): the art across the
// top, then title, meta, who made it and the description. A series adds
// season tabs and its episodes; then cast and More like this. The TV's pod
// floats at the bottom: Play in the circle, favourite and the line
// ("2h 1m · 4K HDR", "S2 · E4 · 32 min") in the pill, tinted by the art.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../features/music/cover_tint.dart';
import '../features/playback/play.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_books.dart';
import 'phone_ui.dart';

/// Opens [item]'s page: a book's, or a film's, series' or episode's.
void openPhoneItem(BuildContext context, Jellyfin jf, MediaItem item) =>
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => item.isBook
            ? PhoneBookDetails(jellyfin: jf, book: item)
            : PhoneDetails(jellyfin: jf, item: item),
      ),
    );

class PhoneDetails extends StatefulWidget {
  const PhoneDetails({super.key, required this.jellyfin, required this.item});
  final Jellyfin jellyfin;
  final MediaItem item;

  @override
  State<PhoneDetails> createState() => _PhoneDetailsState();
}

class _PhoneDetailsState extends State<PhoneDetails> {
  Jellyfin get _jf => widget.jellyfin;
  late MediaItem _item = widget.item;
  MediaItem? _next; // a series' next episode
  List<MediaItem> _seasons = [];
  String? _seasonId;
  List<MediaItem> _episodes = [];
  List<MediaItem> _similar = [];
  Color? _repaint;
  bool _more = false; // the whole description shows

  Color? get _tint => _repaint ?? blurHashColour(_item.artBlurHash);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.item.id;
    final similar = _jf.similar(id);
    similar.ignore(); // awaited below; an early failure isn't unhandled
    try {
      final item = await _jf.item(id);
      if (item.isSeries) {
        final (next, seasons) = await (
          nextEpisodeOf(_jf, id),
          _jf.seasons(id),
        ).wait;
        _next = next;
        _seasons = seasons;
        // Open on the season of the next episode.
        _seasonId ??=
            seasons
                .where((s) => s.indexNumber == next?.parentIndexNumber)
                .firstOrNull
                ?.id ??
            seasons.firstOrNull?.id;
      }
      if (!mounted) return;
      setState(() => _item = item);
      repaintedTint(_jf, item).then((tint) {
        if (tint != null && mounted) setState(() => _repaint = tint);
      });
      if (item.isSeries && _seasonId != null) {
        final episodes = await _jf.episodes(id, _seasonId!);
        if (mounted) setState(() => _episodes = episodes);
      }
      if (item.isEpisode) return;
      final more = await similar;
      if (mounted) setState(() => _similar = more);
    } on Object {
      // Keep what the opener gave; the page still plays.
    }
  }

  Future<void> _pickSeason(String id) async {
    setState(() => _seasonId = id);
    final episodes = await _jf.episodes(_item.id, id);
    if (mounted && _seasonId == id) setState(() => _episodes = episodes);
  }

  Future<void> _play(MediaItem item) async {
    await playItem(context, _jf, item);
    _load(); // positions and the next episode changed
  }

  Future<void> _favourite() async {
    final on = !_item.isFavorite;
    setState(() => _item.setUserData(favorite: on));
    try {
      await _jf.setFavorite(_item.id, on);
    } on JellyfinException {
      if (mounted) setState(() => _item.setUserData(favorite: !on));
    }
  }

  static String _length(Duration d) =>
      d.inHours > 0 ? '${d.inHours}h ${d.inMinutes % 60}m' : '${d.inMinutes}m';

  String get _podLine {
    final item = _item;
    if (item.isSeries) {
      final next = _next;
      return next == null
          ? ''
          : [
              'S${next.parentIndexNumber} · E${next.indexNumber}',
              if (next.runtime > Duration.zero) '${next.runtime.inMinutes} min',
            ].join(' · ');
    }
    final left = item.runtime - item.position;
    return [
      if (item.progress != null && left > Duration.zero)
        '${_length(left)} left'
      else if (item.runtime > Duration.zero)
        _length(item.runtime),
      ?item.videoLabel,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final item = _item;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final art = item.backdrop ?? item.poster;
    final meta = [
      ?item.years,
      ?item.officialRating,
      if (item.rating != null) '${item.rating!.toStringAsFixed(1)}★',
      ?item.genres.firstOrNull,
    ];
    final cast = item.cast.take(12).toList();
    return Scaffold(
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.only(bottom: 140 + bottom),
            children: [
              // The page's colour behind the clock and camera, then the art
              // square below it.
              SizedBox(height: top),
              AspectRatio(
                aspectRatio: 1,
                child: art == null
                    ? ColoredBox(color: _tint ?? c.surfaceGlass)
                    : HonuImage(
                        url: _jf.imageUrl(art, maxWidth: 1600),
                        headers: _jf.headers,
                        width: 1600,
                        blurHash: item.blurHash(art),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: HonuPhoneText.title.copyWith(color: c.textPrimary),
                    ),
                    if (item.isEpisode)
                      Text(
                        '${item.episodeLine}',
                        style: HonuPhoneText.body.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    const SizedBox(height: 6),
                    if (meta.isNotEmpty)
                      Text(
                        HonuText.label(meta.join(' · ')),
                        style: HonuPhoneText.meta.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    if (item.directors.isNotEmpty)
                      Text(
                        HonuText.label('Directed by ${item.directors.first}'),
                        style: HonuPhoneText.meta.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    if (item.overview case final overview?) ...[
                      const SizedBox(height: 16),
                      GestureDetector(
                        onTap: () => setState(() => _more = !_more),
                        child: Text(
                          overview,
                          maxLines: _more ? null : 4,
                          overflow: _more ? null : TextOverflow.ellipsis,
                          style: HonuPhoneText.body.copyWith(
                            height: 1.45,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (item.isSeries && _seasons.isNotEmpty) ...[
                const SizedBox(height: 24),
                _SeasonTabs(
                  seasons: _seasons,
                  chosen: _seasonId,
                  onChoose: _pickSeason,
                ),
                const SizedBox(height: 16),
                for (final e in _episodes)
                  _EpisodeRow(jellyfin: _jf, episode: e, onTap: () => _play(e)),
              ],
              if (cast.isNotEmpty) ...[
                const PhoneHeading('Cast'),
                SizedBox(
                  height: 116,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    itemCount: cast.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 14),
                    itemBuilder: (_, i) =>
                        _Person(jellyfin: _jf, person: cast[i]),
                  ),
                ),
              ],
              if (_similar.isNotEmpty) ...[
                const PhoneHeading('More like this'),
                SizedBox(
                  height: 165,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    itemCount: _similar.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, i) {
                      final s = _similar[i];
                      return GestureDetector(
                        onTap: () => openPhoneItem(context, _jf, s),
                        child: SizedBox(
                          width: 110,
                          child: PhoneArt(
                            jellyfin: _jf,
                            item: s,
                            image: s.poster,
                            width: 110,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
          Positioned(
            left: 24,
            top: top + 8,
            child: PhoneIconButton(
              icon: HonuIcons.back,
              semanticLabel: 'Back',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: bottom > 0 ? bottom : 16,
            child: LayoutBuilder(
              builder: (context, box) => PhonePod(
                width: box.maxWidth,
                pod: HonuPod(
                  tint: _tint,
                  circle: PodCircleButton(
                    icon: HonuIcons.play,
                    semanticLabel: item.progress != null ? 'Resume' : 'Play',
                    onPressed: () => _play(item),
                  ),
                  content: Row(
                    spacing: 8,
                    children: [
                      PodButton(
                        icon: HonuIcons.heart,
                        semanticLabel: item.isFavorite
                            ? 'Remove from favourites'
                            : 'Add to favourites',
                        selected: item.isFavorite,
                        onPressed: _favourite,
                      ),
                      Expanded(
                        child: Center(
                          child: Text(
                            HonuText.label(_podLine),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: HonuText.labelStyle.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      // Balances the favourite so the line sits centred.
                      const SizedBox(width: 52),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Figma M04: the seasons in a plastic pill, the chosen one raised.
class _SeasonTabs extends StatelessWidget {
  const _SeasonTabs({
    required this.seasons,
    required this.chosen,
    required this.onChoose,
  });
  final List<MediaItem> seasons;
  final String? chosen;
  final ValueChanged<String> onChoose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: IntrinsicWidth(
        child: Stack(
          children: [
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, box) =>
                    PhonePlastic(size: box.biggest, blur: false),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(5),
              child: Row(
                children: [
                  for (final s in seasons)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChoose(s.id),
                      child: SizedBox(
                        height: 34,
                        child: () {
                          final label = Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: Text(
                              s.name,
                              style:
                                  (s.id == chosen
                                          ? HonuPhoneText.bodyMedium
                                          : HonuPhoneText.body)
                                      .copyWith(
                                        fontSize: 13,
                                        color: s.id == chosen
                                            ? c.textPrimary
                                            : c.textSecondary,
                                      ),
                            ),
                          );
                          return s.id == chosen
                              ? PhoneFace(child: label)
                              : label;
                        }(),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// An episode: its still with your progress, "E1 · Seeds" and its length.
class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.jellyfin,
    required this.episode,
    required this.onTap,
  });
  final Jellyfin jellyfin;
  final MediaItem episode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final progress = episode.progress;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 6),
        child: Row(
          spacing: 12,
          children: [
            SizedBox(
              width: 128,
              height: 72,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PhoneArt(
                    jellyfin: jellyfin,
                    item: episode,
                    image: episode.wideImage,
                    width: 128,
                  ),
                  if (progress != null || episode.played)
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: FractionallySizedBox(
                        widthFactor: episode.played
                            ? 1
                            : progress!.clamp(0.0, 1.0),
                        child: Container(height: 3, color: c.accentSage),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    'E${episode.indexNumber ?? '?'} · ${episode.name}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: HonuPhoneText.body.copyWith(color: c.textPrimary),
                  ),
                  if (episode.runtime > Duration.zero)
                    Text(
                      '${episode.runtime.inMinutes} min',
                      style: HonuPhoneText.meta.copyWith(color: c.textTertiary),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A cast member: their photo in a circle, their name under it.
class _Person extends StatelessWidget {
  const _Person({required this.jellyfin, required this.person});
  final Jellyfin jellyfin;
  final ({String id, String name, String? role, String? imageTag}) person;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      width: 72,
      child: Column(
        spacing: 6,
        children: [
          ClipOval(
            child: SizedBox.square(
              dimension: 72,
              child: person.imageTag == null
                  ? ColoredBox(color: c.surfaceGlass)
                  : HonuImage(
                      url: jellyfin.personImageUrl(
                        person.id,
                        person.imageTag!,
                        maxWidth: 216,
                      ),
                      headers: jellyfin.headers,
                      width: 216,
                    ),
            ),
          ),
          Text(
            person.name,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: HonuPhoneText.label.copyWith(
              letterSpacing: 0,
              color: c.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
