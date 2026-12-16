// Phone Music: the desktop's views in its pill (For you, Albums, Artists,
// Playlists, Songs). For you (Figma M06): Recently played, Recently added,
// Your playlists and Something different as rows of square covers. Albums,
// artists and playlists as grids, songs as a list; albums, artists and
// songs with the Sort chip, as the libraries have it.
import 'package:material_ui/material_ui.dart';

import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/session/settings.dart';
import '../features/library/explore_page.dart';
import '../features/music/new_playlist.dart';
import '../ui/icons.dart';
import '../ui/sort_sheet.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../features/onboarding/services.dart';
import 'phone_album.dart';
import 'phone_artist.dart';
import 'phone_details.dart' show PhoneTabsPill;
import 'phone_now_playing.dart';
import 'phone_search.dart';
import 'phone_menu.dart';
import 'phone_song_menu.dart';
import 'phone_sort_sheet.dart';
import 'phone_shell.dart'
    show PhoneExploreButton, PhoneFilterButton, PhoneSectionTop;
import 'phone_downloads.dart' show DownloadMark, PhoneOffline;
import 'phone_ui.dart';

enum _View {
  forYou('For you'),
  albums('Albums'),
  artists('Artists'),
  playlists('Playlists'),
  songs('Songs');

  const _View(this.label);
  final String label;

  MusicKind? get kind => switch (this) {
    albums => MusicKind.albums,
    artists => MusicKind.artists,
    songs => MusicKind.songs,
    _ => null,
  };
}

class PhoneMusic extends StatefulWidget {
  const PhoneMusic({super.key, required this.jellyfin, required this.library});
  final Jellyfin jellyfin;
  final Library library;

  @override
  State<PhoneMusic> createState() => _PhoneMusicState();
}

class _PhoneMusicState extends State<PhoneMusic> {
  Jellyfin get _jf => widget.jellyfin;
  List<(String, List<MediaItem>)>? _rows;
  _View _view = _View.forYou;

  // The chosen list, a page at a time (as the desktop's).
  List<MediaItem> _items = [];
  int? _total;
  bool _loading = false, _end = true;

  /// The server couldn't be reached (the shelves or the last page).
  bool _offline = false;
  int _generation = 0;

  // Each list keeps its own sort and filters while you switch views.
  final _choices = <MusicKind, SortChoice<MusicSort>>{};
  HonuSettings? get _settings => HonuServices.maybeOf(context)?.settings;
  String _sortKey(MusicKind kind) => '${widget.library.id}/${kind.name}';

