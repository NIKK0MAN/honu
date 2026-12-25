// Playlists: made, shared, changed and played.
part of 'jellyfin_client.dart';

extension JellyfinPlaylists on Jellyfin {
  /// Music playlists.
  Future<List<MediaItem>> playlists() async => parseItems(
    await _send(
      'GET',
      '/Items?userId=$userId&recursive=true&includeItemTypes=Playlist'
          '&mediaTypes=Audio&sortBy=SortName'
          '&${Jellyfin._fields.replaceFirst('fields=', 'fields=ChildCount,')}',
    ),
  );

  /// A new, empty music playlist; its id. [public]: everyone on the server
  /// sees it; [shared]: these users (by id) do, true for those who may edit.
  Future<String> createPlaylist(
    String name, {
    required bool public,
    Map<String, bool> shared = const {},
  }) async {
    final r = await _send(
      'POST',
      '/Playlists',
      body: {
        'Name': name,
        'UserId': userId,
        'MediaType': 'Audio',
        // Jellyfin makes it public unless told otherwise.
        'IsPublic': public,
        'Users': [
          for (final e in shared.entries) {'UserId': e.key, 'CanEdit': e.value},
        ],
      },
    );
    return r['Id'] as String;
  }

  /// Whether you may change playlist [id]: its owner, or shared with you as
  /// Can edit (Jellyfin answers the owner with CanEdit too).
  Future<bool> canEditPlaylist(String id) async {
    try {
      final r = await _send('GET', '/Playlists/$id/Users/$userId');
      return r['CanEdit'] == true;
    } on JellyfinException {
      return false; // shared to listen only, or open to everyone
    }
  }

  /// What you may do to playlist [id]: change it (its owner, or Can edit),
  /// and delete it (only its owner: Jellyfin also lets admins, but Honu
  /// keeps that to the owner).
  Future<({bool edit, bool own})> playlistRights(String id) async {
    final (edit, shared) = await (
      canEditPlaylist(id),
      playlistAccess(id)
          .then((a) => a.shared, onError: (_) => const <String, bool>{}),
    ).wait;
    return (edit: edit, own: edit && !shared.containsKey(userId));
  }

  /// Deletes playlist [id] for everyone; its songs stay.
  Future<void> deletePlaylist(String id) => _send('DELETE', '/Items/$id');

  /// Your music playlists you may add songs to.
  Future<List<MediaItem>> editablePlaylists() async {
    final all = await playlists();
    final ok = await Future.wait(all.map((p) => canEditPlaylist(p.id)));
    return [
      for (final (i, p) in all.indexed)
        if (ok[i]) p,
    ];
  }

  /// Who sees playlist [id]: everyone on the server, or these users (true
  /// for those who may edit).
  Future<({bool public, Map<String, bool> shared})> playlistAccess(
    String id,
  ) async {
    final r = await _send('GET', '/Playlists/$id');
    return (
      public: r['OpenAccess'] == true,
      shared: {
        for (final s in (r['Shares'] as List? ?? const []).cast<Map>())
          s['UserId'] as String: s['CanEdit'] == true,
      },
    );
  }

  /// Renames playlist [id] and sets who sees it (owner or Can edit only).
  Future<void> updatePlaylist(
    String id, {
    required String name,
    required bool public,
    Map<String, bool> shared = const {},
  }) => _send(
    'POST',
    '/Playlists/$id',
    body: {
      'Name': name,
      'IsPublic': public,
      'Users': [
        for (final e in shared.entries) {'UserId': e.key, 'CanEdit': e.value},
      ],
    },
  );

  /// Adds songs [ids] to the end of playlist [id].
  Future<void> addToPlaylist(String id, List<String> ids) async {
    for (final some in Jellyfin._hundreds(ids)) {
      await _send('POST', '/Playlists/$id/Items?ids=$some&userId=$userId');
    }
  }

  /// Takes entries out of playlist [id]: each song's `PlaylistItemId`
  /// (a song can be in a playlist twice).
  Future<void> removeFromPlaylist(String id, List<String> entryIds) async {
    for (final some in Jellyfin._hundreds(entryIds)) {
      await _send('DELETE', '/Playlists/$id/Items?entryIds=$some');
    }
  }

  /// Moves entry [entryId] of playlist [id] to place [to] (from 0).
  Future<void> movePlaylistItem(String id, String entryId, int to) =>
      _send('POST', '/Playlists/$id/Items/$entryId/Move/$to');

  /// Sets a playlist's cover through Honu Social, for its owner or a Can
  /// edit friend (Jellyfin lets only admins set pictures itself).
  Future<void> setPlaylistCover(
    String id,
    List<int> bytes, {
    required bool png,
  }) => _send(
    'POST',
    '/HonuSocial/Playlist/$id/Image',
    body: base64Encode(bytes),
    contentType: ContentType('image', png ? 'png' : 'jpeg'),
    timeout: const Duration(seconds: 60),
  );

  /// Who made playlists [ids] and who else may edit them, by id (Honu
  /// Social; Jellyfin's own answers leave the owner out). Playlists it
  /// doesn't know or you can't see are left out. Throws when unreachable.
  Future<Map<String, ({String owner, List<String> editors})>> playlistMakers(
    List<String> ids,
  ) async {
    final r = await _send(
      'GET',
      '/HonuSocial/PlaylistOwners?ids=${ids.join(',')}',
    );
    return {
      for (final p in (r as List).cast<Map>())
        if (p['Owner'] case final String owner)
          p['Id'] as String: (
            owner: owner,
            editors: [
              for (final e in (p['Editors'] as List? ?? const []).cast<Map>())
                e['Name'] as String,
            ],
          ),
    };
  }
}
