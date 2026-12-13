// A song's menu on a phone (held, as the desktop's X): play it now, next or
// last (a jam guest: add it to the jam), favourite it, save it to this
// phone, go to its artist or album.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/jams.dart';
import '../features/onboarding/services.dart';
import 'phone_album.dart';
import 'phone_artist.dart';
import '../ui/icons.dart';
import 'phone_menu.dart';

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
  return showPhoneMenu(
    context,
    eyebrow: ['Song', ?track.artist].join(' · '),
    title: track.name,
    art: track.artBlurHash,
    items: [
      if (jams.joined != null && !(music?.active ?? false))
        PhoneMenuItem(HonuIcons.plus, 'Add to jam', () => jams.add([track]))
      else ...[
        PhoneMenuItem(HonuIcons.play, 'Play now', onPlayNow),
        if (music != null) ...[
          PhoneMenuItem(
            HonuIcons.next,
            'Play next',
            () => music.playNext(jf, [track]),
          ),
          PhoneMenuItem(
            HonuIcons.plus,
            'Add to queue',
            () => music.addToQueue(jf, [track]),
          ),
        ],
      ],
      null,
      PhoneMenuItem(
        HonuIcons.heart,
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
      phoneDownloadRow(jf, [track]),
      null,
      if (track.artistRef case final artist?)
        PhoneMenuItem(
          HonuIcons.user,
          'Go to artist',
          () => openPhoneArtistOf(context, jf, track),
          value: artist.name,
        ),
      if (albumId != null && albumId != hereAlbumId)
        PhoneMenuItem(HonuIcons.layers, 'Go to album', () async {
          try {
            final album = await jf.item(albumId);
            if (context.mounted) openPhoneAlbum(context, jf, album);
          } on JellyfinException {
            // Offline: stay here.
          }
        }, value: track.album),
    ],
  );
}
