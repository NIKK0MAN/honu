// The phone's hold menus (Figma M19), the desktop's context menus on a
// long press: an album's or playlist's, and a film's, series', episode's or
// book's. Each is a plastic sheet of icon rows in groups: play first, then
// what changes it (favourite, watched, this phone), then where it leads.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/jams.dart';
import '../features/music/delete_playlist.dart';
import '../features/music/new_playlist.dart';
import '../features/onboarding/services.dart';
import '../features/playback/item_menu.dart' show userDataChanged;
import '../features/playback/play.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/layout.dart' show deviceWord, phoneWindow, refreshPages;
import '../ui/pod.dart' show formatTime;
import 'phone_artist.dart';
import 'phone_details.dart';
import 'phone_sort_sheet.dart';

/// A row of [showPhoneMenu].
class PhoneMenuItem {
  const PhoneMenuItem(
    this.icon,
    this.label,
    this.onTap, {
    this.value,
    this.danger = false,
  });
  final HonuIcons icon;
  final String label;
  final VoidCallback onTap;
  final String? value;
  final bool danger;
}

/// A sheet of [items]; a null between them is a line between groups. A row
/// closes the sheet, then does its thing.
Future<void> showPhoneMenu(
  BuildContext context, {
  required String eyebrow,
  required String title,
  required List<PhoneMenuItem?> items,

  /// The art's blur hash: the sheet takes its colour.
  String? art,

  /// More rows for the end, when they're known.
  Future<List<PhoneMenuItem>>? more,
}) {
  // No line first, last or twice (a group with nothing in it).
  final rows = <PhoneMenuItem?>[];
  for (final i in items) {
    if (i == null && (rows.isEmpty || rows.last == null)) continue;
    rows.add(i);
  }
  if (rows.isNotEmpty && rows.last == null) rows.removeLast();
  return showPhoneSheet<void>(
    context,
    (sheet) => FutureBuilder(
      future: more,
      builder: (_, late) => PhoneSheet(
        tint: blurHashColour(art),
        eyebrow: eyebrow,
        title: title,
        children: [
          for (final i in [
            ...rows,
            if (late.data case final l? when l.isNotEmpty) ...[null, ...l],
          ])
            if (i == null)
              const PhoneMenuDivider()
            else
              PhoneMenuRow(
                icon: i.icon,
                label: i.label,
                value: i.value,
                danger: i.danger,
                onTap: () {
                  Navigator.of(sheet).pop();
                  i.onTap();
                },
              ),
        ],
      ),
    ),
  );
}

/// This phone's copy of [items]: save them, or (saved or on their way)
/// delete them again.
PhoneMenuItem phoneDownloadRow(Jellyfin jf, List<MediaItem> items) {
  final saved = [for (final i in items) downloads.of(i.id)];
  final here = items.isNotEmpty && saved.every((d) => d?.done == true);
  final coming = saved.any((d) => d != null && !d.done);
  void remove() {
    for (final i in items) {
      downloads.remove(i.id);
    }
  }

  return here
      ? PhoneMenuItem(
          HonuIcons.del,
          'Delete from this $deviceWord',
          remove,
          danger: true,
        )
      : coming
      ? PhoneMenuItem(HonuIcons.del, 'Stop downloading', remove)
      : PhoneMenuItem(
          HonuIcons.download,
          'Download to this $deviceWord',
          () => downloads.add(jf, items),
        );
}

/// An album's or playlist's menu, as the desktop's: edit it (a playlist you
/// may change); play, shuffle, next, last (a jam guest: add it to the jam);
/// favourite, save it here; its artist.
/// [onDeleted] runs once you delete the playlist (its page closes).
Future<void> showPhoneAlbumMenu(
  BuildContext context,
  Jellyfin jf,
  MediaItem album, {
  VoidCallback? onDeleted,
}) async {
  final music = HonuServices.maybeOf(context)?.music;
  // The songs are fetched only when a row needs them.
  Future<List<MediaItem>> songs() async {
    try {
      return await jf.tracks(album);
    } on JellyfinException {
      return const [];
    }
  }

  final count = album.childCount;
  // Its songs saved here, or on their way.
  final kept = [
    for (final d in downloads.all)
      if (album.isPlaylist
          ? Downloads.playlistsOf(d.item).any((p) => p['Id'] == album.id)
          : d.item.albumId == album.id)
        d,
  ];
  return showPhoneMenu(
    context,
    eyebrow: [
      album.isPlaylist ? 'Playlist' : 'Album',
      ?album.artist,
      if (album.year != null) '${album.year}',
    ].join(' · '),
    title: album.name,
    art: album.artBlurHash,
    items: [
      if (music != null && jams.joined != null && !music.active)
        PhoneMenuItem(
          HonuIcons.plus,
          'Add to jam',
          () async => jams.add(await songs()),
        )
      else if (music != null) ...[
        PhoneMenuItem(
          HonuIcons.play,
          'Play',
          () async => music.play(jf, await songs(), from: album),
        ),
        PhoneMenuItem(
          HonuIcons.shuffle,
          'Shuffle',
          () async => music.play(
            jf,
            List.of(await songs())..shuffle(math.Random()),
            from: album,
          ),
        ),
        PhoneMenuItem(
          HonuIcons.next,
          'Play next',
          () async => music.playNext(jf, await songs(), from: album),
        ),
        PhoneMenuItem(
          HonuIcons.plus,
          'Add to queue',
          () async => music.addToQueue(jf, await songs(), from: album),
        ),
      ],
      null,
      PhoneMenuItem(
        HonuIcons.heart,
        album.isFavorite ? 'Remove from favourites' : 'Add to favourites',
        () async {
          final on = !album.isFavorite;
          try {
            await jf.setFavorite(album.id, on);
          } on JellyfinException {
            return;
          }
          album.setUserData(favorite: on);
        },
      ),
      if (!phoneWindow)
        if (kept.any((d) => !d.done) ||
            (kept.isNotEmpty && kept.length >= (count ?? 1)))
          phoneDownloadRow(jf, [for (final d in kept) d.item])
        else
          PhoneMenuItem(
            HonuIcons.download,
            'Download to this $deviceWord',
            () async => downloads.add(jf, await songs(), from: album),
            value: count == null ? null : '$count song${count == 1 ? '' : 's'}',
          ),
      null,
      if (album.artistRef case final artist? when !album.isPlaylist)
        PhoneMenuItem(
          HonuIcons.artist,
          'Go to artist',
          () => openPhoneArtistOf(context, jf, album),
          value: artist.name,
        ),
    ],
    // Whether you may edit it is the server's to say: the menu doesn't
    // wait for that.
    more: album.isPlaylist
        ? jf
              .playlistRights(album.id)
              .then(
                (may) => [
                  if (may.edit)
                    PhoneMenuItem(HonuIcons.pencil, 'Edit playlist', () async {
                      final saved = await showNewPlaylist(
                        context,
                        jf,
                        playlist: album,
                      );
                      if (saved != null) refreshPages.value++;
                    }),
                  if (may.own)
                    PhoneMenuItem(HonuIcons.del, 'Delete playlist', () async {
                      if (!context.mounted) return;
                      if (await confirmDeletePlaylist(context, jf, album)) {
                        refreshPages.value++;
                        onDeleted?.call();
                      }
                    }, danger: true),
                ],
                onError: (Object _) => const <PhoneMenuItem>[],
              )
        : null,
  );
}

