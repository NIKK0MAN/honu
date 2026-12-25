// Search (Figma 14, 18b): the field and on-screen keyboard on the left with
// recent searches below; results on the right as a Series row and a Films
// row. Shown under Home's nav bar when the search button is chosen.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../ui/blurhash.dart';
import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/media.dart';
import '../../ui/nav.dart';
import '../../ui/placeholders.dart';
import '../../ui/plastic.dart';
import '../../ui/pod_lane.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../onboarding/services.dart';
import '../music/album_menu.dart';
import '../music/music_view.dart';
import '../playback/item_menu.dart';

class SearchView extends StatefulWidget {
  const SearchView({
    super.key,
    required this.jellyfin,
    required this.onOpen,
    this.query,
  });

  final Jellyfin jellyfin;
  final ValueChanged<MediaItem> onOpen;

  /// Desktop (Figma D07): typed in the nav's field, so this shows only the
  /// results, full width under the nav. Null: the TV's field and keyboard.
  final String? query;

  @override
  State<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<SearchView> {
  Jellyfin get _jf => widget.jellyfin;
  String _query = '';
  List<MediaItem>? _results; // null: nothing searched yet

  /// The results area: the keyboard's Search key moves into it.
  final _resultsNode = FocusNode(canRequestFocus: false, skipTraversal: true);
  Timer? _debounce;
  int _asked = 0; // ignores answers to older queries
  bool _failed = false; // no answer: not the same as nothing found
  List<String> _recent = [];

  @override
  void initState() {
    super.initState();
    final store = HonuServices.maybeOf(context)?.store;
    if (store != null && _jf.userId != null) {
      _recent = store.recentSearches(_jf.userId!);
    }
    if (widget.query case final q?) _set(q);
  }

  @override
  void didUpdateWidget(SearchView old) {
    super.didUpdateWidget(old);
    if (widget.query case final q? when q != _query) _set(q);
  }

  @override
  void dispose() {
    _resultsNode.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _set(String q) {
    setState(() => _query = q);
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      _asked++; // an answer on its way is for the old words
      setState(() => _results = null);
      return;
    }
    // Wait for a pause in typing before asking the server.
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(q));
  }

  Future<void> _search(String q) async {
    final asked = ++_asked;
    try {
      final results = await _jf.search(q.trim());
      if (!mounted || asked != _asked) return;
      setState(() {
        _results = results;
        _failed = false;
      });
    } on JellyfinException {
      if (!mounted || asked != _asked) return;
      setState(() {
        _results = const [];
        _failed = true;
      });
    }
  }

  /// Opening a result remembers the search.
  void _open(MediaItem item) {
    final store = HonuServices.maybeOf(context)?.store;
    if (store != null && _jf.userId != null) {
      store.addRecentSearch(_jf.userId!, _query);
      setState(() => _recent = store.recentSearches(_jf.userId!));
    }
    widget.onOpen(item);
  }

  /// A song from the results: plays now (on the device with the music).
  void _playSong(MediaItem song) {
    final music = HonuServices.maybeOf(context)?.music;
    if (music == null) return;
    _remember();
    music.play(_jf, [song]);
  }

