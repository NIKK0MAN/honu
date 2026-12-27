// Phone Search (Figma M13), from Home's search button: the search bar
// (desktop style, its cross closes) at the top, the phone's own keyboard, and the results in rows
// (artists, movies and shows, albums, songs, books). Recent searches show
// before anything is typed.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../features/open_page.dart';
import '../features/home/signed_in.dart' show HomePlace;
import '../ui/layout.dart' show phoneLayout;
import '../ui/reload_on_save.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../features/onboarding/services.dart';
import '../ui/nav.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_album.dart';
import 'phone_artist.dart';
import 'phone_song_menu.dart';
import 'phone_details.dart';
import 'phone_menu.dart';
import 'phone_now_playing.dart';
import 'phone_ui.dart';

/// Fades in with the search bar open and the keyboard up. [music]: from
/// the Music page, only artists, albums and songs.
/// [place]: Home's, so what's typed is still there when a computer's window
/// gets wide (the search is part of Home there).
void openPhoneSearch(
  BuildContext context,
  Jellyfin jf, {
  bool music = false,
  HomePlace? place,
}) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 250),
    reverseTransitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (_, _, _) => phoneLayout
        ? PhoneSearch(jellyfin: jf, music: music, place: place)
        : const GonePage(),
    transitionsBuilder: (_, a, _, child) =>
        FadeTransition(opacity: a, child: child),
  ),
);

class PhoneSearch extends StatefulWidget {
  const PhoneSearch({
    super.key,
    required this.jellyfin,
    this.music = false,
    this.place,
  });
  final Jellyfin jellyfin;
  final bool music;
  final HomePlace? place;

  @override
  State<PhoneSearch> createState() => _PhoneSearchState();
}

class _PhoneSearchState extends State<PhoneSearch> with ReloadOnSave {
  // Results showing: asked again, so a renamed thing reads right.
  @override
  void reloadSaved() {
    if (_results != null && _field.text.trim().isNotEmpty) _search(_field.text);
  }

  Jellyfin get _jf => widget.jellyfin;
  final _field = TextEditingController();
  List<MediaItem>? _results; // null: nothing searched yet
  Timer? _debounce;
  int _asked = 0; // ignores answers to older queries
  bool _failed = false; // no answer: not the same as nothing found
  List<String> _recent = [];
  // Open from the start, the keyboard up at once. False while it shrinks
  // away on close.
  bool _barOpen = true;

