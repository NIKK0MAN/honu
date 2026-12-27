// Delete playlist (Figma M22h): only its owner, from the playlist's menu.
// Asks first, as it goes for everyone it's shared with; its songs stay.
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../note.dart';

/// Asks, then deletes [playlist]: true once it's gone.
Future<bool> confirmDeletePlaylist(
  BuildContext context,
  Jellyfin jf,
  MediaItem playlist,
) async {
  final why =
      '${playlist.name} goes for everyone it’s shared with. '
      'Its songs stay in your library.';
  if (!await askFirst(
    context,
    eyebrow: 'Delete playlist',
    title: playlist.name,
    body: why,
    yes: 'Delete playlist',
  )) {
    return false;
  }
  try {
    await jf.deletePlaylist(playlist.id);
    return true;
  } on JellyfinException {
    return false;
  }
}
