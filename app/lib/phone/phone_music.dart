// Phone Music: the desktop's views in its pill (For you, Albums, Artists,
// Playlists, Songs). For you (Figma M06): Recently played, Recently added,
// Your playlists and Something different as rows of square covers. Albums,
// artists and playlists as grids, songs as a list; albums, artists and
// songs with the Sort chip, as the libraries have it.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ui/reload_on_save.dart';
import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/session/settings.dart';
import '../features/library/explore_page.dart';
import '../features/music/playlist_makers.dart';
import '../features/music/new_playlist.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/pod.dart' show PodFade, artAccent;
import '../ui/layout.dart' show showMusicAlbums;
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
    show PhoneExploreButton, PhoneFilterButton, PhoneNavButton, PhoneSectionTop;
import 'phone_downloads.dart' show OfflineDim, PhoneOffline, PhoneOfflineChip;
import 'phone_home.dart' show PhonePresence;
import '../features/social/presence.dart' show Presence, PresenceState;
import '../features/social/social.dart';
import 'phone_ui.dart';

enum _View {
  forYou('For you', HonuIcons.spark),
  albums('Albums', HonuIcons.album),
  artists('Artists', HonuIcons.artist),
  playlists('Playlists', HonuIcons.playlist),
  songs('Songs', HonuIcons.song);

  const _View(this.label, this.icon);
  final String label;

  /// On the bottom bar in Music mode.
  final HonuIcons icon;

  MusicKind? get kind => switch (this) {
    albums => MusicKind.albums,
    artists => MusicKind.artists,
    songs => MusicKind.songs,
    _ => null,
  };
}

/// Music's views as Music mode's bottom bar shows them: label, icon.
final phoneMusicTabs = [for (final v in _View.values) (v.label, v.icon)];

class PhoneMusic extends StatefulWidget {
  const PhoneMusic({
    super.key,
    required this.jellyfin,
    required this.library,
    this.view,
    this.musicMode = false,
  });
  final Jellyfin jellyfin;
  final Library library;

  /// The view shown (its place in [phoneMusicTabs]), shared with Music
  /// mode's bottom bar so either can change it.
  final ValueNotifier<int>? view;

  /// Music mode: the bottom bar has the views, so no pill here.
  final bool musicMode;

  @override
  State<PhoneMusic> createState() => _PhoneMusicState();
}

