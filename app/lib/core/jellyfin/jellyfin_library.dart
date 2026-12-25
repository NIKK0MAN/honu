// What's on the server: rows, grids, search, music, books, details.
part of 'jellyfin_client.dart';

extension JellyfinLibrary on Jellyfin {
  /// Started and not finished, most recent first.
  Future<List<MediaItem>> continueWatching() async => parseItems(
    await _send(
      'GET',
      '/UserItems/Resume?userId=$userId&limit=16&mediaTypes=Video&${Jellyfin._fields}',
    ),
  );

  /// The next episode of each show being watched.
  Future<List<MediaItem>> nextUp({String? seriesId}) async => parseItems(
    await _send(
      'GET',
      '/Shows/NextUp?userId=$userId&limit=16&${Jellyfin._fields}'
          '${seriesId == null ? '' : '&seriesId=$seriesId&enableRewatching=true'}',
    ),
  );

  /// First episode of a series (when nothing is "next up" yet).
  Future<MediaItem?> firstEpisode(String seriesId) async {
    final r = await _send(
      'GET',
      '/Shows/$seriesId/Episodes?userId=$userId&limit=1&${Jellyfin._fields}',
    );
    final items = parseItems(r);
    return items.isEmpty ? null : items.first;
  }

  /// A few unwatched movies and series with backdrops, in random order.
  Future<List<MediaItem>> suggestions() async => parseItems(
    await _send(
      'GET',
      '/Items?userId=$userId&recursive=true&includeItemTypes=Movie,Series'
          '&isPlayed=false&imageTypes=Backdrop&sortBy=Random&limit=5&${Jellyfin._fields}',
    ),
  );

  Future<List<Library>> libraries() async {
    final r = await _send('GET', '/UserViews?userId=$userId');
    return [
      for (final v in (r['Items'] as List? ?? const []).cast<Map>())
        (
          id: v['Id'] as String,
          name: v['Name'] as String? ?? '',
          collectionType: v['CollectionType'] as String?,
        ),
    ];
  }

  /// Newest additions to one library (episodes grouped into their series).
  /// [people]: with who made them (a book's author).
  Future<List<MediaItem>> latest(
    String libraryId, {
    bool people = false,
  }) async => parseItems(
    await _send(
      'GET',
      '/Items/Latest?userId=$userId&parentId=$libraryId&limit=16'
          '&${people ? Jellyfin._fields.replaceFirst('=', '=People,') : Jellyfin._fields}',
    ),
  );

  /// How many films, series, albums and books there are ("MovieCount",
  /// "SeriesCount", "AlbumCount", "BookCount").
  Future<Map<String, int>> itemCounts() async {
    final j = await _send('GET', '/Items/Counts?userId=$userId') as Map;
    return {
      for (final e in j.entries)
        if (e.value case final int n) e.key as String: n,
    };
  }

  /// One page of a library grid, and how many items match in total.
  Future<({List<MediaItem> items, int total})> libraryItems(
    Library library,
    LibraryQuery q, {
    required int start,
    int limit = 60,
    String? search,
  }) async {
    final type = library.collectionType == 'tvshows' ? 'Series' : 'Movie';
    final filters = [
      if (q.unwatched) 'IsUnplayed',
      if (q.favourites) 'IsFavorite',
    ];
    final r = await _send(
      'GET',
      '/Items?userId=$userId&parentId=${library.id}&recursive=true'
          '&includeItemTypes=$type&sortBy=${q.sort.by},SortName'
          '&sortOrder=${q.sort.order}&startIndex=$start&limit=$limit'
          // Season counts and the "new" badge need two more fields.
          '&${Jellyfin._fields.replaceFirst('fields=', 'fields=RecursiveItemCount,ChildCount,')}'
          '${filters.isEmpty ? '' : '&filters=${filters.join(',')}'}'
          '${q.genre == null ? '' : '&genres=${Uri.encodeQueryComponent(q.genre!)}'}'
          '${q.decade == null ? '' : '&years=${[for (var y = q.decade!; y < q.decade! + 10; y++) y].join(',')}'}'
          '${Jellyfin._searchTerm(search)}',
    );
    return (items: parseItems(r), total: r['TotalRecordCount'] as int? ?? 0);
  }

  /// Films, series and collections whose name matches [term].
  Future<List<MediaItem>> search(String term) async => parseItems(
    await _send(
      'GET',
      // Films and series, music (albums, artists, songs) and books.
      '/Items?userId=$userId&recursive=true&limit=60'
          '&includeItemTypes=Movie,Series,BoxSet,MusicAlbum,MusicArtist,Audio,Book'
          '&searchTerm=${Uri.encodeQueryComponent(term)}'
          '&fields=ChildCount,Overview,Genres&enableUserData=true&imageTypeLimit=1',
    ),
  );

