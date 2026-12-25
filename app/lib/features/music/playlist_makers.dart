// Who made a playlist (Honu Social): its owner's name where an album shows
// its artist, plus how many others may edit it ("ALEX +2"); tapping it
// lists them all. Without the plugin (or offline) the name is left out.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../phone/phone_sort_sheet.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/sheet.dart';

class PlaylistMakers {
  const PlaylistMakers(this.owner, this.editors);
  final String owner;

  /// Others who may edit it (not those who may only listen).
  final List<String> editors;

  /// One short line: the owner, and a count of the rest.
  String get line => editors.isEmpty ? owner : '$owner +${editors.length}';
}

/// What each playlist's makers are, asked once per server session for all
/// the playlists shown at a time (one call).
class PlaylistMakersCache extends ChangeNotifier {
  PlaylistMakersCache._(this._jf);
  final Jellyfin _jf;
  static final _caches = Expando<PlaylistMakersCache>();

  static PlaylistMakersCache of(Jellyfin jf) =>
      _caches[jf] ??= PlaylistMakersCache._(jf);

  /// Null: asked, and none (no plugin, or not found).
  final _known = <String, PlaylistMakers?>{};
  final _queued = <String>{};

  /// Asked since pages last refreshed (who may edit can have changed);
  /// older ones show until the new answer comes.
  final _fresh = <String>{};
  int _refreshed = 0;
  bool _scheduled = false;

  /// [playlist]'s makers when known; asks for them otherwise (listeners
  /// hear when they arrive).
  PlaylistMakers? operator [](MediaItem playlist) {
    if (!playlist.isPlaylist) return null;
    final id = playlist.id;
    if (_refreshed != refreshPages.value) {
      _refreshed = refreshPages.value;
      _fresh.clear();
    }
    if (!_fresh.contains(id) && _queued.add(id) && !_scheduled) {
      _scheduled = true;
      scheduleMicrotask(_ask);
    }
    return _known[id];
  }

  Future<void> _ask() async {
    _scheduled = false;
    final ids = _queued.toList();
    try {
      final found = await _jf.playlistMakers(ids);
      _fresh.addAll(ids);
      for (final id in ids) {
        final m = found[id];
        _known[id] = m == null ? null : PlaylistMakers(m.owner, m.editors);
      }
      notifyListeners();
    } on JellyfinException catch (e) {
      // Offline: asked again next time; no plugin (or an old one): none.
      if (e.error != JellyfinError.unreachable) {
        _fresh.addAll(ids);
        for (final id in ids) {
          _known[id] = null;
        }
      }
    } on Object {
      // Anything else odd: leave the name out, quietly.
    } finally {
      _queued.removeAll(ids);
    }
  }
}

/// Builds with [playlist]'s makers (null until known, or for an album).
class PlaylistMakersBuilder extends StatelessWidget {
  const PlaylistMakersBuilder({
    super.key,
    required this.jellyfin,
    required this.item,
    required this.builder,
  });
  final Jellyfin jellyfin;
  final MediaItem item;
  final Widget Function(BuildContext context, PlaylistMakers? makers) builder;

  @override
  Widget build(BuildContext context) {
    if (!item.isPlaylist) return builder(context, null);
    final cache = PlaylistMakersCache.of(jellyfin);
    return ListenableBuilder(
      listenable: cache,
      builder: (context, _) => builder(context, cache[item]),
    );
  }
}

/// Everyone who may edit [playlist]: its owner first, then the others.
Future<void> showPlaylistMakers(
  BuildContext context,
  MediaItem playlist,
  PlaylistMakers makers,
) {
  final people = [
    (makers.owner, 'Owner'),
    for (final e in makers.editors) (e, 'Can edit'),
  ];
  if (phoneLayout) {
    return showPhoneSheet<void>(
      context,
      (_) => PhoneSheet(
        eyebrow: playlist.name,
        title: 'Made by',
        children: [
          for (final (name, role) in people)
            PhoneMenuRow(
              icon: HonuIcons.user,
              label: name,
              value: role,
              onTap: () {},
            ),
        ],
      ),
    );
  }
  return showHonuSheet<void>(
    context,
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 24,
      children: [
        HonuSheetHeader(eyebrow: playlist.name, title: 'Made by'),
        Column(
          children: [
            for (final (i, (name, role)) in people.indexed)
              HonuSheetRow(
                label: name,
                icon: HonuIcons.user,
                value: role,
                autofocus: i == 0,
                onSelect: () {},
              ),
          ],
        ),
      ],
    ),
  );
}