  void _remember() {
    final store = HonuServices.maybeOf(context)?.store;
    if (store != null && _jf.userId != null) {
      store.addRecentSearch(_jf.userId!, _query);
      setState(() => _recent = store.recentSearches(_jf.userId!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final results = _results;
    List<MediaItem> only(bool Function(MediaItem) test) =>
        results?.where(test).toList() ?? const [];
    final series = only((r) => r.isSeries);
    final films = only((r) => r.type == 'Movie' || r.isCollection);
    final albums = only((r) => r.isAlbum);
    final artists = only((r) => r.isArtist);
    final songs = only((r) => r.isTrack);
    final books = only((r) => r.isBook);
    Widget art(MediaItem of, (String, String, String)? image, int width) =>
        image == null
        ? ColoredBox(color: c.surfaceGlass)
        : HonuImage(
            url: _jf.imageUrl(image, maxWidth: width),
            headers: _jf.headers,
            width: width,
            blurHash: of.blurHash(image),
          );
    // Music and books as on their tabs, without the moving parts (no CD
    // sliding out, no widening).
    Widget square(MediaItem item, {String? subtitle, VoidCallback? onSelect}) =>
        HonuAlbum(
          width: 200,
          slideDisc: false,
          widen: false,
          title: item.name,
          subtitle: subtitle,
          art: art(item, item.cover, 400),
          onSelect: onSelect ?? () => _open(item),
        );
    String? seasons(MediaItem s) => s.childCount == null
        ? null
        : '${s.childCount} season${s.childCount == 1 ? '' : 's'}';
    // TV: the keyboard under the nav and as wide (its slab reaches 24 past
    // the keys; what's typed in a pill grown out of its top), the results ending as far from the right edge as the nav
    // starts from the left.
    return Padding(
      padding: const EdgeInsets.only(left: 120, top: 166, right: 96),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 92,
        children: [
          if (widget.query == null)
            SizedBox(
              width: _keysWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HonuKeyboard(
                    width: _keysWidth,
                    field: _Field(text: _query),
                    onKey: (k) => _set(_query + k),
                    onDelete: () => _set(
                      _query.isEmpty
                          ? ''
                          : _query.substring(0, _query.length - 1),
                    ),
                    onClear: () => _set(''),
                    action: 'Search',
                    onAction: () => _resultsNode
                        .traversalDescendants
                        .firstOrNull
                        ?.requestFocus(),
                  ),
                  if (_recent.isNotEmpty) ...[
                    const SizedBox(height: 40),
                    Text(
                      HonuText.label('Recent'),
                      style: HonuText.labelStyle.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final r in _recent)
                          HonuChip(
                            label: r,
                            selected: false,
                            onPressed: () => _set(r),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          Expanded(
            child: Focus(
              focusNode: _resultsNode,
              child: results == null
                  ? const SizedBox()
                  : _failed
                  ? Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: widget.query == null ? 160 : 40,
                        ),
                        child: HonuLoadFailed(
                          title: 'Couldn’t search',
                          onRetry: () => _search(_query),
                        ),
                      ),
                    )
                  : results.isEmpty
                  ? Padding(
                      padding: EdgeInsets.only(
                        top: widget.query == null ? 220 : 40,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 16,
                        children: [
                          Text(
                            'Nothing for “${_query.trim()}”',
                            style: HonuText.heading.copyWith(
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            'Check the spelling, or try fewer letters.',
                            style: HonuText.body.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    )
                  // Up to six rows: they scroll (clear of the mini player).
                  : SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: laneRoom),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 48,
                        children: [
                          if (series.isNotEmpty)
                            _ResultRow(
                              title: 'TV shows',
                              children: [
                                for (final s in series)
                                  ItemMenu(
                                    jellyfin: _jf,
                                    item: s,
                                    onOpen: _open,
                                    onChanged: () => setState(() {}),
                                    child: HonuWideTile(
                                      width: 380,
                                      title: s.title,
                                      subtitle: seasons(s),
                                      art: art(
                                        s,
                                        s.wideImage ?? s.backdrop,
                                        760,
                                      ),
                                      onSelect: () => _open(s),
                                    ),
                                  ),
                              ],
                            ),
                          if (films.isNotEmpty)
                            _ResultRow(
                              title: 'Movies',
                              children: [
                                for (final f in films)
                                  ItemMenu(
                                    jellyfin: _jf,
                                    item: f,
                                    onOpen: _open,
                                    onChanged: () => setState(() {}),
                                    child: HonuPoster(
                                      width: 180,
                                      title: f.title,
                                      subtitle: f.years,
                                      art: art(f, f.poster, 360),
                                      onSelect: () => _open(f),
                                    ),
                                  ),
                              ],
                            ),
                          if (albums.isNotEmpty)
                            _ResultRow(
                              title: 'Albums',
                              children: [
                                for (final a in albums)
                                  AlbumMenu(
                                    jellyfin: _jf,
                                    album: a,
                                    child: square(a, subtitle: a.artist),
                                  ),
                              ],
                            ),
                          if (artists.isNotEmpty)
                            _ResultRow(
                              title: 'Artists',
                              children: [
                                for (final a in artists)
                                  ArtistTile(
                                    size: 200,
                                    name: a.name,
                                    art: a.cover == null
                                        ? ProfileTone(name: a.name)
                                        : art(a, a.cover, 400),
                                    onSelect: () => _open(a),
                                  ),
                              ],
                            ),
                          if (songs.isNotEmpty)
                            _ResultRow(
                              title: 'Songs',
                              children: [
                                for (final s in songs)
                                  square(
                                    s,
                                    subtitle: s.artist,
                                    // A song plays (from search, on its own).
                                    onSelect: () => _playSong(s),
                                  ),
                              ],
                            ),
                          if (books.isNotEmpty)
                            _ResultRow(
                              title: 'Books',
                              children: [
                                for (final b in books)
                                  HonuPoster(
                                    width: 180,
                                    title: b.name,
                                    subtitle: b.author,
                                    art: art(b, b.cover, 360),
                                    onSelect: () => _open(b),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The search field, in the pill on top of the keyboard: what's been
/// typed, with a caret.
class _Field extends StatelessWidget {
  const _Field({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return PlasticFace(
      focused: false,
      radius: HonuRadius.pill,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          spacing: 12,
          children: [
            HonuIcon(HonuIcons.search, size: 20, color: c.textSecondary),
            // The caret sits right after the text (2 px), as on sign-in.
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  Flexible(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HonuText.body.copyWith(color: c.textPrimary),
                    ),
                  ),
                  Container(width: 2, height: 28, color: c.accentSage),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The TV nav's width (Home to Search), less the slab's 24 each side.
const _keysWidth = 640.0 - 48;

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  // A tile only scrolls its own row; moving between rows (TV) brings the
  // row into view in the results list.
  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (on) {
      if (on) {
        Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        );
      }
    },
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 20,
      children: [
        Text(
          HonuText.label(title),
          style: HonuText.labelStyle.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          // Clipped: scrolled tiles mustn't slide under the keyboard.
          padding: const EdgeInsets.only(right: 96, top: 6, bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 20,
            children: children,
          ),
        ),
      ],
    ),
  );
}