/// A film's, series', episode's or book's menu, as the desktop's: play (or
/// resume); watched, favourite, this $deviceWord's copy; its page (an episode's
/// and its show's). [onChanged]: after watched or favourite changed.
Future<void> showPhoneItemMenu(
  BuildContext context,
  Jellyfin jf,
  MediaItem item, {
  VoidCallback? onChanged,
}) {
  final resume = item.progress != null && item.position > Duration.zero;
  final kind = item.isEpisode
      ? 'Episode'
      : item.isSeries
      ? 'TV show'
      : item.isBook
      ? 'Book'
      : item.isCollection
      ? 'Collection'
      : 'Movie';

  // Flipped here at once, back again if the server says no.
  Future<void> flip({bool? played, bool? favorite}) async {
    final was = (played: item.played, favorite: item.isFavorite);
    item.setUserData(played: played, favorite: favorite);
    onChanged?.call();
    try {
      if (played != null) await jf.setPlayed(item.id, played);
      if (favorite != null) await jf.setFavorite(item.id, favorite);
    } on JellyfinException {
      item.setUserData(
        played: played == null ? null : was.played,
        favorite: favorite == null ? null : was.favorite,
      );
      onChanged?.call();
      return;
    }
    userDataChanged.value++;
  }

  final seriesId = item.seriesId;
  return showPhoneMenu(
    context,
    eyebrow: [
      kind,
      if (item.isEpisode) item.name,
      if (item.year != null && !item.isEpisode) '${item.year}',
    ].join(' · '),
    title: item.title,
    art: item.blurHash(item.poster) ?? item.blurHash(item.backdrop),
    items: [
      if (!item.isBook && !item.isCollection)
        PhoneMenuItem(
          HonuIcons.play,
          resume ? 'Resume' : 'Play',
          () => playItem(context, jf, item),
          value: resume ? 'From ${formatTime(item.position)}' : null,
        ),
      null,
      if (!item.isCollection)
        PhoneMenuItem(
          HonuIcons.check,
          item.isBook
              ? (item.played ? 'Mark as unread' : 'Mark as read')
              : (item.played ? 'Mark as unwatched' : 'Mark as watched'),
          () => flip(played: !item.played),
        ),
      PhoneMenuItem(
        HonuIcons.heart,
        item.isFavorite ? 'Remove from favourites' : 'Add to favourites',
        () => flip(favorite: !item.isFavorite),
      ),
      if (!item.isSeries && !item.isCollection && !phoneWindow)
        phoneDownloadRow(jf, [item]),
      null,
      PhoneMenuItem(
        HonuIcons.info,
        item.isEpisode ? 'Episode details' : 'Details',
        () => openPhoneItem(context, jf, item),
      ),
      if (item.isEpisode && seriesId != null)
        PhoneMenuItem(HonuIcons.info, 'Show details', () async {
          try {
            final show = await jf.item(seriesId);
            if (context.mounted) openPhoneItem(context, jf, show);
          } on JellyfinException {
            // Offline: stay here.
          }
        }),
    ],
  );
}

/// The menu for whatever tile was held: an album's or playlist's, or a
/// title's. (Songs have their own, which needs how to play them; artists
/// have none, as on the desktop.)
Future<void>? showPhoneHoldMenu(
  BuildContext context,
  Jellyfin jf,
  MediaItem item, {
  VoidCallback? onChanged,
}) => item.isAlbum || item.isPlaylist
    ? showPhoneAlbumMenu(context, jf, item)
    : item.isArtist || item.isTrack
    ? null
    : showPhoneItemMenu(context, jf, item, onChanged: onChanged);
