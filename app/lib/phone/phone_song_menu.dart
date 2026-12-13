// A song's menu on a phone (held, as the desktop's X): play it now, next or
// last (a jam guest: add it to the jam), favourite it, save it to this
// phone, go to its artist or album.
import 'package:material_ui/material_ui.dart';

import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/jams.dart';
import '../features/onboarding/services.dart';
import 'phone_album.dart';
import 'phone_artist.dart';
import 'phone_playing_on.dart' show showPhoneRows;

Future<void> showPhoneSongMenu(
  BuildContext context,
  Jellyfin jf,
  MediaItem track, {
  required VoidCallback onPlayNow,

  /// The album page it's held on (no "Go to album" for that one).
  String? hereAlbumId,

  /// After the favourite changed.
  VoidCallback? onChanged,
}) {
  final music = HonuServices.maybeOf(context)?.music;
  final albumId = track.albumId;
  return showPhoneRows(
    context,
    eyebrow: track.artist ?? 'Song',
    title: track.name,
    rows: [
      if (jams.joined != null && !(music?.active ?? false))
        ('Add to jam', () => jams.add([track]))
      else ...[
        ('Play now', onPlayNow),
        if (music != null) ...[
          ('Play next', () => music.playNext(jf, [track])),
          ('Add to queue', () => music.addToQueue(jf, [track])),
        ],
      ],
      (
        track.isFavorite ? 'Remove from favourites' : 'Add to favourites',
        () async {
          final on = !track.isFavorite;
          try {
            await jf.setFavorite(track.id, on);
          } on JellyfinException {
            return;
          }
          track.setUserData(favorite: on);
          onChanged?.call();
        },
      ),
      ('Download to this phone', () => downloads.add(jf, [track])),
      if (track.artistRef != null)
        ('Go to artist', () => openPhoneArtistOf(context, jf, track)),
      if (albumId != null && albumId != hereAlbumId)
        (
          'Go to album',
          () async {
            try {
              final album = await jf.item(albumId);
              if (context.mounted) openPhoneAlbum(context, jf, album);
            } on JellyfinException {
              // Offline: stay here.
            }
          },
        ),
    ],
  );
}
