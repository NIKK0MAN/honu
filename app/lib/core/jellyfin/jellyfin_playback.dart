// Playing: how to play an item, reports, your other devices, files.
part of 'jellyfin_client.dart';

extension JellyfinPlayback on Jellyfin {
  /// Tells the server this device can be controlled from your other
  /// devices: it plays music and takes play, pause, skip, seek and
  /// stop commands over the live connection.
  Future<void> reportCapabilities() => _send(
    'POST',
    '/Sessions/Capabilities/Full',
    body: {
      'PlayableMediaTypes': ['Audio'],
      // Shuffle, repeat and volume, changed from your other devices.
      'SupportedCommands': const [
        'SetRepeatMode',
        'SetShuffleQueue',
        'SetVolume',
      ],
      'SupportsMediaControl': true,
      'SupportsPersistentIdentifier': true,
    },
  );

  /// Asks the server how to play [item]. [maxBitrate] in
  /// bits per second caps the quality (null: original); above the file's
  /// own bitrate the original plays.
  ///
  /// [audioIndex] and [subtitleIndex] (−1 = off) pick tracks; left out,
  /// the server picks them from the profile's language settings.
  /// [version]: which of the film's files (a media source id); its own by
  /// default.
  Future<PlaybackSource> playbackSource(
    MediaItem item, {
    int? maxBitrate,
    int? audioIndex,
    int? subtitleIndex,
    String? version,
    bool convertHdr = false,
  }) async {
    final sourceId = version ?? item.id;
    final r = await _send(
      'POST',
      // Jellyfin only honours track choices when the file version is named
      // too (checked against the server: without it, track 1 every time).
      '/Items/${item.id}/PlaybackInfo?userId=$userId&mediaSourceId=$sourceId'
          '&maxStreamingBitrate=${maxBitrate ?? 400000000}'
          '${audioIndex == null ? '' : '&audioStreamIndex=$audioIndex'}'
          '${subtitleIndex == null ? '' : '&subtitleStreamIndex=$subtitleIndex'}',
      body: {
        'UserId': userId,
        // "Original" still sends a ceiling, well above any file.
        'MaxStreamingBitrate': maxBitrate ?? 400000000,
        'DeviceProfile': _deviceProfile(convertHdr: convertHdr),
        'EnableDirectPlay': true,
        'EnableDirectStream': true,
        'EnableTranscoding': true,
        'AutoOpenLiveStream': false,
        'MediaSourceId': sourceId,
        'AudioStreamIndex': ?audioIndex,
        'SubtitleStreamIndex': ?subtitleIndex,
      },
    );
    final source = ((r['MediaSources'] as List?)?.firstOrNull as Map?) ?? {};
    final id = source['Id'] as String? ?? item.id;
    final session = r['PlaySessionId'] as String?;
    final transcode = source['TranscodingUrl'] as String?;
    final streams = [
      for (final m in (source['MediaStreams'] as List? ?? const []).cast<Map>())
        if (m['Type'] == 'Audio' || m['Type'] == 'Subtitle') MediaTrack(m),
    ];
    final sub = subtitleIndex ?? source['DefaultSubtitleStreamIndex'] as int?;
    final direct =
        !(source['SupportsDirectPlay'] == false && transcode != null);
    return (
      url: direct
          ? '$baseUrl/Videos/${item.id}/stream?static=true&mediaSourceId=$id'
                '${session == null ? '' : '&playSessionId=$session'}'
          : '$baseUrl$transcode',
      direct: direct,
      mediaSourceId: id,
      playSessionId: session,
      audio: [
        for (final t in streams)
          if (t.isAudio) t,
      ],
      subtitles: [
        for (final t in streams)
          if (!t.isAudio) t,
      ],
      audioIndex: audioIndex ?? source['DefaultAudioStreamIndex'] as int?,
      subtitleIndex: sub == null || sub < 0 ? null : sub,
    );
  }

  /// One tile image of [item]'s scrub previews.
  String trickplayTileUrl(MediaItem item, Trickplay t, int tile) =>
      '$baseUrl/Videos/${item.id}/Trickplay/${t.width}/$tile.jpg'
      '?mediaSourceId=${item.id}';

