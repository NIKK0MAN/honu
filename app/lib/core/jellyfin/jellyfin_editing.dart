// What an admin may change: details, pictures, matches, subtitles.
part of 'jellyfin_client.dart';

extension JellyfinEditing on Jellyfin {
  /// Find subtitles: whether this user may download subtitles
  /// (an admin setting per user) and their preferred subtitle language
  /// (three letters, e.g. "eng"; null when unset).
  Future<({bool allowed, String? language})> subtitleRights() async {
    final r = await _send('GET', '/Users/Me') as Map;
    final policy = r['Policy'] as Map? ?? const {};
    final config = r['Configuration'] as Map? ?? const {};
    final language = config['SubtitleLanguagePreference'] as String?;
    return (
      allowed:
          policy['EnableSubtitleManagement'] == true ||
          policy['IsAdministrator'] == true,
      language: language == null || language.isEmpty ? null : language,
    );
  }

  /// Whether this user is one of the server's admins: only admins may
  /// change metadata and images (Jellyfin's rule).
  Future<bool> isAdmin() async {
    final r = await _send('GET', '/Users/Me') as Map;
    return (r['Policy'] as Map?)?['IsAdministrator'] == true;
  }

  // Editing an item (admins). Jellyfin takes the whole
  // item back, so edits start from its full record.

  /// [id]'s full record, as the editor sends it back.
  Future<Map<String, dynamic>> itemRecord(String id) async =>
      (await _send('GET', '/Items/$id?userId=$userId') as Map)
          .cast<String, dynamic>();

  /// Saves an edited record (see [itemRecord]).
  Future<void> saveItem(String id, Map<String, dynamic> record) =>
      _send('POST', '/Items/$id', body: record);

  /// The age ratings the server offers for [id] (US: G, PG, PG-13…).
  Future<List<String>> ratingOptions(String id) async {
    final r = await _send('GET', '/Items/$id/MetadataEditor') as Map;
    return [
      for (final o
          in (r['ParentalRatingOptions'] as List? ?? const []).cast<Map>())
        o['Name'] as String,
    ];
  }

  /// Pictures the metadata sources offer for [id]'s [type] (Primary,
  /// Backdrop, Logo), best first.
  Future<List<({String url, int? width, int? height, String source})>>
  remoteImages(String id, String type) async {
    final r = await _send(
      'GET',
      '/Items/$id/RemoteImages?type=$type&includeAllLanguages=false&limit=60',
      // The sources are asked live: slower than the server's own answers.
      timeout: const Duration(seconds: 30),
    ) as Map;
    return [
      for (final i in (r['Images'] as List? ?? const []).cast<Map>())
        (
          url: i['Url'] as String,
          width: (i['Width'] as num?)?.toInt(),
          height: (i['Height'] as num?)?.toInt(),
          source: i['ProviderName'] as String? ?? '',
        ),
    ];
  }

  /// Makes [url] (from [remoteImages]) [id]'s [type] picture.
  Future<void> useRemoteImage(String id, String type, String url) => _send(
    'POST',
    '/Items/$id/RemoteImages/Download?type=$type'
        '&imageUrl=${Uri.encodeQueryComponent(url)}',
  );

  /// [id]'s images as the server has them: type, place (backdrops are
  /// numbered), tag and size in pixels.
  Future<List<({String type, int index, String tag, int? width, int? height})>>
  itemImages(String id) async => [
    for (final i
        in (await _send('GET', '/Items/$id/Images') as List).cast<Map>())
      (
        type: i['ImageType'] as String? ?? '',
        index: i['ImageIndex'] as int? ?? 0,
        tag: i['ImageTag'] as String? ?? '',
        width: i['Width'] as int?,
        height: i['Height'] as int?,
      ),
  ];

  /// One of [id]'s images, as a picture address ([index]: which backdrop).
  String itemImageUrl(
    String id,
    String type,
    int index,
    String tag, {
    required int maxWidth,
  }) =>
      '$baseUrl/Items/$id/Images/$type/$index?tag=$tag&maxWidth=$maxWidth'
      '&quality=90';

  /// Removes one of [id]'s images (admins only).
  Future<void> deleteImage(String id, String type, int index) =>
      _send('DELETE', '/Items/$id/Images/$type/$index');

