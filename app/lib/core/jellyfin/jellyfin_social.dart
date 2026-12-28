// Honu Social: friends, reviews, watch parties, jams; and your profile.
part of 'jellyfin_client.dart';

extension JellyfinSocial on Jellyfin {
  /// Honu Social (the server plugin): checks this device in and returns
  /// your status and your friends'. [idle]: no input for 10 minutes.
  /// Throws [JellyfinError.other] when the plugin isn't installed.
  /// [reading]: the book open in the reader, so friends see it however
  /// long a page takes.
  Future<Map<String, dynamic>> socialFriends({
    bool idle = false,
    String? reading,
  }) async => (await _send(
    'GET',
    '/HonuSocial/Friends?idle=$idle'
        '${reading == null ? '' : '&reading=$reading'}',
  )) as Map<String, dynamic>;

  /// Honu closed or switched profile: you're offline now, not in 40 s.
  Future<void> socialBye() => _send('POST', '/HonuSocial/Bye');

  /// Sets your Honu Social status: Online, Away, Dnd or Invisible.
  Future<void> setSocialStatus(String status) =>
      _send('POST', '/HonuSocial/Status?status=$status');

  /// Titles friends started lately, newest first: item id and who.
  Future<List<({String itemId, List<String> userIds})>> socialRecent() async =>
      [
        for (final r
            in (await _send('GET', '/HonuSocial/Recent') as List).cast<Map>())
          (
            itemId: r['ItemId'] as String,
            userIds: (r['UserIds'] as List).cast<String>(),
          ),
      ];

  /// These items, in this order (ones you can't see are left out).
  Future<List<MediaItem>> itemsById(List<String> ids) async {
    final hundreds = Jellyfin._hundreds(ids).toList();
    final found = {
      // Four hundreds at a time: a long queue is many of them.
      for (var at = 0; at < hundreds.length; at += 4)
        for (final answer in await Future.wait([
          for (final some in hundreds.skip(at).take(4))
            _send('GET', '/Items?userId=$userId&ids=$some&${Jellyfin._fields}'),
        ]))
          for (final i in parseItems(answer)) i.id: i,
    };
    return [for (final id in ids) ?found[id]];
  }

  /// A friend's profile from Honu Social: films and shows they watched,
  /// albums they listened to and books they read lately, and their
  /// favourites (ids; only ones you may see).
  Future<
    ({
      List<String> recent,
      List<String> listened,
      List<String> read,
      List<String> favourites,
      Map<String, double> stars,
    })
  >
  socialFriend(String id) async {
    final r = await _send('GET', '/HonuSocial/Friend/$id');
    List<String> ids(String key) =>
        (r[key] as List? ?? const []).cast<String>();
    return (
      recent: ids('Recent'),
      listened: ids('Listened'),
      read: ids('Read'),
      favourites: ids('Favourites'),
      // Their own ratings, by item, for the posters.
      stars: {
        for (final e in (r['Stars'] as Map? ?? const {}).entries)
          // Older plugins wrote these ids with dashes.
          (e.key as String).replaceAll('-', ''): (e.value as num).toDouble(),
      },
    );
  }

  /// Everyone's reviews of a film or show (Honu Social): yours first.
  /// Throws [JellyfinError.other] without the plugin.
  Future<Reviews> socialReviews(String itemId) async {
    final r = await _send('GET', '/HonuSocial/Reviews/$itemId');
    return (
      average: (r['Average'] as num?)?.toDouble(),
      reviews: [
        for (final v in (r['Reviews'] as List? ?? const []).cast<Map>())
          (
            userId: v['UserId'] as String,
            name: v['Name'] as String? ?? '',
            stars: (v['Stars'] as num).toDouble(),
            text: v['Text'] as String?,
            mine: v['Mine'] == true,
          ),
      ],
    );
  }

  /// Saves your review (½–5 stars, optional words), replacing your old one.
  Future<void> saveReview(String itemId, double stars, String? text) => _send(
    'POST',
    '/HonuSocial/Reviews/$itemId',
    body: {'Stars': stars, 'Text': text},
  );