  /// The films in a collection, in release order.
  Future<List<MediaItem>> collectionItems(String id) async => parseItems(
    await _send(
      'GET',
      '/Items?userId=$userId&parentId=$id'
          '&sortBy=PremiereDate,ProductionYear,SortName&${Jellyfin._fields}',
    ),
  );

  /// Albums newest first (Music › For you).
  Future<List<MediaItem>> latestAlbums(String libraryId) async => parseItems(
    await _send(
      'GET',
      '/Items/Latest?userId=$userId&parentId=$libraryId'
          '&includeItemTypes=MusicAlbum&limit=24&${Jellyfin._fields}',
    ),
  );

  /// Albums of the songs played most recently, without repeats.
  Future<List<MediaItem>> recentlyPlayedAlbums() async {
    final played = parseItems(
      await _send(
        'GET',
        '/Items?userId=$userId&recursive=true&includeItemTypes=Audio'
            '&filters=IsPlayed&sortBy=DatePlayed&sortOrder=Descending&limit=80'
            '&fields=AlbumId',
      ),
    );
    final ids = <String>{for (final t in played) ?t.albumId}.take(24).toList();
    if (ids.isEmpty) return const [];
    return itemsById(ids);
  }

  /// How many albums a music library holds.
  Future<int> albumCount(String libraryId) async {
    final r = await _send(
      'GET',
      '/Items?userId=$userId&parentId=$libraryId&recursive=true'
          '&includeItemTypes=MusicAlbum&limit=0',
    );
    return r['TotalRecordCount'] as int? ?? 0;
  }

  /// A random handful of a music library's albums.
  Future<List<MediaItem>> randomAlbums(String libraryId) async => parseItems(
    await _send(
      'GET',
      '/Items?userId=$userId&parentId=$libraryId&recursive=true'
          '&includeItemTypes=MusicAlbum&sortBy=Random&limit=24&${Jellyfin._fields}',
    ),
  );

  /// An album's or playlist's songs, in order.
  Future<List<MediaItem>> tracks(MediaItem parent) async => parseItems(
    await _send(
      'GET',
      // With their streams: the pod shows their format (FLAC, MP3).
      parent.isPlaylist
          ? '/Playlists/${parent.id}/Items?userId=$userId&${Jellyfin._songFields}'
          : '/Items?userId=$userId&parentId=${parent.id}'
                '&includeItemTypes=Audio'
                '&sortBy=ParentIndexNumber,IndexNumber,SortName&${Jellyfin._songFields}',
    ),
  );

  /// A page of a music library's albums, artists or songs.
  Future<({List<MediaItem> items, int total})> musicItems(
    String libraryId,
    MusicKind kind,
    MusicQuery q, {
    required int start,
    int limit = 60,
  }) async {
    final query =
        'userId=$userId&parentId=$libraryId&sortBy=${q.sort.by}'
        '&sortOrder=${q.sort.order}&startIndex=$start&limit=$limit&${Jellyfin._fields}'
        '${q.favourites ? '&filters=IsFavorite' : ''}'
        '${q.genre == null ? '' : '&genres=${Uri.encodeQueryComponent(q.genre!)}'}'
        '${q.decade == null ? '' : '&years=${[for (var y = q.decade!; y < q.decade! + 10; y++) y].join(',')}'}';
    final r = await _send('GET', switch (kind) {
      MusicKind.artists => '/Artists/AlbumArtists?$query',
      MusicKind.albums =>
        '/Items?recursive=true&includeItemTypes=MusicAlbum&$query',
      MusicKind.songs => '/Items?recursive=true&includeItemTypes=Audio&$query',
    });
    return (items: parseItems(r), total: r['TotalRecordCount'] as int? ?? 0);
  }

  /// Every book in a library (or a page of them), with what the shelf and
  /// details need: authors (People), series, file type (Path).
  Future<({List<MediaItem> items, int total})> books(
    String libraryId, {
    required BookSort sort,
    bool favourites = false,
    String? genre,
    required int start,
    int limit = 200,
    String? search,
  }) async {
    final r = await _send(
      'GET',
      '/Items?userId=$userId&parentId=$libraryId&recursive=true'
          '&includeItemTypes=Book&sortBy=${sort.by}&sortOrder=${sort.order}'
          '&startIndex=$start&limit=$limit'
          '&${Jellyfin._fields.replaceFirst('fields=', 'fields=People,Path,')}'
          '${favourites ? '&filters=IsFavorite' : ''}'
          '${genre == null ? '' : '&genres=${Uri.encodeQueryComponent(genre)}'}'
          '${Jellyfin._searchTerm(search)}',
    );
    return (items: parseItems(r), total: r['TotalRecordCount'] as int? ?? 0);
  }

