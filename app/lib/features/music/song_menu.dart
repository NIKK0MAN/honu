// A song's menu (X on a song, in an album, the queue or the Songs list):
// play it now, next or last, take it out of the queue, add it to a playlist
// (in one you may change: move it, take it out), favourite it, go to its
// artist or album.
import 'package:material_ui/material_ui.dart';

import '../playback/open_item.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/jams.dart';
import '../../core/playback/music.dart';
import '../../ui/focusable.dart' show menuAt;
import '../../ui/icons.dart';
import '../../ui/layout.dart' show canDownload;
import '../../ui/sheet.dart';
import '../downloads/download_parts.dart' show downloadChoice;
import '../library/edit_item.dart';
import 'add_to_playlist.dart';

Future<void> showSongMenu(
  BuildContext context,
  Jellyfin jf,
  MusicPlayer music,
  MediaItem track, {
  required VoidCallback onPlayNow,

  /// Its place in the queue, when the menu is for a queue row.
  int? queueIndex,

  /// The album page it's opened from (no "Go to album" for that one).
  String? hereAlbumId,

  /// After the favourite changed.
  VoidCallback? onChanged,

  /// A song of a playlist you may change: take it out, move it a place.
  VoidCallback? onRemoveFromPlaylist,
  VoidCallback? onMoveUp,
  VoidCallback? onMoveDown,
}) async {
  void go(MediaItem item) => openItem(context, jf, item);
  // Opened by a right-click: kept for after the wait, so it still opens at
  // the pointer (as an album's does), not as the TV sheet.
  final at = menuAt;
  // Admins can edit the song (asked once per server session).
  final admin = await canEditLibrary(jf);
  if (!context.mounted) return;
  menuAt = at;
  final shown = showHonuSheet<void>(
    context,
    Builder(
      builder: (sheet) {
        void run(VoidCallback action) {
          Navigator.of(sheet).pop();
          action();
        }

        final artist = track.artistRef;
        final albumId = track.albumId;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            HonuSheetHeader(
              eyebrow: ['Song', ?track.artist].join(' · '),
              title: track.name,
            ),
            if (!isCompactSheet(sheet)) const SizedBox(height: 16),
            // A guest in a jam: songs go to the jam.
            if (jams.joined != null && !music.active) ...[
              if (queueIndex == null)
                HonuSheetRow(
                  label: 'Add to jam',
                  icon: HonuIcons.plus,
                  autofocus: true,
                  onSelect: () => run(() => jams.add([track])),
                ),
            ] else ...[
              HonuSheetRow(
                label: 'Play now',
                icon: HonuIcons.play,
                autofocus: true,
                onSelect: () => run(onPlayNow),
              ),
              if (queueIndex case final i?) ...[
                // Queue editing: up, down, out.
                if (i > 0)
                  HonuSheetRow(
                    label: 'Move up',
                    icon: HonuIcons.prev,
                    onSelect: () => run(() => music.move(i, -1)),
                  ),
                if (i < music.queue.length - 1)
                  HonuSheetRow(
                    label: 'Move down',
                    icon: HonuIcons.next,
                    onSelect: () => run(() => music.move(i, 1)),
                  ),
                HonuSheetRow(
                  label: 'Remove from queue',
                  icon: HonuIcons.minus,
                  onSelect: () => run(() => music.removeAt(i)),
                ),
              ] else ...[
                HonuSheetRow(
                  label: 'Play next',
                  icon: HonuIcons.next,
                  onSelect: () => run(() => music.playNext(jf, [track])),
                ),
                HonuSheetRow(
                  label: 'Add to queue',
                  icon: HonuIcons.plus,
                  onSelect: () => run(() => music.addToQueue(jf, [track])),
                ),
              ],
            ],
            if (onMoveUp != null)
              HonuSheetRow(
                label: 'Move up',
                icon: HonuIcons.prev,
                onSelect: () => run(onMoveUp),
              ),
            if (onMoveDown != null)
              HonuSheetRow(
                label: 'Move down',
                icon: HonuIcons.next,
                onSelect: () => run(onMoveDown),
              ),
            if (onRemoveFromPlaylist != null)
              HonuSheetRow(
                label: 'Remove from playlist',
                icon: HonuIcons.minus,
                onSelect: () => run(onRemoveFromPlaylist),
              ),
            HonuSheetRow(
              label: 'Add to playlist',
              icon: HonuIcons.addToPlaylist,
              onSelect: () =>
                  run(() => showAddToPlaylist(context, jf, [track])),
            ),
            HonuSheetRow(
              label: track.isFavorite
                  ? 'Remove from favourites'
                  : 'Add to favourites',
              icon: HonuIcons.heart,
              onSelect: () => run(() async {
                final on = !track.isFavorite;
                try {
                  await jf.setFavorite(track.id, on);
                } on JellyfinException {
                  return;
                }
                track.setUserData(favorite: on);
                onChanged?.call();
              }),
            ),
            if (canDownload)
              if (downloadChoice(jf, [track]) case final c)
                HonuSheetRow(
                  label: c.label,
                  icon: c.icon,
                  danger: c.danger,
                  onSelect: () => run(c.act),
                ),
            // Its details (title, artists, track number…): the sheet opens
            // over this menu, so Back returns here; saved, the menu closes.
            if (admin)
              HonuSheetRow(
                label: 'Edit details',
                icon: HonuIcons.pencil,
                onSelect: () async {
                  final saved = await showEditSong(sheet, jf, track);
                  if (!(saved ?? false)) return;
                  if (sheet.mounted) Navigator.of(sheet).pop();
                  // (The edit sheet told the pages showing it to reload.)
                  onChanged?.call();
                },
              ),
            if (artist != null)
              HonuSheetRow(
                label: 'Go to artist',
                icon: HonuIcons.artist,
                value: artist.name,
                onSelect: () => run(
                  () => go(
                    MediaItem({
                      'Id': artist.id,
                      'Type': 'MusicArtist',
                      'Name': artist.name,
                    }),
                  ),
                ),
              ),
            if (albumId != null && albumId != hereAlbumId)
              HonuSheetRow(
                label: 'Go to album',
                icon: HonuIcons.album,
                value: track.album,
                onSelect: () => run(
                  () => go(
                    MediaItem({
                      'Id': albumId,
                      'Type': 'MusicAlbum',
                      'Name': track.album ?? '',
                    }),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
  menuAt = null;
  return shown;
}
