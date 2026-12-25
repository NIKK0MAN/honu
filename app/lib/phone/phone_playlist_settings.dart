// A playlist's Settings on a phone (Figma M22i): the pod's Settings button
// raises the details pages' panel (PhoneSettingsPanel) to the cover's edge,
// with the playlist's own rows: edit it, put it next or at the end of the
// queue, and (yours) delete it, in red.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../features/music/delete_playlist.dart';
import '../features/music/new_playlist.dart';
import '../features/music/playlist_makers.dart';
import '../features/onboarding/services.dart';
import '../ui/layout.dart' show refreshPages;
import '../ui/pod_menu.dart' show PodMenuRow;

List<PodMenuRow> playlistRows(
  BuildContext context,
  Jellyfin jf,
  MediaItem playlist, {
  required ({bool edit, bool own}) rights,
  required List<MediaItem> songs,
  required VoidCallback close,
  required VoidCallback deleted,
}) {
  final music = HonuServices.maybeOf(context)?.music;
  final makers = PlaylistMakersCache.of(jf)[playlist];
  return [
    // Who made it, and everyone who may edit it (the TV's way to the list
    // the name opens with a tap or click).
    if (makers != null)
      PodMenuRow(
        heading: 'Playlist',
        label: 'Made by',
        value: makers.line,
        more: true,
        onSelect: () => showPlaylistMakers(context, playlist, makers),
      ),
    if (rights.edit)
      PodMenuRow(
        heading: makers == null ? 'Playlist' : null,
        label: 'Edit playlist',
        more: true,
        // Rises in the Settings panel's place, as an album's Edit details.
        onSelect: () async {
          final saved = await showNewPlaylist(context, jf, playlist: playlist);
          if (saved != null) refreshPages.value++;
        },
      ),
    if (music != null && songs.isNotEmpty) ...[
      PodMenuRow(
        heading: rights.edit || makers != null ? null : 'Playlist',
        label: 'Play next',
        onSelect: () {
          close();
          music.playNext(jf, songs, from: playlist);
        },
      ),
      PodMenuRow(
        label: 'Add to queue',
        onSelect: () {
          close();
          music.addToQueue(jf, songs, from: playlist);
        },
      ),
    ],
    if (rights.own)
      PodMenuRow(
        label: 'Delete playlist',
        danger: true,
        onSelect: () async {
          close();
          if (await confirmDeletePlaylist(context, jf, playlist)) {
            refreshPages.value++;
            deleted();
          }
        },
      ),
  ];
}