  /// Deletes your review, or (an admin) [userId]'s.
  Future<void> deleteReview(String itemId, {String? userId}) => _send(
    'DELETE',
    '/HonuSocial/Reviews/$itemId${userId == null ? '' : '?userId=$userId'}',
  );

  /// Tells whoever runs the server about someone: their review of
  /// [itemId], or (null) their name or picture.
  Future<void> report(String userId, String reason, {String? itemId}) => _send(
    'POST',
    '/HonuSocial/Report',
    body: {'UserId': userId, 'ItemId': itemId, 'Reason': reason},
  );

  Future<void> block(String userId, {required bool on}) =>
      _send(on ? 'POST' : 'DELETE', '/HonuSocial/Block/$userId');

  /// A user's profile picture (404 when they have none). A known picture
  /// version ([Jellyfin.userImageTags]) is part of the address, so a new picture
  /// shows instead of the one already drawn.
  /// A JPEG: a phone photo keeps which way up it is (as WebP it lay on its
  /// side).
  String userImageUrl(String userId, {required int maxWidth}) =>
      '$baseUrl/Users/$userId/Images/Primary?maxWidth=$maxWidth&quality=80'
      '${Jellyfin.userImageTags[userId] == null ? '' : '&tag=${Jellyfin.userImageTags[userId]}'}';

  /// This user's record as the server has it now: their name (changed in
  /// Jellyfin's dashboard, maybe) and picture version.
  Future<Map<String, dynamic>> me() async {
    final r = (await _send('GET', '/Users/Me') as Map).cast<String, dynamic>();
    userName = r['Name'] as String? ?? userName;
    // 'none': no picture (the address then finds none, rather than an old
    // picture already drawn at the plain address).
    Jellyfin.userImageTags[userId!] = r['PrimaryImageTag'] as String? ?? 'none';
    return r;
  }

  // Your own profile. Jellyfin 12 lets users change their own name
  // and picture unless an admin turned off their "preference access"
  // (Jellyfin answers 403, as JellyfinError.unauthorized).

  /// Renames you: you sign in with the new name too.
  Future<void> rename(String name) async {
    final record = await me();
    await _send('POST', '/Users/$userId', body: record..['Name'] = name);
    await me();
  }

  /// Makes [bytes] (a JPEG or PNG) your picture.
  Future<void> setPicture(List<int> bytes, {required bool png}) async {
    await _send(
      'POST',
      '/Users/$userId/Images/Primary',
      body: base64Encode(bytes),
      contentType: ContentType('image', png ? 'png' : 'jpeg'),
      timeout: const Duration(seconds: 60),
    );
    await me();
  }

  /// Takes your picture away (your colour shows instead).
  Future<void> removePicture() async {
    await _send('DELETE', '/Users/$userId/Images/Primary');
    await me();
  }

  /// A SyncPlay request (New, Join, Leave, SetNewQueue, Pause, Unpause,
  /// Seek, Ready, Buffering, NextItem, Ping) with its [body].
  Future<void> syncPlay(String what, [Map<String, Object?>? body]) =>
      _send('POST', '/SyncPlay/$what', body: body ?? const {});

  /// The server's clock: when it got the request and when it answered.
  Future<({DateTime received, DateTime sent})> serverTime() async {
    final r = await _send('GET', '/GetUtcTime') as Map;
    return (
      received: DateTime.parse(r['RequestReceptionTime'] as String),
      sent: DateTime.parse(r['ResponseTransmissionTime'] as String),
    );
  }

  // --- Watch parties (Honu Social) -----------------------

  /// The parties you host, are in, or are invited to. A host passes what's
  /// playing ([itemId]), which also keeps the party alive.
  Future<List<Party>> parties({String? itemId}) async => [
    for (final p in (await _send(
      'GET',
      '/HonuSocial/Parties${itemId == null ? '' : '?itemId=$itemId'}',
    ) as List).cast<Map>())
      Party.fromJson(p),
  ];

  Future<Party> startParty(String groupId, String itemId) async =>
      Party.fromJson(
        await _send(
          'POST',
          '/HonuSocial/Party',
          body: {'GroupId': groupId, 'ItemId': itemId},
        ) as Map,
      );

