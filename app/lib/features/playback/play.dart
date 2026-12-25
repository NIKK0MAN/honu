// Starting playback from anywhere: movies and episodes resume where they
// were left; a series plays its next episode (or its first); a collection
// its next film.
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../player/player_page.dart';

/// The episode a series' Play button starts, or null when it has none.
Future<MediaItem?> nextEpisodeOf(Jellyfin jf, String seriesId) async {
  final next = await jf.nextUp(seriesId: seriesId);
  return next.isNotEmpty ? next.first : jf.firstEpisode(seriesId);
}

/// The film a collection's Play starts, from its films in release order:
/// one you're partway through, else the first unwatched, else the first.
MediaItem? nextInCollection(List<MediaItem> films) =>
    films.where((f) => f.progress != null && !f.played).firstOrNull ??
    films.where((f) => !f.played).firstOrNull ??
    films.firstOrNull;

/// Plays [item] full screen; returns when the player closes. [tracks],
/// picked on the details pod for the film or episode [item] starts, carry
/// into the player (subtitle −1 = off), as does a [version] picked there.
Future<void> playItem(
  BuildContext context,
  Jellyfin jf,
  MediaItem item, {
  ({String id, int? audio, int subtitle})? tracks,
  String? version,
}) async {
  var target = item;
  if (item.isSeries) {
    final episode = await nextEpisodeOf(jf, item.id);
    if (episode == null) return;
    target = episode;
  } else if (item.isCollection) {
    final film = nextInCollection(await jf.collectionItems(item.id));
    if (film == null) return;
    target = film;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => PlayerPage(
        jellyfin: jf,
        item: target,
        tracks: tracks?.id == target.id
            ? (audio: tracks!.audio, subtitle: tracks.subtitle)
            : null,
        // A version picked on details: only for the film it belongs to.
        version: target.id == item.id ? version : null,
      ),
    ),
  );
}

/// Turns [item]'s favourite on or off at once ([redraw] shows it), and back
/// if the server says no.
Future<void> toggleFavourite(
  Jellyfin jf,
  MediaItem item,
  VoidCallback redraw,
) async {
  final on = !item.isFavorite;
  item.setUserData(favorite: on);
  redraw();
  try {
    await jf.setFavorite(item.id, on);
  } on JellyfinException {
    item.setUserData(favorite: !on);
    redraw();
  }
}