  /// A text subtitle track as WebVTT, converted by the server whatever
  /// its format (for Honu to draw itself).
  Future<String> subtitleText(
    String itemId,
    String mediaSourceId,
    int index,
  ) async {
    final req = await _http.getUrl(
      Uri.parse(
        '$baseUrl/Videos/$itemId/$mediaSourceId/Subtitles/$index/0/Stream.vtt',
      ),
    );
    headers.forEach(req.headers.set);
    final res = await req.close().timeout(const Duration(seconds: 15));
    final text = await Jellyfin._text(res, const Duration(seconds: 15));
    if (res.statusCode >= 400) {
      throw JellyfinException(
        JellyfinError.other,
        'subtitles ${res.statusCode}',
      );
    }
    return text;
  }

  /// The episode after [episode] in its series, or null at the end.
  Future<MediaItem?> episodeAfter(MediaItem episode) async {
    final series = episode.seriesId;
    if (series == null) return null;
    final around = parseItems(
      await _send(
        'GET',
        '/Shows/$series/Episodes?userId=$userId&adjacentTo=${episode.id}'
            '&${Jellyfin._fields}',
      ),
    );
    final i = around.indexWhere((e) => e.id == episode.id);
    return i >= 0 && i + 1 < around.length ? around[i + 1] : null;
  }

  /// The parts worth skipping: intros, recaps and credits, as
  /// a segment plugin (Intro Skipper) marked them; none without one.
  Future<List<({String type, Duration start, Duration end})>> mediaSegments(
    String id,
  ) async {
    final r = await _send(
      'GET',
      '/MediaSegments/$id?includeSegmentTypes=Intro'
          '&includeSegmentTypes=Recap&includeSegmentTypes=Outro',
    );
    return [
      for (final s in ((r as Map)['Items'] as List? ?? const []).cast<Map>())
        (
          type: s['Type'] as String? ?? '',
          start: Duration(microseconds: (s['StartTicks'] as num? ?? 0) ~/ 10),
          end: Duration(microseconds: (s['EndTicks'] as num? ?? 0) ~/ 10),
        ),
    ];
  }

  /// Tells the server what's playing and where, so resume
  /// points and watched state follow you to other devices. [phase] is
  /// started, progress or stopped; Jellyfin marks an item watched itself
  /// when it stops near the end.
  Future<void> reportPlayback(
    PlaybackPhase phase,
    MediaItem item,
    Duration position, {
    bool paused = false,
    PlaybackSource? source,
    List<String>? queue,

    /// Music's repeat (RepeatNone, RepeatAll, RepeatOne) and shuffle, so
    /// your other devices can show and change them.
    String? repeat,
    bool? shuffle,

    /// Honu's volume (0–1), likewise.
    double? volume,
  }) => _send(
    'POST',
    switch (phase) {
      PlaybackPhase.started => '/Sessions/Playing',
      PlaybackPhase.progress => '/Sessions/Playing/Progress',
      PlaybackPhase.stopped => '/Sessions/Playing/Stopped',
    },
    body: {
      'ItemId': item.id,
      'MediaSourceId': source?.mediaSourceId ?? item.id,
      'PlaySessionId': ?source?.playSessionId,
      'PositionTicks': position.inMicroseconds * 10,
      'IsPaused': paused,
      'CanSeek': true,
      'PlayMethod': source == null || source.direct
          ? 'DirectPlay'
          : 'Transcode',
      'RepeatMode': ?repeat,
      if (shuffle != null) 'ShuffleMode': shuffle ? 'Shuffle' : 'Sorted',
      if (volume != null) 'VolumeLevel': (volume * 100).round(),
      if (queue != null)
        'NowPlayingQueue': [
          for (final (i, id) in queue.indexed)
            {'Id': id, 'PlaylistItemId': 'q$i'},
        ],
    },
  );

  /// Your other devices: every session of yours but this one, with
  /// what each is playing. Only your own, even for an admin (who may
  /// control everyone's).
  Future<List<OtherDevice>> otherDevices() async {
    final r = await _send(
      'GET',
      '/Sessions?controllableByUserId=$userId&activeWithinSeconds=600',
    ) as List;
    // Honu devices share their queues (Honu Social): the server keeps one
    // only from a device's last stopped song, often stale.
    // Asked only when another device plays music: this goes out every 10 s.
    final music = r.cast<Map>().any(
      (s) =>
          s['UserId'] == userId &&
          s['DeviceId'] != deviceId &&
          (s['NowPlayingItem'] as Map?)?['Type'] == 'Audio',
    );
    final shared = music ? await sharedQueues() : null;
    for (final s in r.cast<Map>()) {
      if (s['LastPlaybackCheckIn'] case final String at) {
        checkIns[s['Id'] as String] = at;
      }
    }
    return [
      for (final s in r.cast<Map>())
        if (s['UserId'] == userId &&
            s['DeviceId'] != deviceId &&
            s['SupportsRemoteControl'] == true)
          _device(
            s,
            // What a device shares is its music: a film's state is the
            // server's.
            (s['NowPlayingItem'] as Map?)?['Type'] == 'Audio'
                ? shared ?? const {}
                : const {},
          ),
    ];
  }

