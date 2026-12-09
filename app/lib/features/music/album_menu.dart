// The context menu for an album or playlist (X on its case): play it,
// shuffle it, put it next or at the end of the queue, go to its artist,
// favourite it.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/jams.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/sheet.dart';
import '../onboarding/services.dart';
import 'artist_page.dart';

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
      MenuIntent: CallbackAction<MenuIntent>(onInvoke: (_) => _open(context)),
    },
    child: child,
  );

  Future<void> _open(BuildContext context) {
    final jf = jellyfin;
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

    return showHonuSheet<void>(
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
              // A guest in a jam: its songs go to the jam (MU-8).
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
                  onSelect: () => run(
                    () async => music.play(jf, await songs(), from: album),
                  ),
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
                    () async =>
                        music.addToQueue(jf, await songs(), from: album),
                  ),
                ),
              ],
              if (artist != null && !album.isPlaylist)
                HonuSheetRow(
                  label: 'Go to artist',
                  icon: HonuIcons.user,
                  value: artist.name,
                  onSelect: () => run(
                    () async => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ArtistPage(
                          jellyfin: jf,
                          artist: MediaItem({
                            'Id': artist.id,
                            'Type': 'MusicArtist',
                            'Name': artist.name,
                          }),
                        ),
                      ),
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
            ],
          );
        },
      ),
    );
  }
}
