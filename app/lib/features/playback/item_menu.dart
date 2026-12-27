// The context menu for a film, series or episode (Figma 05c), on X (or M)
// from any tile: Play (or Resume), Mark as watched, Favourites, Details.
// Shortcut: the Playback part of 05c (version, audio, subtitles for this
// title) and Add to playlist aren't built yet.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../ui/blurhash.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart' show canDownload;
import '../../ui/pod.dart';
import '../../ui/reload_on_save.dart' show userDataChanged;
import '../../ui/sheet.dart';
import '../downloads/download_parts.dart' show downloadChoice;
import 'play.dart';

/// Gives [child] (a tile) the context menu for [item] on X.
class ItemMenu extends StatelessWidget {
  const ItemMenu({
    super.key,
    required this.jellyfin,
    required this.item,
    required this.child,
    this.onOpen,
    this.onChanged,
    this.onShowPage = false,
    this.people = const [],
    this.onProfile,
  });

  final Jellyfin jellyfin;
  final MediaItem item;

  /// Friends shown on the tile (watching it): a "View …'s profile" row
  /// each, opening [onProfile] with their id. On the TV this is the way
  /// to their profiles (the avatars on a poster take no focus).
  final List<({String id, String name})> people;
  final ValueChanged<String>? onProfile;

  /// Opens the item's details. An episode gets Episode details and its
  /// show's details (Show details is left out on the show's own page).
  final ValueChanged<MediaItem>? onOpen;

  /// An episode on its own show's page.
  final bool onShowPage;

  /// After watched or favourite changed, so the page can refresh.
  final VoidCallback? onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      MenuIntent: CallbackAction<MenuIntent>(
        onInvoke: (_) => showItemMenu(
          context,
          jellyfin,
          item,
          onOpen: onOpen,
          onChanged: onChanged,
          onShowPage: onShowPage,
          people: people,
          onProfile: onProfile,
        ),
      ),
    },
    child: item.isSeries || item.type == 'Movie'
        ? _AskAhead(jellyfin: jellyfin, item: item, child: child)
        : child,
  );
}

/// A film or show the pointer or focus rests on: its More like this is
/// asked for already, so it's there when its page opens.
class _AskAhead extends StatefulWidget {
  const _AskAhead({
    required this.jellyfin,
    required this.item,
    required this.child,
  });
  final Jellyfin jellyfin;
  final MediaItem item;
  final Widget child;

  @override
  State<_AskAhead> createState() => _AskAheadState();
}

class _AskAheadState extends State<_AskAhead> {
  Timer? _soon;

  // Resting, not passing over on the way somewhere else.
  void _rest(bool on) {
    _soon?.cancel();
    if (!on) return;
    _soon = Timer(const Duration(milliseconds: 400), () {
      widget.jellyfin.similar(widget.item.id).ignore();
    });
  }

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => _rest(true),
    onExit: (_) => _rest(false),
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _rest,
      child: widget.child,
    ),
  );
}

Future<void> showItemMenu(
  BuildContext context,
  Jellyfin jf,
  MediaItem item, {
  ValueChanged<MediaItem>? onOpen,
  VoidCallback? onChanged,
  bool onShowPage = false,
  List<({String id, String name})> people = const [],
  ValueChanged<String>? onProfile,
}) {
  final kind = item.isSeries
      ? 'TV show'
      : item.isEpisode
      ? 'Episode'
      : item.isCollection
      ? 'Collection'
      : 'Movie';
  final runtime = item.runtime;
  final eyebrow = [
    kind,
    ?item.years,
    if (!item.isSeries && runtime > Duration.zero) shortLength(runtime),
  ].join(' · ');
  return showHonuSheet<void>(
    context,
    _ItemSheet(
      jf: jf,
      item: item,
      eyebrow: eyebrow,
      opener: context,
      onOpen: onOpen,
      onChanged: onChanged,
      onShowPage: onShowPage,
      people: onProfile == null ? const [] : people,
      onProfile: onProfile,
    ),
    // Over a page of posters, even on a detail page: the floating menu,
    // in the poster's colour.
    glass: true,
    tint: blurHashColour(item.artBlurHash),
  );
}

