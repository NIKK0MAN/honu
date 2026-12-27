// The context menu for an album or playlist (X on its case): play it,
// shuffle it, put it next or at the end of the queue, go to its artist,
// favourite it; a playlist you may change: edit it; yours: delete it.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../playback/open_item.dart';
import '../../core/downloads.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/jams.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart' show canDownload, deviceWord, refreshPages;
import '../../ui/sheet.dart';
import '../downloads/download_parts.dart' show downloadAlbum, downloadChoice;
import '../onboarding/services.dart';
import 'delete_playlist.dart';
import 'new_playlist.dart';

class AlbumMenu extends StatelessWidget {
  const AlbumMenu({
    super.key,
    required this.jellyfin,
    required this.album,
    required this.child,
  });

  final Jellyfin jellyfin;
  final MediaItem album;
  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      MenuIntent: CallbackAction<MenuIntent>(
        onInvoke: (_) => showAlbumMenu(context, jellyfin, album),
      ),
    },
    child: child,
  );
}

/// The album or playlist menu (also the playlist pod's Settings button);
/// [onDeleted] runs once you delete the playlist.
Future<void> showAlbumMenu(
  BuildContext context,
  Jellyfin jf,
  MediaItem album, {
  VoidCallback? onDeleted,
}) async {
  // Kept across the wait, so a right-click's menu still opens at the
  // pointer (as the song menu's).
  final at = menuAt;
  final rights = album.isPlaylist
      ? await jf.playlistRights(album.id)
      : (edit: false, own: false);
  final canEdit = rights.edit;
  if (!context.mounted) return;
  menuAt = at;
  final music = HonuServices.maybeOf(context)?.music;
  final artist = album.artistRef;
  // The songs are fetched only when an action needs them.
  Future<List<MediaItem>> songs() async {
    try {
      return await jf.tracks(album);
    } on JellyfinException {
      return const [];
    }
  }

  // Its songs saved here, or on their way.
  final kept = downloads.songsOf(album);
  final keptChoice = downloadChoice(jf, [for (final d in kept) d.item]);
  final shown = showHonuSheet<void>(
    context,
    Builder(
      builder: (sheet) {
        void run(Future<void> Function() action) {
          Navigator.of(sheet).pop();
          action();
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            HonuSheetHeader(
              eyebrow: [
                album.isPlaylist ? 'Playlist' : 'Album',
                ?album.artist,
                if (album.year != null) '${album.year}',
              ].join(' · '),
              title: album.name,
            ),
            if (!isCompactSheet(sheet)) const SizedBox(height: 16),
            if (canEdit)
              HonuSheetRow(
                label: 'Edit playlist',
                icon: HonuIcons.pencil,
                onSelect: () => run(() async {
                  final saved = await showNewPlaylist(
                    context,
                    jf,
                    playlist: album,
                  );
                  if (saved != null) refreshPages.value++;
                }),
              ),
            // A guest in a jam: its songs go to the jam.
            if (music != null && jams.joined != null && !music.active)
              HonuSheetRow(
                label: 'Add to jam',
                icon: HonuIcons.plus,
                autofocus: true,
                onSelect: () => run(() async => jams.add(await songs())),
              )
            else if (music != null) ...[
              HonuSheetRow(
                label: 'Play',
                icon: HonuIcons.play,
                autofocus: true,
                onSelect: () =>
                    run(() async => music.play(jf, await songs(), from: album)),
              ),
              HonuSheetRow(
                label: 'Shuffle',
                icon: HonuIcons.shuffle,
                onSelect: () => run(
                  () async => music.play(
                    jf,
                    List.of(await songs())..shuffle(math.Random()),
                    from: album,
                  ),
                ),
              ),
              HonuSheetRow(
                label: 'Play next',
                icon: HonuIcons.next,
                onSelect: () => run(
                  () async => music.playNext(jf, await songs(), from: album),
                ),
              ),
              HonuSheetRow(
                label: 'Add to queue',
                icon: HonuIcons.plus,
                onSelect: () => run(
                  () async => music.addToQueue(jf, await songs(), from: album),
                ),
              ),
            ],
            if (artist != null && !album.isPlaylist)
              HonuSheetRow(
                label: 'Go to artist',
                icon: HonuIcons.artist,
                value: artist.name,
                onSelect: () => run(
                  () async => openItem(
                    context,
                    jf,
                    MediaItem({
                      'Id': artist.id,
                      'Type': 'MusicArtist',
                      'Name': artist.name,
                    }),
                  ),
                ),
              ),
            HonuSheetRow(
              label: album.isFavorite
                  ? 'Remove from favourites'
                  : 'Add to favourites',
              icon: HonuIcons.heart,
              onSelect: () => run(() async {
                try {
                  await jf.setFavorite(album.id, !album.isFavorite);
                } on JellyfinException {
                  // Unchanged; the menu shows the server's state next time.
                }
              }),
            ),
            if (canDownload)
              if (kept.any((d) => !d.done) ||
                  (kept.isNotEmpty && kept.length == album.childCount))
                HonuSheetRow(
                  label: keptChoice.label,
                  icon: keptChoice.icon,
                  onSelect: () => run(() async => keptChoice.act()),
                )
              else ...[
                HonuSheetRow(
                  label: 'Download to this $deviceWord',
                  icon: HonuIcons.download,
                  onSelect: () => run(() => downloadAlbum(context, jf, album)),
                ),
                // Part of it is here (or how many it has isn't known).
                if (kept.isNotEmpty)
                  HonuSheetRow(
                    label: keptChoice.label,
                    icon: keptChoice.icon,
                    onSelect: () => run(() async => keptChoice.act()),
                  ),
              ],
            if (rights.own)
              HonuSheetRow(
                label: 'Delete playlist',
                icon: HonuIcons.del,
                onSelect: () => run(() async {
                  if (!context.mounted) return;
                  if (await confirmDeletePlaylist(context, jf, album)) {
                    refreshPages.value++;
                    onDeleted?.call();
                  }
                }),
              ),
          ],
        );
      },
    ),
  );
  menuAt = null;
  return shown;
}