  @override
  void initState() {
    super.initState();
    final store = HonuServices.maybeOf(context)?.store;
    if (store != null && _jf.userId != null) {
      _recent = store.recentSearches(_jf.userId!);
    }
    if (widget.place?.search case final typed? when typed.isNotEmpty) {
      _field.text = typed;
      _search(typed);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    // (Not when the window got wide: Home's search has it now.)
    if (phoneLayout) widget.place?.search = '';
    _field.dispose();
    super.dispose();
  }

  void _set(String q) {
    _debounce?.cancel();
    widget.place?.search = q;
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

  void _useRecent(String r) {
    _field.value = TextEditingValue(
      text: r,
      selection: TextSelection.collapsed(offset: r.length),
    );
    _set(r);
  }

  /// Choosing a result remembers the search.
  void _remember() {
    final store = HonuServices.maybeOf(context)?.store;
    if (store != null && _jf.userId != null) {
      store.addRecentSearch(_jf.userId!, _field.text.trim());
      setState(() => _recent = store.recentSearches(_jf.userId!));
    }
  }

  void _open(MediaItem item) {
    _remember();
    openPhoneItem(context, _jf, item);
  }

  /// Plays a song (or all of an album or artist) and opens Now Playing.
  Future<void> _play(MediaItem item) async {
    final music = HonuServices.maybeOf(context)?.music;
    if (music == null) return;
    _remember();
    try {
      final tracks = item.isTrack
          ? [item]
          : item.isArtist
          ? await _jf.artistSongs(item.id)
          : await _jf.tracks(item);
      if (tracks.isEmpty || !mounted) return;
      await music.play(
        _jf,
        tracks,
        from: item.isTrack ? null : item,
        wait: false,
      );
      if (mounted) openPhoneNowPlaying(context, music);
    } on JellyfinException {
      // Nothing plays; the results stay.
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final results = _results;
    List<MediaItem> only(bool Function(MediaItem) test) =>
        results?.where(test).toList() ?? const [];
    final rows =
        <(String, List<MediaItem>)>[
          ('Artists', only((r) => r.isArtist)),
          (
            'Movies and shows',
            only((r) => r.isSeries || r.type == 'Movie' || r.isCollection),
          ),
          ('Albums', only((r) => r.isAlbum)),
          ('Songs', only((r) => r.isTrack)),
          ('Books', only((r) => r.isBook)),
        ].where(
          (r) =>
              r.$2.isNotEmpty &&
              (!widget.music ||
                  const {'Artists', 'Albums', 'Songs'}.contains(r.$1)),
        );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: PhoneSearchBar(
                controller: _field,
                open: _barOpen,
                onOpen: () => setState(() => _barOpen = true),
                onClose: () {
                  setState(() => _barOpen = false);
                  Navigator.of(context).pop();
                },
                onChanged: _set,
                onSubmitted: (q) {
                  _debounce?.cancel();
                  if (q.trim().isNotEmpty) _search(q);
                },
              ),
            ),
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.only(
                  top: 24,
                  bottom: phoneBottomRoom(context, pod: false),
                ),
                children: [
                  if (results == null && _recent.isNotEmpty)
                    _Section(
                      title: 'Recent',
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final r in _recent)
                              PhoneChip(
                                label: r,
                                onPressed: () => _useRecent(r),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (results != null && results.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 8,
                        children: [
                          Text(
                            _failed
                                ? 'Couldn’t search'
                                : 'Nothing for “${_field.text.trim()}”',
                            style: HonuPhoneText.title.copyWith(
                              fontSize: 22,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            !_failed
                                ? 'Check the spelling, or try fewer letters.'
                                : _jf.reachable.value
                                ? 'The server didn’t answer.'
                                : 'You’re offline. Search needs your server.',
                            style: HonuPhoneText.body.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                          if (_failed)
                            PhoneChip(
                              label: 'Try again',
                              control: true,
                              onPressed: () => _search(_field.text),
                            ),
                        ],
                      ),
                    ),
                  for (final (title, items) in rows)
                    _Section(
                      title: title,
                      child: _Row(
                        // Circles 88 across, the rest 76-wide art.
                        height: switch (title) {
                          'Artists' => 88 + 34,
                          'Albums' || 'Songs' => 88 + 52,
                          _ => 114 + (title == 'Books' ? 52 : 34),
                        },
                        children: [
                          for (final item in items)
                            _Result(
                              jellyfin: _jf,
                              item: item,
                              onTap: item.isAlbum
                                  ? () {
                                      _remember();
                                      openPhoneAlbum(context, _jf, item);
                                    }
                                  : item.isArtist
                                  ? () {
                                      _remember();
                                      openPhoneArtist(context, _jf, item);
                                    }
                                  : item.isTrack
                                  ? () => _play(item)
                                  : () => _open(item),
                              onHold: item.isTrack
                                  ? () => showPhoneSongMenu(
                                      context,
                                      _jf,
                                      item,
                                      onPlayNow: () => _play(item),
                                    )
                                  : () => showPhoneHoldMenu(context, _jf, item),
                            ),
                        ],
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

/// A small capital label over a row, 28 below the row before.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            HonuText.label(title),
            style: HonuPhoneText.label.copyWith(
              color: context.colors.textTertiary,
            ),
          ),
        ),
        child,
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.height, required this.children});
  final double height;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) const SizedBox(width: 12),
          child,
        ],
      ],
    ),
  );
}

/// One result: an artist's circle, an album's or song's square, or a
/// poster; its name (and who made it) under it.
class _Result extends StatelessWidget {
  const _Result({
    required this.jellyfin,
    required this.item,
    required this.onTap,
    this.onHold,
  });
  final Jellyfin jellyfin;
  final MediaItem item;
  final VoidCallback onTap;
  final VoidCallback? onHold;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final square = item.isArtist || item.isAlbum || item.isTrack;
    final width = square ? 88.0 : 76.0;
    final sub = item.isAlbum || item.isTrack
        ? item.artist
        : item.isBook
        ? item.author
        : null;
    Widget art = SizedBox(
      width: width,
      height: square ? width : width * 1.5,
      // An artist without a picture: a tone from their name, as on the TV.
      child: item.isArtist && item.cover == null
          ? ProfileTone(name: item.name)
          : PhoneArt(
              jellyfin: jellyfin,
              item: item,
              image: square ? item.cover : item.poster,
              width: width,
            ),
    );
    if (item.isArtist) {
      art = PhoneArtRim(round: true, child: ClipOval(child: art));
    }
    return PhoneTap(
      look: PhoneLook.art,
      label: spokenItem(item, item.isBook ? item.author : null),
      onTap: onTap,
      onHold: onHold,
      actions: item.isTrack
          ? addToQueueAction(context, jellyfin, item)
          : const {},
      child: SizedBox(
        width: item.isArtist ? width + 12 : width,
        child: Column(
          spacing: 2,
          children: [
            art,
            const SizedBox(height: 6),
            Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: HonuPhoneText.body.copyWith(
                fontSize: 13,
                color: c.textPrimary,
              ),
            ),
            if (sub != null)
              Text(
                sub,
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
      ),
    );
  }
}