class _PhoneMusicState extends State<PhoneMusic>
    with SingleTickerProviderStateMixin, ReloadOnSave {
  @override
  void reloadSaved() => _refresh();

  Jellyfin get _jf => widget.jellyfin;
  List<(String, List<MediaItem>)>? _rows;
  _View _view = _View.forYou;

  // The chosen list, a page at a time (as the desktop's).
  List<MediaItem> _items = [];
  int? _total;
  bool _loading = false, _end = true;

  /// The shelves or the list's first page didn't load; [_offline]: the
  /// server wasn't reached.
  bool _failed = false, _offline = false;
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
    showMusicAlbums.addListener(_albums);
    widget.view?.addListener(_follow);
    _follow();
  }

  @override
  void dispose() {
    showMusicAlbums.removeListener(_albums);
    widget.view?.removeListener(_follow);
    _scroll.dispose();
    _search.dispose();
    _roomWait?.cancel();
    _room.dispose();
    super.dispose();
  }

  // Music mode: friends and you top right, as on Home.
  final _scroll = ScrollController();
  final _presence = GlobalKey<PresenceState>();
  final _search = TextEditingController();

  /// Your status pod (or a friend's) is open: the page under it waits.
  bool _pod = false;

  /// ☰, Sort and Explore are hidden: from the pod opening until it has
  /// fully closed (the avatar back in its place), so they never show
  /// beside a pod on its way out.
  bool _buttonsHidden = false;

  /// Music mode: the room made under the open pod (0 to 1), so the search
  /// bar and the page below move down clear of it rather than sit under
  /// it. It opens as the avatar travels to the pod (its time and curve)
  /// and closes once the pill has faded, the same motion backwards.
  late final _room = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );
  late final _roomCurve = CurvedAnimation(
    parent: _room,
    curve: Curves.easeInOutCubic,
  );
  Timer? _roomWait;

  /// Where the open pod ends, down Presence's canvas (as laid out).
  double _podBottom = Presence.podTop + 150;

  void _podChanged(bool open) {
    setState(() {
      _pod = open;
      if (open) _buttonsHidden = true;
    });
    _roomWait?.cancel();
    if (open) {
      _room.forward();
    } else {
      _roomWait = Timer(PodFade.time, _room.reverse);
    }
  }

  void _podClosed() => setState(() => _buttonsHidden = false);

  /// The pod went with the avatars (Music mode off, or offline) before it
  /// could close: the page as if it had.
  void _podDropped() {
    _roomWait?.cancel();
    _room.value = 0;
    setState(() => _pod = _buttonsHidden = false);
  }

  /// The room the open pod needs above the search bar, on the screen.
  double _roomNeeded(BuildContext context) {
    final rowTop = MediaQuery.paddingOf(context).top + 8;
    final bottom = PhonePresence.screenY(context, rowTop, _podBottom);
    final search = rowTop + phoneControl + 16;
    return (bottom + 16 - search).clamp(0.0, double.infinity);
  }

  /// The bottom bar chose a view.
  void _follow() {
    final v = _View.values[widget.view?.value ?? 0];
    if (v != _view) _show(v);
  }

  void _albums() => _show(_View.albums);

  /// Something saved (a playlist, a song's details): For you's rows and
  /// the list showing, again in place, so the scroll stays.
  void _refresh() {
    _load();
    final gen = _generation;
    // Playlists: the whole list (a new one shows); the rest: what's here.
    (_view == _View.playlists ? _jf.playlists() : freshCopies(_jf, _items))
        .then((fresh) {
          if (mounted && gen == _generation) setState(() => _items = fresh);
        }, onError: (Object _) {});
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = _offline = false);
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
      // Shelves already here stay.
      if (mounted && (_rows?.isEmpty ?? true)) {
        setState(() {
          _rows = const [];
          _failed = true;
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
      _failed = _offline = false;
      _generation++;
    });
    widget.view?.value = view.index; // after: [_follow] hears it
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
        // Further down: asked again on the next scroll.
        if (_items.isEmpty) {
          setState(() {
            _total ??= 0;
            _end = true;
            _failed = true;
            _offline = PhoneOffline.means(e);
          });
        }
      }
    } finally {
      if (gen == _generation) _loading = false;
    }
  }

  Future<void> _openSort(MusicKind kind) async {
    await showPhoneSortSheet<MusicSort>(
      context,
      eyebrow: _view.kind == null ? _View.albums.label : _view.label,
      sorts: {for (final s in MusicSort.forKind(kind)) s: s.label},
      choice: _choice(kind),
      reset: (sort: MusicSort.name, only: const {}, genre: null, decade: null),
      toggles: const ['Favourites', 'Downloaded'],
      genres: _jf.genres(widget.library.id),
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
      await music.play(_jf, tracks, from: item, wait: false);
      if (mounted) openPhoneNowPlaying(context, music);
    } on JellyfinException {
      // Nothing plays; the shelf stays as it was.
    }
  }

  /// A song in the Songs list: the list plays from it.
  Future<void> _playSong(List<MediaItem> items, int i) async {
    final music = HonuServices.maybeOf(context)?.music;
    if (music == null) return;
    await music.play(_jf, items, start: i, wait: false);
    if (mounted) openPhoneNowPlaying(context, music);
  }

  /// Explore (as the desktop's): every album as an endless wall, following
  /// the Albums sort and filters.
  void _explore() {
    final c = _choice(MusicKind.albums);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: noSwipeBack,
        builder: (context) => ExplorePage.music(
          jellyfin: _jf,
          libraryId: widget.library.id,
          query: (
            sort: c.sort,
            favourites: c.only.contains('Favourites'),
            genre: c.genre,
            decade: c.decade,
          ),
          onOpen: (a) => openPhoneAlbum(context, _jf, a),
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

  /// Album or playlist cases, three across.
  Widget _cases(
    List<MediaItem> items,
    void Function(MediaItem) onTap, {
    bool round = false,
  }) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
    sliver: SliverLayoutBuilder(
      builder: (context, box) {
        const gap = 12.0;
        final n = phoneAcross(context);
        final w = (box.crossAxisExtent - (n - 1) * gap) / n;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: n,
            crossAxisSpacing: gap,
            mainAxisSpacing: 16,
            mainAxisExtent:
                w + textRoom(context, (round ? 30 : 50) + phoneTitleLine),
          ),
          itemCount: items.length,
          itemBuilder: (context, i) => PhoneMusicTile(
            jellyfin: _jf,
            item: items[i],
            width: w,
            round: round,
            onTap: () => onTap(items[i]),
          ),
        );
      },
    ),
  );

  /// Offline (Figma M25b): one list, no views. Albums and playlists on
  /// this phone first, then the rest as last loaded, dimmed.
  List<Widget> _offlineSlivers() {
    final saved = [for (final s in downloads.shelf('music')) s.item];
    final seen = {for (final i in saved) i.id};
    final rest = [
      for (final i in [
        for (final (_, items) in _rows ?? const <(String, List<MediaItem>)>[])
          ...items,
        ..._items,
      ])
        if ((i.isAlbum || i.isPlaylist) && seen.add(i.id) && !downloads.has(i))
          i,
    ];
    if (saved.isEmpty && rest.isEmpty) {
      return [SliverToBoxAdapter(child: PhoneOffline(jellyfin: _jf))];
    }
    return [
      if (saved.isNotEmpty) ...[
        const SliverToBoxAdapter(child: PhoneHeading('Downloaded')),
        _cases(saved, (item) => openPhoneAlbum(context, _jf, item)),
      ],
      if (rest.isNotEmpty) ...[
        const SliverToBoxAdapter(child: PhoneHeading('Not downloaded')),
        _cases(rest, _open),
      ],
    ];
  }

  /// Offline in Music mode: only what's on this phone, in the view chosen
  /// on the bottom bar.
  List<Widget> _savedSlivers(HonuColors c) {
    final saved = [for (final s in downloads.shelf('music')) s.item];
    final songs = [
      for (final d in downloads.all)
        if (d.done && d.item.isTrack) d.item,
    ];
    final items = switch (_view) {
      _View.albums => [
        for (final i in saved)
          if (i.isAlbum) i,
      ],
      _View.playlists => [
        for (final i in saved)
          if (i.isPlaylist) i,
      ],
      _View.artists => {
        for (final s in songs)
          if (s.artistRef case final a?)
            a.id: MediaItem({
              'Id': a.id,
              'Type': 'MusicArtist',
              'Name': a.name,
            }),
      }.values.toList(),
      _ => songs,
    };
    if (items.isEmpty) {
      return [SliverToBoxAdapter(child: PhoneOffline(jellyfin: _jf))];
    }
    return [
      const SliverToBoxAdapter(child: PhoneHeading('Downloaded')),
      if (_view == _View.songs)
        _songList(c, items)
      else
        _cases(items, _open, round: _view == _View.artists),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _jf.reachable,
    // Offline the page is the downloads; online each row marks its own.
    builder: (context, _) => ListenableBuilder(
      listenable: _jf.reachable.value ? Listenable.merge(const []) : downloads,
      builder: (context, _) => _page(context, online: _jf.reachable.value),
    ),
  );

  Widget _page(BuildContext context, {required bool online}) {
    // One shape in and out of Music mode, so the list (and its scroll)
    // stays the same one when the mode changes.
    final page = _list(context, online: online);
    final rowTop = MediaQuery.paddingOf(context).top + 8;
    final social = widget.musicMode && online ? Social.current : null;
    if (social == null && (_pod || _buttonsHidden || _room.value > 0)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _podDropped();
      });
    }
    return Stack(
      children: [
        page,
        if (social != null)
          // Scrolls away with the page's top.
          AnimatedBuilder(
            animation: _scroll,
            builder: (context, _) {
              final off = _scroll.hasClients ? _scroll.offset : 0.0;
              return Stack(
                children: [
                  // A tap or scroll below the open pod closes it.
                  if (_pod)
                    Positioned.fill(
                      top: PhonePresence.below(context, rowTop) - off,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _presence.currentState?.back(),
                        onVerticalDragStart: (_) =>
                            _presence.currentState?.back(),
                      ),
                    ),
                  PhonePresence.at(
                    context,
                    jellyfin: _jf,
                    social: social,
                    key: _presence,
                    rowTop: rowTop - off,
                    onPodChanged: _podChanged,
                    onPodClosed: _podClosed,
                    onPodBottom: (y) {
                      if (y != _podBottom) setState(() => _podBottom = y);
                    },
                  ),
                ],
              );
            },
          ),
      ],
    );
  }

  /// Music mode's top (every view): ☰, Sort and Explore on the left (the
  /// avatars top right, over the page), search open across the page under
  /// them, where the views' pill was; no title. Offline: ☰ and the Offline
  /// pill.
  Widget _modeTop(HonuColors c, {required bool online}) {
    final kind = _view.kind;
    if (!online) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(
          children: [
            const PhoneNavButton(),
            const Spacer(),
            SizedBox(
              width: 3 * phoneControl,
              child: PhoneOfflineChip(jellyfin: _jf),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        spacing: 16,
        children: [
          // The open pod covers them, as Home's ☰; they come back once
          // it has fully closed.
          IgnorePointer(
            ignoring: _buttonsHidden,
            child: AnimatedOpacity(
              opacity: _buttonsHidden ? 0 : 1,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              child: SizedBox(
                height: PhoneSearchBar.height,
                child: Row(
                  spacing: 10,
                  children: [
                    const PhoneNavButton(),
                    PhoneButtonGroup(
                      children: [
                        PhoneFilterButton(
                          on: filtersOn(_choice(kind ?? MusicKind.albums)),
                          onPressed: () => _openSort(kind ?? MusicKind.albums),
                        ),
                        PhoneExploreButton(onPressed: _explore),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Search as the ☰ menu has it: tapped, music search opens. It
          // and the page under it make way for the open pod.
          AnimatedBuilder(
            animation: _roomCurve,
            builder: (context, bar) => Padding(
              padding: EdgeInsets.only(
                top: _roomCurve.value * _roomNeeded(context),
              ),
              child: bar,
            ),
            child: PhoneTap(
              label: 'Search',
              onTap: () => openPhoneSearch(context, _jf, music: true),
              child: AbsorbPointer(
                child: PhoneSearchBar(
                  controller: _search,
                  open: true,
                  autofocus: false,
                  closable: false,
                  onOpen: () {},
                  onClose: () {},
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(BuildContext context, {required bool online}) {
    final c = context.colors;
    final kind = _view.kind;
    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        controller: _scroll,
        physics: _pod ? const NeverScrollableScrollPhysics() : null,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.only(top: 8, bottom: 8),
            sliver: SliverToBoxAdapter(
              child: widget.musicMode
                  ? _modeTop(c, online: online)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 16,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          // ☰, Sort, Explore, and search at the top right, as
                          // the libraries have them.
                          child: PhoneSectionTop(
                            jellyfin: _jf,
                            title: Text(
                              'Music',
                              style: HonuPhoneText.title.copyWith(
                                color: c.textPrimary,
                              ),
                            ),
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
                                PhoneButtonGroup(
                                  children: [
                                    // On For you and Playlists it filters
                                    // albums (and shows them once chosen).
                                    PhoneFilterButton(
                                      on: filtersOn(
                                        _choice(kind ?? MusicKind.albums),
                                      ),
                                      onPressed: () =>
                                          _openSort(kind ?? MusicKind.albums),
                                    ),
                                    PhoneExploreButton(onPressed: _explore),
                                    PhoneIconButton(
                                      icon: HonuIcons.search,
                                      semanticLabel: 'Search music',
                                      onPressed: () => openPhoneSearch(
                                        context,
                                        _jf,
                                        music: true,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        // The desktop's views, in its pill; not offline (M25b).
                        if (online)
                          PhoneTabsPill(
                            fill: true,
                            tabs: [
                              for (final v in _View.values) (v.name, v.label),
                            ],
                            chosen: _view.name,
                            onChoose: (id) => _show(
                              _View.values.firstWhere((v) => v.name == id),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
          ...switch (_view) {
            // 12 more, so "Downloaded" sits where it does on the libraries.
            _ when !online => [
              const SliverToBoxAdapter(child: SizedBox(height: 12)),
              if (widget.musicMode && _view != _View.forYou)
                ..._savedSlivers(c)
              else
                ..._offlineSlivers(),
            ],
            _View.forYou => _forYou(c),
            _View.songs => [_songs(c)],
            _ => [_grid(c, round: _view == _View.artists)],
          },
          const SliverToBoxAdapter(child: PhoneShellRoom()),
        ],
      ),
    );
  }

  Widget _empty(HonuColors c, String text) {
    final kind = _view.kind;
    final filtered = kind != null && filtersOn(_choice(kind)) > 0;
    return SliverToBoxAdapter(
      child: _offline
          ? PhoneOffline(jellyfin: _jf)
          : _failed
          ? PhoneOffline(
              jellyfin: _jf,
              text: 'The server answered, but not with this.',
              onRetry: _view == _View.forYou ? _load : () => _show(_view),
            )
          : Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  Text(
                    filtered ? 'Nothing matches these filters.' : text,
                    style: HonuPhoneText.body.copyWith(color: c.textSecondary),
                  ),
                  if (filtered)
                    PhoneChip(
                      label: 'Clear filters',
                      control: true,
                      onPressed: () {
                        _choices[kind] = (
                          sort: _choice(kind).sort,
                          only: const {},
                          genre: null,
                          decade: null,
                        );
                        _show(_view);
                      },
                    ),
                ],
              ),
            ),
    );
  }

  List<Widget> _forYou(HonuColors c) {
    final rows = _rows;
    if (rows != null && rows.isEmpty) {
      return [_empty(c, 'Nothing in ${widget.library.name} yet.')];
    }
    return [
      for (final (i, (title, items))
          in (rows ?? const <(String, List<MediaItem>)>[]).indexed)
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The first starts where the other views' cases do.
              PhoneHeading(title, top: i == 0 ? 12 : 28),
              SizedBox(
                height:
                    phoneTile(context, 112) +
                    8 +
                    textRoom(context, 42 + phoneTitleLine),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (_, i) => PhoneMusicTile(
                    jellyfin: _jf,
                    item: items[i],
                    width: phoneTile(context, 112),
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
    if (_failed || (_total == 0 && first == 0)) {
      return _empty(c, 'Nothing here yet.');
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      sliver: SliverLayoutBuilder(
        builder: (context, box) {
          const gap = 12.0;
          final n = phoneAcross(context);
          final w = (box.crossAxisExtent - (n - 1) * gap) / n;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: n,
              crossAxisSpacing: gap,
              mainAxisSpacing: 16,
              mainAxisExtent:
                  w + textRoom(context, (round ? 30 : 50) + phoneTitleLine),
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

  Widget _newPlaylist(HonuColors c, double w) => PhoneTap(
    look: PhoneLook.art,
    label: 'New playlist',
    onTap: () async {
      final id = await showNewPlaylist(context, _jf);
      if (id == null || !mounted) return;
      _show(_View.playlists);
      // Its new, empty page (Figma M22f).
      try {
        final made = await _jf.item(id);
        if (mounted) openPhoneAlbum(context, _jf, made);
      } on JellyfinException {
        // Made; it's in the list when that loads.
      }
    },
    child: Column(
      children: [
        PhoneArtRim(
          child: Container(
            width: w,
            height: w,
            decoration: BoxDecoration(color: c.surfaceGlass),
            child: Center(
              child: HonuIcon(HonuIcons.plus, size: 28, color: c.textPrimary),
            ),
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
    return _songList(c, _items);
  }

  Widget _songList(HonuColors c, List<MediaItem> items) {
    return SliverList.builder(
      itemCount: items.length,
      itemBuilder: (context, i) {
        if (identical(items, _items) && i >= items.length - 15) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _more());
        }
        final t = items[i];
        void menu() => showPhoneSongMenu(
          context,
          _jf,
          t,
          onPlayNow: () => _playSong(items, i),
        );
        return OfflineDim(
          jellyfin: _jf,
          item: t,
          child: PhoneSwipeToQueue(
            jf: _jf,
            track: t,
            color: artAccent(context, blurHashColour(t.artBlurHash)),
            // Saving or saved: its mark, as the album page's.
            child: ListenableBuilder(
              listenable: downloads,
              builder: (context, _) => PhoneQueueRow(
                track: t,
                jf: _jf,
                onTap: () => _playSong(items, i),
                onMore: menu,
                onHold: menu,
                actions: addToQueueAction(context, _jf, t),
                quiet: c.textTertiary,
                saved: downloads.of(t.id),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A square cover (a circle for an artist), its name and, for albums, the
/// artist under it (for playlists, who made it).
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
    return OfflineDim(jellyfin: jellyfin, item: item, child: _body(c, art));
  }

  Widget _body(HonuColors c, Widget art) {
    return PhoneTap(
      look: PhoneLook.art,
      label: spokenItem(item),
      onTap: onTap,
      onHold: onHold,
      child: SizedBox(
        width: width,
        child: Column(
          spacing: 2,
          children: [
            SizedBox.square(
              dimension: width,
              child: round
                  ? PhoneArtRim(round: true, child: ClipOval(child: art))
                  : art,
            ),
            const SizedBox(height: 6),
            Text(
              item.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: HonuPhoneText.body.copyWith(
                fontSize: 13,
                color: c.textPrimary,
              ),
            ),
            // An album's artist; a playlist's maker (Honu Social).
            PlaylistMakersBuilder(
              jellyfin: jellyfin,
              item: item,
              builder: (context, makers) {
                final under = item.isPlaylist ? makers?.line : item.artist;
                return round || under == null
                    ? const SizedBox.shrink()
                    : Text(
                        under,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: HonuPhoneText.label.copyWith(
                          letterSpacing: 0,
                          color: c.textTertiary,
                        ),
                      );
              },
            ),
          ],
        ),
      ),
    );
  }
}