  OtherDevice _device(
    Map s,
    Map<
      String,
      ({List<String> ids, int index, Duration? position, bool playing})
    >
    shared,
  ) => (
    sessionId: s['Id'] as String,
    name: repairText(
      s['DeviceName'] as String? ?? s['Client'] as String? ?? '',
    ),
    playing: switch (s['NowPlayingItem']) {
      final Map i => MediaItem(i.cast<String, dynamic>()),
      _ => null,
    },
    // What the device shared is exact; the server's is from its last
    // report (up to 10 s old).
    paused: shared[s['DeviceId']]?.position != null
        ? !shared[s['DeviceId']]!.playing
        : (s['PlayState'] as Map?)?['IsPaused'] == true,
    position:
        shared[s['DeviceId']]?.position ??
        Duration(
          microseconds:
              (((s['PlayState'] as Map?)?['PositionTicks'] as num?) ?? 0) ~/ 10,
        ),
    queue:
        shared[s['DeviceId']]?.ids ??
        [
          for (final q
              in (s['NowPlayingQueue'] as List? ?? const []).cast<Map>())
            q['Id'] as String,
        ],
    queueIndex: shared[s['DeviceId']]?.index,
    repeat: (s['PlayState'] as Map?)?['RepeatMode'] as String?,
    shuffle: switch ((s['PlayState'] as Map?)?['ShuffleMode']) {
      'Shuffle' => true,
      'Sorted' => false,
      _ => null,
    },
    volume: switch ((s['PlayState'] as Map?)?['VolumeLevel']) {
      final num v => v / 100,
      _ => null,
    },
  );

  // --- SyncPlay (watch parties' sync, Jellyfin's own) -----------------------

  /// This device's music queue changed: shared with your other
  /// devices through Honu Social. Quietly does nothing without it.
  Future<void> shareQueue(
    List<String> ids,
    int index, {
    Duration position = Duration.zero,
    bool playing = false,
  }) async {
    try {
      await _send(
        'POST',
        '/HonuSocial/Queue',
        body: {
          'DeviceId': deviceId,
          'ItemIds': ids,
          'Index': index,
          // Where in the song, and whether it's moving on: another device
          // taking the music over starts at the right moment.
          'PositionMs': position.inMilliseconds,
          'Playing': playing,
        },
      );
    } on Object {
      // An older Honu Social (or none), or offline: the server's own queue
      // is used. Never thrown: nothing waits on this.
    }
  }

  /// Your devices' shared queues, by device id (empty without Honu Social):
  /// each one's [position] is where it is now (moved on by the time since
  /// it shared it, while playing), or null from an older Honu Social.
  Future<
    Map<
      String,
      ({List<String> ids, int index, Duration? position, bool playing})
    >
  >
  sharedQueues() async {
    try {
      final r = await _send('GET', '/HonuSocial/Queues') as List;
      return {
        for (final q in r.cast<Map>())
          q['DeviceId'] as String: () {
            final playing = q['Playing'] == true;
            final at = q['PositionMs'] as num?;
            final age = (q['AgeMs'] as num? ?? 0).toInt();
            return (
              ids: (q['ItemIds'] as List? ?? const []).cast<String>(),
              index: (q['Index'] as num? ?? 0).toInt(),
              position: at == null
                  ? null
                  : Duration(milliseconds: at.toInt() + (playing ? age : 0)),
              playing: playing,
            );
          }(),
      };
    } on Object {
      return const {};
    }
  }

  /// Controls another of your devices: [command] is PlayPause, Pause,
  /// Unpause, NextTrack, PreviousTrack, Stop or Seek (to [at]).
  Future<void> controlDevice(
    String sessionId,
    String command, {
    Duration? at,
  }) => _send(
    'POST',
    '/Sessions/$sessionId/Playing/$command'
        '${at == null ? '' : '?seekPositionTicks=${at.inMicroseconds * 10}'}',
  );