  /// An artist's albums, newest first.
  Future<List<MediaItem>> artistAlbums(String artistId) async => parseItems(
    await _send(
      'GET',
      '/Items?userId=$userId&recursive=true&includeItemTypes=MusicAlbum'
          '&albumArtistIds=$artistId&sortBy=ProductionYear,SortName'
          '&sortOrder=Descending&${Jellyfin._fields}',
    ),
  );

  /// Albums by others that [artistId] sings or plays on.
  Future<List<MediaItem>> appearsOn(String artistId) async => [
    for (final a in parseItems(
      await _send(
        'GET',
        '/Items?userId=$userId&recursive=true&includeItemTypes=MusicAlbum'
            '&contributingArtistIds=$artistId&sortBy=ProductionYear,SortName'
            '&sortOrder=Descending&${Jellyfin._fields}',
      ),
    ))
      if (!((a.raw['AlbumArtists'] as List?) ?? const []).any(
        (x) => (x as Map)['Id'] == artistId,
      ))
        a,
  ];

  /// All of an artist's songs, album by album.
  Future<List<MediaItem>> artistSongs(String artistId) async => parseItems(
    await _send(
      'GET',
      '/Items?userId=$userId&recursive=true&includeItemTypes=Audio'
          '&artistIds=$artistId'
          '&sortBy=ProductionYear,Album,ParentIndexNumber,IndexNumber'
          '&sortOrder=Descending,Ascending,Ascending,Ascending&${Jellyfin._fields}',
    ),
  );

  /// Your most played songs by [artistId], most first: only ones you've
  /// played, so empty for an artist you haven't.
  Future<List<MediaItem>> artistTopSongs(
    String artistId, {
    int limit = 5,
  }) async => parseItems(
    await _send(
      'GET',
      '/Items?userId=$userId&recursive=true&includeItemTypes=Audio'
          '&artistIds=$artistId&filters=IsPlayed'
          '&sortBy=PlayCount,SortName&sortOrder=Descending,Ascending'
          '&limit=$limit&${Jellyfin._fields}',
    ),
  );

  /// A station of songs like [itemId] (a song, album or artist).
  Future<List<MediaItem>> instantMix(String itemId) async => parseItems(
    await _send(
      'GET',
      '/Items/$itemId/InstantMix?userId=$userId&limit=100&${Jellyfin._fields}',
    ),
  );

  /// A song's lyrics: lines with their start time when synced (otherwise
  /// null times). Empty when the server has none.
  Future<List<({Duration? at, String text})>> lyrics(String trackId) async {
    final Map<String, dynamic> r;
    try {
      r = await _send('GET', '/Audio/$trackId/Lyrics');
    } on JellyfinException {
      return const []; // 404: no lyrics for this song
    }
    return [
      for (final l in (r['Lyrics'] as List? ?? const []).cast<Map>())
        (
          at: l['Start'] == null ? null : _ticksToDuration(l['Start']),
          text: (l['Text'] as String? ?? '').trim(),
        ),
    ];
  }

  /// A song as the original file.
  String audioUrl(MediaItem track) =>
      '$baseUrl/Audio/${track.id}/stream?static=true';

  /// A song for Apple's player (the iPhone): the original file when it's a
  /// kind Apple plays, else turned into AAC by the server, as HLS (Apple's
  /// own streaming; the key in the address reaches its pieces too). No
  /// bitrate cap, so a FLAC plays as the original, not squeezed.
  String appleAudioUrl(MediaItem track) =>
      Uri.parse('$baseUrl/Audio/${track.id}/universal')
          .replace(
            queryParameters: {
              'UserId': ?userId,
              'DeviceId': deviceId,
              'api_key': ?token,
              'Container':
                  'mp3,aac,m4a|aac,m4a|alac,m4b|aac,flac,alac,wav,aiff',
              'TranscodingContainer': 'ts',
              'TranscodingProtocol': 'hls',
              'AudioCodec': 'aac',
              'MaxStreamingBitrate': '400000000',
            },
          )
          .toString();

  /// Genre names used in a library, A–Z.
  /// Kept per library for the session (the sort sheet asks every time it
  /// opens); a failed ask is forgotten, so the next one tries again.
  Future<List<String>> genres(String libraryId) =>
      _genres[libraryId] ??= _fetchGenres(libraryId).catchError((Object e) {
        _genres.remove(libraryId);
        throw e;
      });