  /// Gives [id] a new [type] picture with [save] ([useRemoteImage] or
  /// [uploadImage]) so that it lasts. Jellyfin's library scan always takes
  /// back a picture file kept in the item's own folder (cover.jpg next to the
  /// songs) over one saved anywhere else, and a lock doesn't stop it, so that
  /// file is removed first. If [save] then fails, the old picture goes back.
  Future<void> replaceImage(
    String id,
    String type,
    Future<void> Function() save,
  ) async {
    final folder = (await itemRecord(id))['Path'] as String?;
    final old = [
      for (final i
          in (await _send('GET', '/Items/$id/Images') as List).cast<Map>())
        if (i['ImageType'] == type && i['ImageIndex'] == 0)
          i['Path'] as String?,
    ].firstOrNull;
    if (folder == null || old == null || !old.startsWith(folder)) return save();
    var bytes = <int>[];
    try {
      final req = await _http.getUrl(
        Uri.parse('$baseUrl/Items/$id/Images/$type/0'),
      );
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = [await for (final part in atMost(res, 64 << 20)) ...part];
      if (res.statusCode < 400) bytes = body;
    } on Object {
      // Unreadable: kept as it is below.
    }
    // Without the old picture in hand there'd be nothing to put back.
    if (bytes.isEmpty) return save();
    await deleteImage(id, type, 0);
    try {
      await save();
    } catch (_) {
      await uploadImage(
        id,
        type,
        bytes,
        png: old.toLowerCase().endsWith('.png'),
      );
      rethrow;
    }
  }

  /// Uploads [bytes] (a JPEG or PNG) as [id]'s [type] image (admins only).
  Future<void> uploadImage(
    String id,
    String type,
    List<int> bytes, {
    required bool png,
  }) => _send(
    'POST',
    '/Items/$id/Images/$type',
    body: base64Encode(bytes),
    contentType: ContentType('image', png ? 'png' : 'jpeg'),
    timeout: const Duration(seconds: 60),
  );

  /// Matches in the metadata sources for an item of [type] (Movie, Series,
  /// BoxSet, MusicAlbum, MusicArtist, Book) by [name] and [year].
  Future<List<Map<String, dynamic>>> identifySearch(
    String id,
    String type,
    String name,
    int? year,
  ) async {
    final r = await _send(
      'POST',
      '/Items/RemoteSearch/$type',
      body: {
        'ItemId': id,
        'SearchInfo': {'Name': name, 'Year': ?year},
      },
      timeout: const Duration(seconds: 30),
    ) as List;
    return [for (final m in r.cast<Map>()) m.cast<String, dynamic>()];
  }

  /// Re-matches [id] to [match] (from [identifySearch]): its details, and
  /// its images too when [replaceImages].
  Future<void> identifyApply(
    String id,
    Map<String, dynamic> match, {
    bool replaceImages = true,
  }) => _send(
    'POST',
    '/Items/RemoteSearch/Apply/$id?replaceAllImages=$replaceImages',
    body: match,
  );

  /// Fetches [id]'s details and images again from the metadata sources.
  /// Without [replace], what it has is kept (your edits) and only what's
  /// missing is filled in; with it, everything is replaced.
  Future<void> refreshItem(String id, {required bool replace}) => _send(
    'POST',
    '/Items/$id/Refresh?metadataRefreshMode=FullRefresh'
        '&imageRefreshMode=FullRefresh'
        '&replaceAllMetadata=$replace&replaceAllImages=$replace',
  );

  /// Languages the server knows, by name, with the code searches take.
  Future<List<({String name, String code})>> subtitleLanguages() async {
    final r = await _send('GET', '/Localization/Cultures') as List;
    return [
      for (final c in r.cast<Map>())
        if (c['ThreeLetterISOLanguageName'] case final String code
            when code.isNotEmpty)
          (name: c['DisplayName'] as String? ?? code, code: code),
    ]..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Subtitles the server's providers (OpenSubtitles) have for [itemId] in
  /// [language]; empty when there's no provider.
  Future<List<RemoteSubtitle>> searchSubtitles(
    String itemId,
    String language,
  ) async {
    final r = await _send(
      'GET',
      '/Items/$itemId/RemoteSearch/Subtitles/$language',
      timeout: const Duration(seconds: 45),
    ) as List;
    return [
      for (final s in r.cast<Map>())
        (
          id: s['Id'] as String,
          name: s['Name'] as String? ?? '',
          provider: s['ProviderName'] as String?,
          format: s['Format'] as String?,
          downloads: (s['DownloadCount'] as num?)?.toInt(),
          perfect: s['IsHashMatch'] == true,
          hearingImpaired: s['HearingImpaired'] == true,
          machine: s['MachineTranslated'] == true || s['AiTranslated'] == true,
        ),
    ];
  }

  /// Downloads subtitle [id] to the server, next to [itemId]'s file.
  Future<void> downloadSubtitle(String itemId, String id) => _send(
    'POST',
    '/Items/$itemId/RemoteSearch/Subtitles/${Uri.encodeComponent(id)}',
    timeout: const Duration(seconds: 45),
  );
}
