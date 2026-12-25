// Add to playlist (Figma 10i, M22d): the song menu's next page. New playlist
// first (made, the songs go in it), then the playlists you may change: yours
// and those shared with you as Can edit.
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../phone/phone_sort_sheet.dart';
import '../../phone/phone_ui.dart';
import '../../ui/controls.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/sheet.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../note.dart';
import 'new_playlist.dart';

Future<void> _failed(BuildContext context, String title) => showNote(
  context,
  eyebrow: 'Add to playlist',
  title: title,
  body: 'The server didn’t answer. Try again in a moment.',
);

Future<void> showAddToPlaylist(
  BuildContext context,
  Jellyfin jf,
  List<MediaItem> songs,
) async {
  final List<MediaItem> lists;
  try {
    lists = await jf.editablePlaylists();
  } on JellyfinException {
    if (context.mounted) await _failed(context, 'Couldn’t load your playlists');
    return;
  }
  if (!context.mounted || songs.isEmpty) return;
  final ids = [for (final s in songs) s.id];
  final title = songs.length == 1 ? songs.single.name : '${songs.length} songs';

  // Closes this page, then does [action].
  void pick(BuildContext sheet, Future<void> Function() action) {
    Navigator.of(sheet).pop();
    action().catchError((Object _) async {
      if (context.mounted) {
        await _failed(context, 'Couldn’t add to the playlist');
      }
    });
  }

  // Added: open pages reload (the playlist's own, still under the album
  // you went to, shows the song when you come back).
  Future<void> addTo(String id) async {
    await jf.addToPlaylist(id, ids);
    refreshPages.value++;
  }

  Future<void> addToNew() async {
    if (!context.mounted) return;
    final id = await showNewPlaylist(context, jf);
    if (id != null) await addTo(id);
  }

  String? count(MediaItem p) => switch (p.childCount) {
    null => null,
    1 => '1 song',
    final n => '$n songs',
  };

  if (phoneLayout) {
    return showPhoneSheet<void>(
      context,
      (sheet) => PhoneSheet(
        eyebrow: 'Add to playlist',
        title: title,
        children: [
          PhoneMenuRow(
            icon: HonuIcons.plus,
            label: 'New playlist',
            onTap: () => pick(sheet, addToNew),
          ),
          const PhoneMenuDivider(),
          for (final p in lists)
            PhoneMenuRow(
              leading: SizedBox.square(
                dimension: 40,
                child: PhoneArt(
                  jellyfin: jf,
                  item: p,
                  image: p.poster,
                  width: 40,
                ),
              ),
              label: p.name,
              value: count(p),
              onTap: () => pick(sheet, () => addTo(p.id)),
            ),
        ],
      ),
    );
  }
  return showHonuSheet<void>(
    context,
    Builder(
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          HonuSheetHeader(eyebrow: 'Add to playlist', title: title),
          if (!isCompactSheet(sheet)) const SizedBox(height: 16),
          HonuSheetRow(
            label: 'New playlist',
            icon: HonuIcons.plus,
            autofocus: true,
            onSelect: () => pick(sheet, addToNew),
          ),
          for (final p in lists)
            HonuSheetRow(
              label: p.name,
              icon: HonuIcons.playlist,
              value: count(p),
              onSelect: () => pick(sheet, () => addTo(p.id)),
            ),
        ],
      ),
    ),
  );
}

/// [list] with item [from] moved to place [to] (a dragged row dropped).
List<T> moveItem<T>(List<T> list, int from, int to) {
  final out = [...list];
  out.insert(to, out.removeAt(from));
  return out;
}

/// A playlist page's songs that you may change: moved and taken out here
/// at once, then on the server; if the server says no, [reload] fetches
/// the playlist again.
class PlaylistEdits {
  PlaylistEdits(this.jf, this.playlist, {required this.reload});
  final Jellyfin jf;
  final MediaItem playlist;
  final VoidCallback reload;

  /// Song [from] of [tracks] to place [to]: the new list.
  List<MediaItem> move(List<MediaItem> tracks, int from, int to) {
    if (from == to) return tracks;
    final entry = tracks[from].playlistItemId;
    if (entry != null) {
      jf.movePlaylistItem(playlist.id, entry, to).catchError((_) => reload());
    }
    return moveItem(tracks, from, to);
  }

  /// [tracks] without song [i].
  List<MediaItem> remove(List<MediaItem> tracks, int i) {
    final entry = tracks[i].playlistItemId;
    if (entry != null) {
      jf.removeFromPlaylist(playlist.id, [entry]).catchError((_) => reload());
    }
    return [...tracks]..removeAt(i);
  }
}

/// An empty playlist you may change (Figma M22f): a plus in the cover's
/// colour, Add songs to this playlist; it goes to Music › Albums.
class AddSongsPrompt extends StatelessWidget {
  const AddSongsPrompt({super.key, this.accent});

  /// The cover's colour, lifted to show on its ground.
  final Color? accent;

  /// To Music › Albums (the phone's whole empty space calls it too).
  static void go(BuildContext context) {
    // shortcut: back to the first page, which is Music when the playlist was
    // opened from there (most ways in); from Home, Music changes unseen.
    Navigator.of(context).popUntil((r) => r.isFirst);
    showMusicAlbums.value++;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final size = phoneLayout ? 56.0 : 64.0;
    return HonuFocusable(
      semanticLabel: 'Add songs to this playlist',
      autofocus: !desktopLayout,
      onSelect: () => go(context),
      // Phone: the plus above the words, centred in the empty page.
      builder: (context, focused) => Flex(
        direction: phoneLayout ? Axis.vertical : Axis.horizontal,
        mainAxisSize: MainAxisSize.min,
        spacing: phoneLayout ? 12 : 24,
        children: [
          SizedBox.square(
            dimension: size,
            child: PlasticControl(
              focused: focused,
              tint: accent ?? c.accentSage,
              child: Center(
                child: HonuIcon(
                  HonuIcons.plus,
                  size: size * 0.45,
                  color: focused ? c.focusOn : c.textPrimary,
                ),
              ),
            ),
          ),
          Text(
            'Add songs to this playlist',
            style: (phoneLayout ? HonuPhoneText.body : HonuText.body).copyWith(
              color: c.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