  Future<List<String>> _fetchGenres(String libraryId) async {
    final r = await _send(
      'GET',
      '/Genres?userId=$userId&parentId=$libraryId&sortBy=SortName',
    );
    return [
      for (final g in (r['Items'] as List? ?? const []).cast<Map>())
        g['Name'] as String,
    ];
  }

  /// A title's own trailer files on the server.
  Future<List<MediaItem>> localTrailers(String id) async => [
    for (final t in (await _send(
      'GET',
      '/Items/$id/LocalTrailers?userId=$userId',
    ) as List).cast<Map<String, dynamic>>())
      MediaItem(t),
  ];

  /// Everything the details screen shows (people and media info included).
  Future<MediaItem> item(String id) async =>
      MediaItem(await _send('GET', '/Items/$id?userId=$userId'));

  /// The films and series [personId] is in, newest first (Figma 07c).
  Future<List<MediaItem>> personItems(String personId) async => parseItems(
    await _send(
      'GET',
      '/Items?userId=$userId&personIds=$personId&recursive=true'
          '&includeItemTypes=Movie,Series'
          '&sortBy=PremiereDate,ProductionYear,SortName&sortOrder=Descending'
          '&${Jellyfin._fields.replaceFirst('=', '=People,')}',
    ),
  );

  /// More like this: the server's slowest ask (seconds), so asked ahead
  /// (a poster hovered or focused, see ItemMenu) and kept.
  // shortcut: kept for the session, cleared past 200; watched marks on
  // these can lag until the app restarts.
  Future<List<MediaItem>> similar(String id) {
    if (_similar.length > 200) _similar.clear();
    return _similar[id] ??= () async {
      try {
        return parseItems(
          await _send(
            'GET',
            '/Items/$id/Similar?userId=$userId&limit=16&${Jellyfin._fields}',
          ),
        );
      } catch (_) {
        _similar.remove(id); // ask again next time
        rethrow;
      }
    }();
  }

  Future<List<MediaItem>> seasons(String seriesId) async => parseItems(
    await _send(
      'GET',
      '/Shows/$seriesId/Seasons?userId=$userId&${Jellyfin._fields}',
    ),
  );

  Future<List<MediaItem>> episodes(
    String seriesId,
    String seasonId,
  ) async => parseItems(
    await _send(
      'GET',
      '/Shows/$seriesId/Episodes?userId=$userId&seasonId=$seasonId&${Jellyfin._fields}',
    ),
  );

  /// Marks an item (a film, an episode, a whole series) watched or not.
  Future<void> setPlayed(String id, bool played) =>
      _send(played ? 'POST' : 'DELETE', '/UserPlayedItems/$id?userId=$userId');

  Future<void> setFavorite(String id, bool favorite) => _send(
    favorite ? 'POST' : 'DELETE',
    '/UserFavoriteItems/$id?userId=$userId',
  );

  /// A person's photo (cast), [maxWidth] wide.
  String personImageUrl(String id, String tag, {required int maxWidth}) =>
      '$baseUrl/Items/$id/Images/Primary?tag=$tag&maxWidth=$maxWidth&quality=80&format=Webp';

  /// The picture as it is on the server (no resizing or recompressing): for
  /// the big art (split pages, the home hero), always shown in full.
  String fullImageUrl((String, String, String) image) =>
      '$baseUrl/Items/${image.$1}/Images/${image.$2}?tag=${image.$3}';

  /// Image URL; [maxWidth] keeps decoding cheap on the TV's GPU. WebP: about
  /// half a JPEG's bytes (a tenth of a PNG cover's), which is most of the
  /// wait away from home. [jpeg] for a picture the system shows itself.
  String imageUrl(
    (String, String, String) image, {
    required int maxWidth,
    bool jpeg = false,
  }) =>
      '$baseUrl/Items/${image.$1}/Images/${image.$2}'
      '?tag=${image.$3}&maxWidth=$maxWidth'
      // Small tiles hide what 80 loses; the bigger pictures keep 90.
      '&quality=${jpeg || maxWidth > 600 ? 90 : 80}${jpeg ? '' : '&format=Webp'}';

  /// The account's playback preferences (audio and subtitle languages),
  /// as the server's whole UserConfiguration.
  Future<Map<String, dynamic>> userConfiguration() async {
    final r = await _send('GET', '/Users/$userId');
    return Map<String, dynamic>.from(r['Configuration'] as Map? ?? {});
  }

  /// Saves [config] (the whole object, as Jellyfin expects).
  Future<void> saveUserConfiguration(Map<String, dynamic> config) =>
      _send('POST', '/Users/Configuration?userId=$userId', body: config);
}