  Future<void> inviteToParty(String id, String userId) =>
      _send('POST', '/HonuSocial/Party/$id/Invite/$userId');

  /// Joins a party you're invited to; null when it's over.
  Future<Party?> joinParty(String id) async {
    try {
      return Party.fromJson(
        await _send('POST', '/HonuSocial/Party/$id/Join') as Map,
      );
    } on JellyfinException catch (e) {
      if (e.missing) return null;
      rethrow;
    }
  }

  Future<void> leaveParty(String id) =>
      _send('POST', '/HonuSocial/Party/$id/Leave');

  Future<void> removeFromParty(String id, String userId) =>
      _send('DELETE', '/HonuSocial/Party/$id/People/$userId');

  Future<void> endParty(String id) => _send('DELETE', '/HonuSocial/Party/$id');

  // --- Jams (Honu Social) ---------------------------------------

  /// The jams you host, are in, or are invited to. A queue already in
  /// [known] isn't sent again.
  Future<List<Jam>> jams([List<Jam> known = const []]) async {
    final have = [for (final j in known) ?j.itemsRev].join(',');
    final all = await _send(
      'GET',
      '/HonuSocial/Jams${have.isEmpty ? '' : '?have=$have'}',
    );
    return [for (final j in (all as List).cast<Map>()) Jam.fromJson(j, known)];
  }

  /// A jam heard about on the Wi-Fi; null when it isn't on this server (or
  /// is over).
  Future<Jam?> jam(String id) async {
    try {
      return Jam.fromJson(await _send('GET', '/HonuSocial/Jam/$id') as Map);
    } on JellyfinException catch (e) {
      if (e.missing) return null;
      rethrow;
    }
  }

  /// Starts a jam on this device with [state] (from [Jellyfin.jamState]).
  Future<Jam> startJam({
    required bool guestsControl,
    required Map<String, Object?> state,
  }) async => Jam.fromJson(
    await _send(
      'POST',
      '/HonuSocial/Jam',
      body: {
        'DeviceId': deviceId,
        'GuestsControl': guestsControl,
        'State': state,
      },
    ) as Map,
  );

  /// The host's check-in: [state] now, commands up to [ack] done. Returns
  /// guests' commands still to do; null once the jam is over.
  Future<List<JamCommand>?> hostJam(
    String id,
    Map<String, Object?> state,
    int ack,
  ) async {
    try {
      final r = await _send(
        'POST',
        '/HonuSocial/Jam/$id/State',
        body: {'State': state, 'Ack': ack},
      );
      return [
        for (final c in (r as List).cast<Map>())
          (
            seq: c['Seq'] as int,
            by: c['By'] as String,
            kind: c['Kind'] as String,
            ids: (c['ItemIds'] as List? ?? const []).cast<String>(),
            volume: c['Volume'] as int? ?? 0,
          ),
      ];
    } on JellyfinException catch (e) {
      if (e.missing) return null;
      rethrow;
    }
  }

  Future<Jam?> joinJam(String id) async {
    try {
      return Jam.fromJson(
        await _send('POST', '/HonuSocial/Jam/$id/Join') as Map,
      );
    } on JellyfinException catch (e) {
      if (e.missing) return null;
      rethrow;
    }
  }

  /// Leaves a jam, or turns down its invite.
  Future<void> leaveJam(String id) =>
      _send('POST', '/HonuSocial/Jam/$id/Leave');

  Future<void> inviteToJam(String id, String userId) =>
      _send('POST', '/HonuSocial/Jam/$id/Invite/$userId');

  Future<void> removeFromJam(String id, String userId) =>
      _send('DELETE', '/HonuSocial/Jam/$id/People/$userId');

  /// A guest's Add (with [ids]), PlayPause, Next, Previous or
  /// Volume.
  Future<void> jamCommand(
    String id,
    String kind, {
    List<String> ids = const [],
    int volume = 0,
  }) => _send(
    'POST',
    '/HonuSocial/Jam/$id/Command',
    body: {'Kind': kind, 'ItemIds': ids, 'Volume': volume},
  );

  Future<void> endJam(String id) => _send('DELETE', '/HonuSocial/Jam/$id');
}