  SortChoice<MusicSort> _choice(MusicKind kind) =>
      _choices[kind] ??
      (
        sort:
            MusicSort.forKind(kind)
                .where((s) => s.name == _settings?.sortFor(_sortKey(kind)))
                .firstOrNull ??
            MusicSort.name,
        only: const <String>{},
        genre: null,
        decade: null,
      );

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_offline) setState(() => _offline = false);
    try {
      final r = await Future.wait([
        _jf.recentlyPlayedAlbums(),
        _jf.latestAlbums(widget.library.id),
        _jf.playlists(),
        _jf.randomAlbums(widget.library.id),
      ]);
      if (!mounted) return;
      setState(
        () => _rows = [
          ('Recently played', r[0]),
          ('Recently added', r[1]),
          ('Your playlists', r[2]),
          ('Something different', r[3]),
        ].where((row) => row.$2.isNotEmpty).toList(),
      );
    } on JellyfinException catch (e) {
      if (mounted) {
        setState(() {
          _rows = const [];
          _offline = PhoneOffline.means(e);
        });
      }
    }
  }

  void _show(_View view) {
    setState(() {
      _view = view;
      _items = [];
      _total = null;
      _loading = false;
      _end = view == _View.forYou;
      _offline = false;
      _generation++;
    });
    _more();
  }

  Future<void> _more() async {
    if (_loading || _end) return;
    _loading = true;
    final gen = _generation;
    try {
      final ({List<MediaItem> items, int total}) page;
      if (_view.kind case final kind?
          when _choice(kind).only.contains('Downloaded')) {
        // Saved songs on this phone, as albums, artists or themselves,
        // newest first, in one page.
        final ids = <String>{
          for (final d in downloads.all)
            if (d.done && d.item.isTrack)
              ?switch (kind) {
                MusicKind.albums => d.item.albumId,
                MusicKind.artists => d.item.artistRef?.id,
                MusicKind.songs => d.item.id,
              },
        };
        final all = _items.isNotEmpty
            ? const <MediaItem>[]
            : await _jf.itemsById(ids.toList());
        page = (items: all, total: _items.length + all.length);
      } else if (_view.kind case final kind?) {
        final c = _choice(kind);
        page = await _jf.musicItems(widget.library.id, kind, (
          sort: c.sort,
          favourites: c.only.contains('Favourites'),
          genre: c.genre,
          decade: c.decade,
        ), start: _items.length);
      } else {
        final all = await _jf.playlists();
        page = (items: all, total: all.length);
      }
      if (!mounted || gen != _generation) return;
      setState(() {
        _items = [..._items, ...page.items];
        _total = page.total;
        _end = page.items.isEmpty || _items.length >= page.total;
      });
    } on JellyfinException catch (e) {
      if (mounted && gen == _generation) {
        setState(() {
          _total ??= 0;
          _end = true;
          _offline = PhoneOffline.means(e);
        });
      }
    } finally {
      if (gen == _generation) _loading = false;
    }
  }

  Future<void> _openSort(MusicKind kind) async {
    List<String> genres;
    try {
      genres = await _jf.genres(widget.library.id);
    } on JellyfinException {
      genres = const [];
    }
    if (!mounted) return;
    await showPhoneSortSheet<MusicSort>(
      context,
      eyebrow: _view.kind == null ? _View.albums.label : _view.label,
      sorts: {for (final s in MusicSort.forKind(kind)) s: s.label},
      choice: _choice(kind),
      reset: (sort: MusicSort.name, only: const {}, genre: null, decade: null),
      toggles: const ['Favourites', 'Downloaded'],
      genres: genres,
      decades: kind == MusicKind.artists ? const [] : decades,
      onChanged: (c) {
        _choices[kind] = c;
        _settings?.setSortFor(_sortKey(kind), c.sort.name);
        _show(_view.kind == kind ? _view : _View.albums);
      },
    );
  }

  /// An artist (or anything without a page): plays it and opens Now
  /// Playing.
  Future<void> _play(MediaItem item) async {
    final music = HonuServices.maybeOf(context)?.music;
    if (music == null) return;
    try {
      final tracks = await _jf.tracks(item);
      if (tracks.isEmpty || !mounted) return;
      await music.play(_jf, tracks, from: item);
      if (mounted) openPhoneNowPlaying(context, music);
    } on JellyfinException {
      // Nothing plays; the shelf stays as it was.
    }
  }

  /// A song in the Songs list: the list plays from it.
  Future<void> _playSong(int i) async {
    final music = HonuServices.maybeOf(context)?.music;
    if (music == null) return;
    await music.play(_jf, _items, start: i);
    if (mounted) openPhoneNowPlaying(context, music);
  }

  /// Explore (as the desktop's): every album as an endless wall, following
  /// the Albums sort and filters.
  void _explore() {
    final c = _choice(MusicKind.albums);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: noSwipeBack,
        builder: (_) => ExplorePage.music(
          jellyfin: _jf,
          libraryId: widget.library.id,
          query: (
            sort: c.sort,
            favourites: c.only.contains('Favourites'),
            genre: c.genre,
            decade: c.decade,
          ),
          onOpen: _open,
        ),
      ),
    );
  }

  void _open(MediaItem item) => item.isAlbum || item.isPlaylist
      ? openPhoneAlbum(context, _jf, item)
      : item.isArtist
      ? openPhoneArtist(context, _jf, item)
      : _play(item);

  /// Holding an album or playlist: download it to this phone.
  void _hold(MediaItem item) => showPhoneAlbumMenu(context, _jf, item);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final kind = _view.kind;
    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.only(top: 8, bottom: 8),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    // ☰, Sort, Explore, and search at the top right, as
                    // the libraries have them.
                    child: PhoneSectionTop(
                      tools: [
                        // On For you and Playlists it filters albums
                        // (and shows them once chosen).
                        PhoneFilterButton(
                          on: filtersOn(_choice(kind ?? MusicKind.albums)),
                          onPressed: () => _openSort(kind ?? MusicKind.albums),
                        ),
                        PhoneExploreButton(onPressed: _explore),
                      ],
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Music',
                              style: HonuPhoneText.title.copyWith(
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                          PhoneIconButton(
                            icon: HonuIcons.search,
                            semanticLabel: 'Search music',
                            onPressed: () =>
                                openPhoneSearch(context, _jf, music: true),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // The desktop's views, in its pill.
                  PhoneTabsPill(
                    fill: true,
                    tabs: [for (final v in _View.values) (v.name, v.label)],
                    chosen: _view.name,
                    onChoose: (id) =>
                        _show(_View.values.firstWhere((v) => v.name == id)),
                  ),
                ],
              ),
            ),
          ),
          ...switch (_view) {
            _View.forYou => _forYou(c),
            _View.songs => [_songs(c)],
            _ => [_grid(c, round: _view == _View.artists)],
          },
          const SliverToBoxAdapter(child: SizedBox(height: 200)),
        ],
      ),
    );
  }

  Widget _empty(HonuColors c, String text) => _offline
      ? SliverToBoxAdapter(
          child: PhoneOffline(
            jellyfin: _jf,
            onRetry: () => _view == _View.forYou ? _load() : _show(_view),
          ),
        )
      : SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              text,
              style: HonuPhoneText.body.copyWith(color: c.textSecondary),
            ),
          ),
        );

  List<Widget> _forYou(HonuColors c) {
    final rows = _rows;
    if (rows != null && rows.isEmpty) {
      return [_empty(c, 'Nothing in ${widget.library.name} yet.')];
    }
    return [
      for (final (title, items) in rows ?? const <(String, List<MediaItem>)>[])
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PhoneHeading(title),
              SizedBox(
                height: 162,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (_, i) => PhoneMusicTile(
                    jellyfin: _jf,
                    item: items[i],
                    width: 112,
                    onTap: () => _open(items[i]),
                    onHold: () => _hold(items[i]),
                  ),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  /// Albums, artists (round) or playlists, three across.
  Widget _grid(HonuColors c, {required bool round}) {
    // Playlists start with a New playlist case (Figma M22a).
    final first = _view == _View.playlists ? 1 : 0;
    if (_total == 0 && first == 0) return _empty(c, 'Nothing here yet.');
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      sliver: SliverLayoutBuilder(
        builder: (context, box) {
          const gap = 12.0;
          final w = (box.crossAxisExtent - 2 * gap) / 3;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: gap,
              mainAxisSpacing: 16,
              mainAxisExtent: w + (round ? 30 : 50),
            ),
            itemCount: _items.length + first,
            itemBuilder: (context, i) {
              if (first == 1 && i == 0) return _newPlaylist(c, w);
              i -= first;
              if (i >= _items.length - 9) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _more());
              }
              final item = _items[i];
              return PhoneMusicTile(
                jellyfin: _jf,
                item: item,
                width: w,
                round: round,
                onTap: () => _open(item),
                onHold: item.isArtist ? null : () => _hold(item),
              );
            },
          );
        },
      ),
    );
  }

  Widget _newPlaylist(HonuColors c, double w) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () async {
      if (await showNewPlaylist(context, _jf) != null && mounted) {
        _show(_View.playlists);
      }
    },
    child: Column(
      children: [
        Container(
          width: w,
          height: w,
          decoration: BoxDecoration(
            color: c.surfaceGlass,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Center(
            child: HonuIcon(HonuIcons.plus, size: 28, color: c.textPrimary),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'New playlist',
          style: HonuPhoneText.body.copyWith(
            fontSize: 13,
            color: c.textPrimary,
          ),
        ),
      ],
    ),
  );

  /// Songs in the queue's rows: cover, name, artist and time.
  Widget _songs(HonuColors c) {
    if (_total == 0) return _empty(c, 'No songs yet.');
    return SliverList.builder(
      itemCount: _items.length,
      itemBuilder: (context, i) {
        if (i >= _items.length - 15) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _more());
        }
        final t = _items[i];
        final time = t.runtime;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _playSong(i),
          onLongPress: () =>
              showPhoneSongMenu(context, _jf, t, onPlayNow: () => _playSong(i)),
          child: Container(
            height: 60,
            margin: const EdgeInsets.symmetric(horizontal: 24),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.borderHairline)),
            ),
            child: Row(
              spacing: 12,
              children: [
                SizedBox.square(
                  dimension: 40,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: PhoneArt(
                      jellyfin: _jf,
                      item: t,
                      image: t.cover,
                      width: 40,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: HonuPhoneText.body.copyWith(
                          color: c.textPrimary,
                        ),
                      ),
                      if (t.artist != null)
                        Text(
                          HonuText.label(t.artist!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: HonuPhoneText.label.copyWith(
                            color: c.textTertiary,
                          ),
                        ),
                    ],
                  ),
                ),
                // Saving or saved: its mark, as the album page's.
                ListenableBuilder(
                  listenable: downloads,
                  builder: (context, _) => switch (downloads.of(t.id)) {
                    final d? => SizedBox.square(
                      dimension: 11,
                      child: DownloadMark(
                        progress: d.done ? 1 : d.progress ?? 0,
                        color: c.accentSage,
                      ),
                    ),
                    null => const SizedBox.shrink(),
                  },
                ),
                Text(
                  '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}',
                  style: HonuPhoneText.label.copyWith(color: c.textTertiary),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A square cover (a circle for an artist), its name and, for albums, the
/// artist under it.
class PhoneMusicTile extends StatelessWidget {
  const PhoneMusicTile({
    super.key,
    required this.jellyfin,
    required this.item,
    required this.width,
    required this.onTap,
    this.onHold,
    this.round = false,
  });
  final Jellyfin jellyfin;
  final MediaItem item;
  final double width;
  final VoidCallback onTap;
  final VoidCallback? onHold;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final art = PhoneArt(
      jellyfin: jellyfin,
      item: item,
      image: item.poster,
      width: width,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onHold,
      child: SizedBox(
        width: width,
        child: Column(
          spacing: 2,
          children: [
            SizedBox.square(
              dimension: width,
              child: round ? ClipOval(child: art) : art,
            ),
            const SizedBox(height: 6),
            Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: HonuPhoneText.body.copyWith(
                fontSize: 13,
                color: c.textPrimary,
              ),
            ),
            if (!round && item.artist != null)
              Text(
                item.artist!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: HonuPhoneText.label.copyWith(
                  letterSpacing: 0,
                  color: c.textTertiary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