/// The menu itself. Watched and favourite flip in place at once (the sheet
/// stays open so you see it took), the item's copy everywhere updates with
/// it, and the page behind refreshes once the server has it. If the server
/// says no, it flips back.
class _ItemSheet extends StatefulWidget {
  const _ItemSheet({
    required this.jf,
    required this.item,
    required this.eyebrow,
    required this.opener,
    this.onOpen,
    this.onChanged,
    this.onShowPage = false,
    this.people = const [],
    this.onProfile,
  });

  final Jellyfin jf;
  final MediaItem item;
  final String eyebrow;
  final BuildContext opener;
  final ValueChanged<MediaItem>? onOpen;
  final VoidCallback? onChanged;
  final bool onShowPage;
  final List<({String id, String name})> people;
  final ValueChanged<String>? onProfile;

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  MediaItem get _item => widget.item;

  Future<void> _flip({bool? played, bool? favorite}) async {
    final was = (played: _item.played, favorite: _item.isFavorite);
    setState(() => _item.setUserData(played: played, favorite: favorite));
    try {
      if (played != null) await widget.jf.setPlayed(_item.id, played);
      if (favorite != null) await widget.jf.setFavorite(_item.id, favorite);
    } on JellyfinException {
      // Put back, also with the menu closed already: the page shows it too.
      _item.setUserData(
        played: played == null ? null : was.played,
        favorite: favorite == null ? null : was.favorite,
      );
      if (mounted) setState(() {});
      return;
    }
    widget.onChanged?.call();
    userDataChanged.value++;
  }

  void _leave(VoidCallback then) {
    Navigator.of(context).pop();
    then();
  }

  Widget _download() {
    final c = downloadChoice(widget.jf, [_item]);
    return HonuSheetRow(
      label: c.label,
      icon: c.icon,
      onSelect: () => _leave(c.act),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final resume = item.progress != null && item.position > Duration.zero;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        HonuSheetHeader(eyebrow: widget.eyebrow, title: item.title),
        if (!isCompactSheet(context)) const SizedBox(height: 16),
        HonuSheetRow(
          label: resume ? 'Resume' : 'Play',
          icon: HonuIcons.play,
          value: resume ? 'From ${formatTime(item.position)}' : null,
          autofocus: true,
          onSelect: () =>
              _leave(() => playItem(widget.opener, widget.jf, item)),
        ),
        if (!item.isCollection)
          HonuSheetRow(
            label: item.played ? 'Mark as unwatched' : 'Mark as watched',
            icon: HonuIcons.check,
            value: item.played ? 'Watched' : null,
            onSelect: () => _flip(played: !item.played),
          ),
        HonuSheetRow(
          label: item.isFavorite
              ? 'Remove from favourites'
              : 'Add to favourites',
          icon: HonuIcons.heart,
          value: item.isFavorite ? 'Favourite' : null,
          onSelect: () => _flip(favorite: !item.isFavorite),
        ),
        if (canDownload && !item.isSeries && !item.isCollection) _download(),
        if (widget.onOpen case final open? when item.isEpisode)
          HonuSheetRow(
            label: 'Episode details',
            icon: HonuIcons.info,
            onSelect: () => _leave(() => open(item)),
          ),
        if (widget.onOpen case final open?
            when !(item.isEpisode && widget.onShowPage))
          HonuSheetRow(
            label: item.isEpisode ? 'Show details' : 'Details',
            icon: HonuIcons.info,
            // An episode's Show details: its show's page.
            onSelect: () => _leave(() async {
              final series = item.seriesId;
              if (!item.isEpisode || series == null) return open(item);
              try {
                open(await widget.jf.item(series));
              } on JellyfinException {
                // Offline: nothing to open.
              }
            }),
          ),
        if (widget.onProfile case final profile?)
          for (final p in widget.people)
            HonuSheetRow(
              label: "View ${p.name}'s profile",
              icon: HonuIcons.user,
              onSelect: () => _leave(() => profile(p.id)),
            ),
      ],
    );
  }
}