  /// A general command ([name] with [arguments]) to another of your
  /// devices: SetRepeatMode, SetShuffleQueue.
  Future<void> commandDevice(
    String sessionId,
    String name,
    Map<String, String> arguments,
  ) => _send(
    'POST',
    '/Sessions/$sessionId/Command',
    body: {'Name': name, 'Arguments': arguments},
  );

  /// Starts [ids] on another of your devices, from [start] at [at]; or,
  /// with [command] PlayNext or PlayLast, adds them to its queue.
  Future<void> playOnDevice(
    String sessionId,
    List<String> ids, {
    int start = 0,
    Duration at = Duration.zero,
    String command = 'PlayNow',
  }) async {
    // PlayNext puts each hundred before the last one sent.
    if (command == 'PlayNext') {
      for (final some in Jellyfin._hundreds(ids).toList().reversed) {
        await _send(
          'POST',
          '/Sessions/$sessionId/Playing?playCommand=PlayNext&itemIds=$some',
        );
      }
      return;
    }
    // shortcut: far into a long queue, only the 20 songs before the playing
    // one go along; send the rest too if anyone misses them.
    final from = start < 100 ? 0 : start - 20;
    var first = command == 'PlayNow';
    for (final some in Jellyfin._hundreds(ids.sublist(from))) {
      await _send(
        'POST',
        '/Sessions/$sessionId/Playing'
            '?playCommand=${first ? command : 'PlayLast'}&itemIds=$some'
            '${first ? '&startIndex=${start - from}'
                      '&startPositionTicks=${at.inMicroseconds * 10}' : ''}',
      );
      first = false;
    }
  }

  /// Saves an item's original file (a book) to [to], via a temporary file
  /// so a broken download never leaves half a book behind.
  Future<File> downloadTo(String itemId, File to) async {
    final part = File('${to.path}.part');
    if (_unsure) await findServer();
    try {
      final req = await _http.getUrl(
        Uri.parse('$baseUrl/Items/$itemId/Download'),
      );
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode == 401 || res.statusCode == 403) {
        throw JellyfinException(JellyfinError.unauthorized);
      }
      if (res.statusCode >= 400) {
        throw JellyfinException(
          JellyfinError.other,
          'download $itemId -> ${res.statusCode}',
        );
      }
      await part.parent.create(recursive: true);
      await atMost(
        res.timeout(const Duration(seconds: 20)),
        4 << 30,
      ).pipe(part.openWrite());
      return await part.rename(to.path);
    } on SocketException catch (e) {
      throw JellyfinException(JellyfinError.unreachable, e.message);
    } on TimeoutException {
      throw JellyfinException(JellyfinError.unreachable, 'timed out');
    } finally {
      // Not left on a disk it may have filled.
      if (part.existsSync()) part.deleteSync();
    }
  }

  /// Part of a book's file (from [from] up to [to]) and the whole's size,
  /// for its page count. Throws if the server would send all of it.
  Future<({Uint8List bytes, int size})> bookPart(
    String itemId,
    int from,
    int to,
  ) async {
    const wait = Duration(seconds: 20);
    if (_unsure) await findServer();
    final req = await _http.getUrl(
      Uri.parse('$baseUrl/Items/$itemId/Download'),
    );
    headers.forEach(req.headers.set);
    req.headers
      ..set('Range', 'bytes=$from-${to - 1}')
      ..set('Accept-Encoding', 'identity');
    final res = await req.close().timeout(wait);
    // "bytes 0-999/12345"
    final size = int.tryParse(
      res.headers.value('content-range')?.split('/').last ?? '',
    );
    if (res.statusCode != 206 || size == null) {
      await res.listen(null).cancel(); // not the whole file, thanks
      throw JellyfinException(
        JellyfinError.other,
        'part of $itemId -> ${res.statusCode}',
      );
    }
    final bytes = BytesBuilder(copy: false);
    await for (final part in res.timeout(wait)) {
      bytes.add(part);
      if (bytes.length > to - from) {
        throw JellyfinException(
          JellyfinError.other,
          '$itemId: more than asked',
        );
      }
    }
    return (bytes: bytes.takeBytes(), size: size);
  }
}
