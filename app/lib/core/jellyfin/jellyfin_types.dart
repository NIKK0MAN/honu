// What the server's answers become: items, tracks, queries, parties, jams.
part of 'jellyfin_client.dart';

/// What a server says about itself before sign-in.
class ServerInfo {
  ServerInfo({
    required this.address,
    required this.id,
    required this.name,
    required this.version,
  });

  final String address;
  final String id;
  final String name;
  final String version;

  int get major => int.tryParse(version.split('.').first) ?? 0;
  bool get supported => major >= minimumJellyfinMajor;

  /// "192.168.1.20 · JELLYFIN 12.1" style line (shown as a label).
  String get summary {
    final host = Uri.parse(address).host;
    final short = version.split('.').take(2).join('.');
    return '$host · Jellyfin $short';
  }
}

/// Turns what someone typed into a server URL: adds http:// and Jellyfin's
/// port 8096 when missing, and drops a trailing slash.
Uri normalizeServerAddress(String input) {
  var text = input.trim();
  if (!text.contains('://')) text = 'http://$text';
  var uri = Uri.parse(text);
  // Jellyfin's default port, unless one was typed or it's https (443).
  if (!uri.hasPort && uri.scheme == 'http') uri = uri.replace(port: 8096);
  final path = uri.path.endsWith('/')
      ? uri.path.substring(0, uri.path.length - 1)
      : uri.path;
  return uri.replace(path: path);
}

/// Text another app sent in a header as raw UTF-8 that the server read
/// as Latin-1 ("Alexâ\u0080\u0099s MacBook" for "Alex’s MacBook"):
/// decoded again properly. Anything else comes back as it was.
String repairText(String text) {
  if (!text.codeUnits.any((c) => c >= 0x80 && c <= 0xFF)) return text;
  try {
    return utf8.decode(latin1.encode(text));
  } on Object {
    return text;
  }
}

/// What your other devices call this one. iOS keeps its name to itself (every
/// one answers "localhost").
String get _deviceName => !Platform.isIOS
    ? Platform.localHostname
    : isTablet
    ? 'iPad'
    : 'iPhone';

/// The value Jellyfin expects in the `Authorization` header.
String authHeader({required String deviceId, String? token}) =>
    'MediaBrowser Client="Honu", Device="$_deviceName", '
    'DeviceId="$deviceId", Version="$honuVersion"'
    '${token == null ? '' : ', Token="$token"'}';

/// Preview thumbnails for scrubbing: [columns] × [rows] thumbnails of
/// [width] × [height] per tile image, one every [interval].
class Trickplay {
  Trickplay({
    required this.width,
    required this.height,
    required this.columns,
    required this.rows,
    required this.count,
    required this.interval,
  });

  final int width, height, columns, rows, count;
  final Duration interval;

  /// Which tile image holds the thumbnail for [at], and where in it.
  ({int tile, int column, int row}) at(Duration at) {
    final i = (at.inMilliseconds ~/ interval.inMilliseconds).clamp(
      0,
      count - 1,
    );
    final perTile = columns * rows;
    final inTile = i % perTile;
    return (
      tile: i ~/ perTile,
      column: inTile % columns,
      row: inTile ~/ columns,
    );
  }
}

const _tags = 'b|big|code|em|font|i|nobr|s|small|strike|strong|tt|u';
final _styling = RegExp('(</?)(?:$_tags|a)(?=[\\s/>])', caseSensitive: false);
final _notLinks = RegExp('(</?)(?:$_tags)(?=[\\s/>])', caseSensitive: false);

/// [html] with its bold, italics and links as plain spans: Honu shows none,
/// and left open the parser copies each into every paragraph after, which can
/// turn a few KB into gigabytes. Renamed, as taking them out could put a new
/// one together from what's left. [links]: those stay.
String withoutStyling(String html, {bool links = false}) =>
    html.replaceAllMapped(links ? _notLinks : _styling, (m) => '${m[1]}span');

/// Ticks (100 ns, Jellyfin's unit) as a duration.
Duration fromTicks(Object? ticks) => ticks is num && ticks.isFinite
    ? Duration(microseconds: ticks ~/ 10)
    : Duration.zero;

/// One movie, series or episode, as the screens need it.
class MediaItem {
  MediaItem(this.raw);

  /// The server's BaseItemDto, kept whole so screens can read more later.
  final Map<String, dynamic> raw;

  String get id => raw['Id'] as String;
  String get type => raw['Type'] as String? ?? '';
  bool get isEpisode => type == 'Episode';
  bool get isSeries => type == 'Series';
  bool get isCollection => type == 'BoxSet';
  bool get isAlbum => type == 'MusicAlbum';
  bool get isTrack => type == 'Audio';
  bool get isPlaylist => type == 'Playlist';
  bool get isArtist => type == 'MusicArtist';
  bool get isBook => type == 'Book';

  /// A book's author: its "Author" person (how Jellyfin keeps book writers),
  /// else a writer, else its album artist.
  String? get author {
    final people = (raw['People'] as List? ?? const []).cast<Map>();
    for (final role in ['Author', 'Writer']) {
      final who = people.where((p) => p['Type'] == role).firstOrNull;
      if (who?['Name'] case final String name) return name;
    }
    return raw['AlbumArtist'] as String? ??
        ((raw['Artists'] as List?)?.firstOrNull as String?);
  }

  /// A book's series and its place in it ("Riverlands", 2).
  ({String name, int? number})? get bookSeries {
    final name = raw['SeriesName'] as String?;
    return name == null || name.isEmpty
        ? null
        : (name: name, number: raw['IndexNumber'] as int?);
  }

  /// A book's file type, from its file's extension ("EPUB", "PDF").
  String? get bookFormat {
    final path = (raw['Path'] as String?) ?? '';
    final dot = path.lastIndexOf('.');
    return dot < 0 || dot < path.length - 6
        ? null
        : path.substring(dot + 1).toUpperCase();
  }

  /// A song's (or album's) album artist, else its first artist, to open
  /// their page: the one [artist] names.
  ({String id, String name})? get artistRef {
    for (final key in ['AlbumArtists', 'ArtistItems']) {
      final first = (raw[key] as List?)?.firstOrNull as Map?;
      if (first?['Id'] case final String id) {
        return (id: id, name: first!['Name'] as String? ?? '');
      }
    }
    return null;
  }

  /// The album's (or track's) artist.
  String? get artist =>
      raw['AlbumArtist'] as String? ??
      ((raw['Artists'] as List?)?.firstOrNull as String?);
  String? get albumId => raw['AlbumId'] as String?;

  /// Its entry in a playlist (from a playlist's songs): what moving or
  /// removing it there names.
  String? get playlistItemId => raw['PlaylistItemId'] as String?;
  String? get album => raw['Album'] as String?;
  String get name => raw['Name'] as String? ?? '';
  String? get seriesId => raw['SeriesId'] as String?;

  /// The description as plain text: some sources (Calibre, for books) send
  /// HTML; paragraphs and line breaks become new lines, tags go.
  String? get overview {
    final text = raw['Overview'] as String?;
    if (text == null || !text.contains(RegExp('[<&]'))) return text;
    // The parser decodes every entity (&rsquo;, &#160;, …).
    return html
        .parseFragment(
          // No description is that long, and pages read it as they're drawn.
          withoutStyling(text.length > 10000 ? text.substring(0, 10000) : text)
              .replaceAll(
                RegExp(r'<br\s*/?>|</p>|</div>|</li>', caseSensitive: false),
                '\n',
              ),
        )
        .text!
        .replaceAll('\u00a0', ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  /// A book's from its file can be nonsense (101): none, then.
  int? get year => switch (raw['ProductionYear']) {
    final int y when !isBook || y >= 1000 => y,
    _ => null,
  };
  double? get rating => (raw['CommunityRating'] as num?)?.toDouble();
  List<String> get genres => [...?(raw['Genres'] as List?)?.cast<String>()];

  /// Series name for episodes, otherwise the item's own name.
  String get title => isEpisode ? raw['SeriesName'] as String? ?? name : name;

  /// "S2 · E5 Undertow" for episodes.
  String? get episodeLine => isEpisode
      ? 'S${raw['ParentIndexNumber'] ?? '?'} · E${raw['IndexNumber'] ?? '?'} $name'
      : null;

  Map get _user => raw['UserData'] as Map? ?? const {};

  // Jellyfin ticks are 100 ns.
  Duration get runtime => fromTicks(raw['RunTimeTicks']);
  Duration get position => fromTicks(_user['PlaybackPositionTicks']);

  /// 0..1 watched, or null when not started.
  double? get progress {
    final p = (_user['PlayedPercentage'] as num?)?.toDouble();
    return p == null || p == 0 ? null : p / 100;
  }

  String? _tag(String type) => (raw['ImageTags'] as Map?)?[type] as String?;

  /// (item id, image type, tag) of the best 16:9 picture: an episode's still,
  /// then thumbs and backdrops of the item or its series.
  (String, String, String)? get wideImage {
    final backdrops = raw['BackdropImageTags'] as List?;
    final parentBackdrops = raw['ParentBackdropImageTags'] as List?;
    if (isEpisode && _tag('Primary') != null) {
      return (id, 'Primary', _tag('Primary')!);
    }
    if (_tag('Thumb') != null) return (id, 'Thumb', _tag('Thumb')!);
    if (raw['ParentThumbImageTag'] != null) {
      return (
        raw['ParentThumbItemId'] as String,
        'Thumb',
        raw['ParentThumbImageTag'] as String,
      );
    }
    if (backdrops?.isNotEmpty ?? false) {
      return (id, 'Backdrop', backdrops!.first as String);
    }
    if (parentBackdrops?.isNotEmpty ?? false) {
      return (
        raw['ParentBackdropItemId'] as String,
        'Backdrop',
        parentBackdrops!.first as String,
      );
    }
    return null;
  }

  /// All its backdrops (its own, else its series'), in order.
  List<(String, String, String)> get backdrops {
    final own = (raw['BackdropImageTags'] as List? ?? const []).cast<String>();
    // The index picks which one: the tag alone doesn't (the server sends
    // the first backdrop for any tag).
    if (own.isNotEmpty) {
      return [for (final (i, t) in own.indexed) (id, 'Backdrop/$i', t)];
    }
    final parent = (raw['ParentBackdropImageTags'] as List? ?? const [])
        .cast<String>();
    final from = raw['ParentBackdropItemId'] as String?;
    return from == null
        ? const []
        : [for (final (i, t) in parent.indexed) (from, 'Backdrop/$i', t)];
  }

  /// Full-screen art for the hero: the item's (or its series') backdrop.
  (String, String, String)? get backdrop {
    final own = raw['BackdropImageTags'] as List?;
    if (own?.isNotEmpty ?? false) return (id, 'Backdrop', own!.first as String);
    final parent = raw['ParentBackdropImageTags'] as List?;
    return parent?.isNotEmpty ?? false
        ? (
            raw['ParentBackdropItemId'] as String,
            'Backdrop',
            parent!.first as String,
          )
        : null;
  }

  String? get officialRating => raw['OfficialRating'] as String?;
  bool get isFavorite => _user['IsFavorite'] == true;
  bool get played => _user['Played'] == true;

  /// Updates this copy right away after a change the server accepted (or is
  /// about to), so every screen showing it agrees without reloading.
  void setUserData({bool? played, bool? favorite}) {
    final data = Map<String, dynamic>.from(_user);
    if (played != null) {
      data['Played'] = played;
      // Watched (or reset) means no resume point either way.
      data
        ..remove('PlayedPercentage')
        ..['PlaybackPositionTicks'] = 0;
    }
    if (favorite != null) data['IsFavorite'] = favorite;
    raw['UserData'] = data;
  }

  int? get childCount => raw['ChildCount'] as int?;
  int? get indexNumber => raw['IndexNumber'] as int?;

  /// Unwatched episodes of a series that has been started (the "3 new"
  /// badge); null when there's nothing new or it was never started.
  int? get newEpisodes {
    final unplayed = _user['UnplayedItemCount'] as int? ?? 0;
    final total = raw['RecursiveItemCount'] as int?;
    return unplayed > 0 && total != null && unplayed < total ? unplayed : null;
  }

  int? get parentIndexNumber => raw['ParentIndexNumber'] as int?;

  /// "2022 – now" for a running series, "2019 – 2021" for an ended one.
  String? get years {
    if (year == null || !isSeries) return year?.toString();
    final end = DateTime.tryParse(raw['EndDate'] as String? ?? '')?.year;
    if (raw['Status'] == 'Continuing') return '$year – now';
    return end == null || end == year ? '$year' : '$year – $end';
  }

  /// The trailer on the web (YouTube) the metadata found, if any.
  String? get remoteTrailer =>
      ((raw['RemoteTrailers'] as List?)?.firstOrNull as Map?)?['Url']
          as String?;

  /// A trailer file of its own on the server.
  bool get hasLocalTrailer => ((raw['LocalTrailerCount'] as num?) ?? 0) > 0;

  /// Studios (films), or the publisher (books).
  List<String> get studios => [
    for (final st in (raw['Studios'] as List? ?? const []).cast<Map>())
      ?st['Name'] as String?,
  ];

  /// Who directed it.
  List<({String id, String name, String? role, String? imageTag})>
  get directors => _people('Director');

  /// A book's ISBN, when the metadata found one.
  String? get isbn {
    final ids = raw['ProviderIds'] as Map? ?? const {};
    return (ids['ISBN'] ?? ids['Isbn']) as String?;
  }

  /// What [personId] did in it: "Actor", "Director", "Writer".
  Set<String> rolesOf(String personId) => {
    for (final p in (raw['People'] as List? ?? const []).cast<Map>())
      if (p['Id'] == personId &&
          const ['Actor', 'Director', 'Writer'].contains(p['Type']))
        p['Type'] as String,
  };

  /// Actors, in billing order.
  List<({String id, String name, String? role, String? imageTag})> get cast =>
      _people('Actor');

  List<({String id, String name, String? role, String? imageTag})> _people(
    String type,
  ) => [
    for (final p in (raw['People'] as List? ?? const []).cast<Map>())
      if (p['Type'] == type)
        (
          id: p['Id'] as String,
          name: p['Name'] as String? ?? '',
          role: p['Role'] as String?,
          imageTag: p['PrimaryImageTag'] as String?,
        ),
  ];

  List<Map> get _streams => [
    ...?(((raw['MediaSources'] as List?)?.firstOrNull as Map?)?['MediaStreams']
            as List?)
        ?.cast<Map>(),
  ];

  Map? get _video => _streams.where((s) => s['Type'] == 'Video').firstOrNull;

  /// A song's format, short ("FLAC", "MP3"): its audio codec where known (an
  /// .m4a is AAC or ALAC), else its file's container; null when neither.
  String? get audioFormat {
    final streams = [
      ...?(raw['MediaStreams'] as List?)?.cast<Map>(),
      ..._streams,
    ];
    final codec =
        (streams.where((s) => s['Type'] == 'Audio').firstOrNull?['Codec']
                as String?)
            ?.toLowerCase();
    final container = (raw['Container'] as String?)
        ?.split(',')
        .first
        .trim()
        .toLowerCase();
    return switch (codec) {
      'flac' ||
      'mp3' ||
      'aac' ||
      'alac' ||
      'ape' ||
      'dts' => codec!.toUpperCase(),
      'opus' => 'Opus',
      'vorbis' => 'Ogg',
      'wavpack' => 'WavPack',
      final c? when c.startsWith('dsd') => 'DSD',
      final c? when c.startsWith('pcm') =>
        container == 'aiff' || container == 'aif' ? 'AIFF' : 'WAV',
      _ when container == null || container.isEmpty => null,
      _ => container.toUpperCase(),
    };
  }

  /// Its subtitle tracks (from the details' media sources).
  List<MediaTrack> get subtitleTracks => [
    for (final s in _streams)
      if (s['Type'] == 'Subtitle') MediaTrack(s),
  ];

  /// The blur Jellyfin sent for one of this item's [image]s (shown while
  /// it loads).
  String? blurHash((String, String, String)? image) => image == null
      ? null
      : ((raw['ImageBlurHashes'] as Map?)?[image.$2.split('/').first]
                as Map?)?[image.$3]
            as String?;

  /// The blur of its main picture (poster, cover, album art for a song),
  /// for tinting its pod.
  String? get artBlurHash {
    final primary = (raw['ImageBlurHashes'] as Map?)?['Primary'] as Map?;
    if (primary == null || primary.isEmpty) return null;
    final own = (raw['ImageTags'] as Map?)?['Primary'];
    final album = raw['AlbumPrimaryImageTag'];
    // A song wears its album's cover first (see [cover]).
    final tag = type == 'Audio' ? album ?? own : own ?? album;
    return (primary[tag] ?? primary.values.first) as String?;
  }

  /// "4K HDR", "1080p": the file's picture, short (pod line).
  String? get videoLabel => _pictureOf(_video);

  /// The film's versions when it has several (Figma 07d): the server's
  /// name for each ("Director's cut", after the title), else its picture
  /// ("4K HDR"), and its size. One version: empty.
  List<({String id, String label, String? size})> get versions {
    final sources = (raw['MediaSources'] as List? ?? const []).cast<Map>();
    if (sources.length < 2) return const [];
    return [
      for (final s in sources)
        (
          id: s['Id'] as String,
          label:
              _versionName(s) ??
              _pictureOf(
                (s['MediaStreams'] as List? ?? const [])
                    .cast<Map>()
                    .where((m) => m['Type'] == 'Video')
                    .firstOrNull,
              ) ??
              'Version',
          size: switch (s['Size'] as num?) {
            final b? => '${(b / 1e9).toStringAsFixed(b < 1e10 ? 1 : 0)} GB',
            null => null,
          },
        ),
    ];
  }

  /// "Director's cut" from "Red Horizon - Director's cut"; null when the
  /// name is just the title (nothing to tell versions apart by).
  String? _versionName(Map source) {
    var n = (source['Name'] as String? ?? '').trim();
    if (n.startsWith(name)) n = n.substring(name.length);
    n = n.replaceFirst(RegExp(r'^[\s\-–:]+'), '').trim();
    return n.isEmpty ? null : n;
  }

  static String? _pictureOf(Map? v) {
    if (v == null) return null;
    // The server's own name for it ("1080p HEVC SDR"), so the pod matches
    // the "This file" line; otherwise by size, wide or tall (a 1440×1080 or
    // 1920×800 film is 1080p).
    final named = (v['DisplayTitle'] as String?)?.split(' ').first;
    final w = v['Width'] as int? ?? 0, h = v['Height'] as int? ?? 0;
    final res =
        named != null && RegExp(r'^(\d{3,4}[pi]|[48]K|SD)$').hasMatch(named)
        ? named
        : w >= 3200 || h >= 2000
        ? '4K'
        : w >= 1800 || h >= 1000
        ? '1080p'
        : w >= 1200 || h >= 700
        ? '720p'
        : 'SD';
    final hdr = (v['VideoRange'] as String?) == 'HDR' ? ' HDR' : '';
    return '$res$hdr';
  }

  /// The file's chapters, in order.
  List<({Duration start, String name})> get chapters => [
    for (final (i, c)
        in (raw['Chapters'] as List? ?? const []).cast<Map>().indexed)
      (
        start: fromTicks(c['StartPositionTicks']),
        name: (c['Name'] as String?)?.trim().isNotEmpty ?? false
            ? (c['Name'] as String).trim()
            : 'Chapter ${i + 1}',
      ),
  ];

  /// Scrub-bar previews: the server's trickplay tiles at the
  /// width closest to 320, or null when it hasn't made any.
  Trickplay? trickplay() {
    final bySource = raw['Trickplay'] as Map?;
    final widths = (bySource?[id] ?? bySource?.values.firstOrNull) as Map?;
    if (widths == null || widths.isEmpty) return null;
    final infos = [for (final v in widths.values) v as Map]
      ..sort(
        (a, b) => ((a['Width'] as int) - 320).abs().compareTo(
          ((b['Width'] as int) - 320).abs(),
        ),
      );
    final t = infos.first;
    // One of them zero would be divided by.
    for (final k in const [
      'Width',
      'Height',
      'TileWidth',
      'TileHeight',
      'ThumbnailCount',
      'Interval',
    ]) {
      if ((t[k] as int) < 1) return null;
    }
    return Trickplay(
      width: t['Width'] as int,
      height: t['Height'] as int,
      columns: t['TileWidth'] as int,
      rows: t['TileHeight'] as int,
      count: t['ThumbnailCount'] as int,
      interval: Duration(milliseconds: t['Interval'] as int),
    );
  }

  /// The title as artwork (transparent logo), when the server has one.
  (String, String, String)? get logo {
    if (_tag('Logo') != null) return (id, 'Logo', _tag('Logo')!);
    final parent = raw['ParentLogoImageTag'] as String?;
    return parent == null
        ? null
        : (raw['ParentLogoItemId'] as String, 'Logo', parent);
  }

  /// Square cover art: the album's own, or a track's album cover. A song's
  /// own picture is the art inside its file, which a cover changed in Honu
  /// doesn't reach, so the album's comes first.
  (String, String, String)? get cover {
    final album = raw['AlbumPrimaryImageTag'] as String?;
    final fromAlbum = album != null && albumId != null
        ? (albumId!, 'Primary', album)
        : null;
    final own = _tag('Primary') == null
        ? null
        : (id, 'Primary', _tag('Primary')!);
    return type == 'Audio' ? fromAlbum ?? own : own ?? fromAlbum;
  }

  /// 2:3 poster: the item's own, or its series' for episodes.
  (String, String, String)? get poster {
    if (!isEpisode && _tag('Primary') != null) {
      return (id, 'Primary', _tag('Primary')!);
    }
    final series = raw['SeriesPrimaryImageTag'] as String?;
    return series != null && seriesId != null
        ? (seriesId!, 'Primary', series)
        : null;
  }
}

List<MediaItem> parseItems(Object? json) => [
  for (final raw
      in ((json is Map ? json['Items'] : json) as List? ?? const [])
          .cast<Map<String, dynamic>>())
    MediaItem(raw),
];

enum PlaybackPhase { started, progress, stopped }

/// Where the player gets the picture: the original file when the
/// device can play it, otherwise the server's conversion (HLS).
typedef PlaybackSource = ({
  String url,
  bool direct,
  String mediaSourceId,
  String? playSessionId,
  List<MediaTrack> audio,
  List<MediaTrack> subtitles,

  /// Chosen tracks: what was asked for, else the server's pick from the
  /// profile's language settings. Null subtitles = off.
  int? audioIndex,
  int? subtitleIndex,
});

/// One person's stars and words on a title.
typedef Review = ({
  String userId,
  String name,
  double stars,
  String? text,
  bool mine,
});

/// A title's reviews: yours first, and the average of everyone's stars.
typedef Reviews = ({double? average, List<Review> reviews});

/// An audio or subtitle track of a file (or a subtitle file beside it).
class MediaTrack {
  MediaTrack(Map raw)
    : index = raw['Index'] as int,
      isAudio = raw['Type'] == 'Audio',
      title =
          raw['DisplayTitle'] as String? ??
          raw['Language'] as String? ??
          'Track ${raw['Index']}',
      external = raw['IsExternal'] == true,
      // Image subtitles (PGS, DVD) can't be drawn by the player itself.
      isText = raw['IsTextSubtitleStream'] != false,
      deliveryUrl = raw['DeliveryUrl'] as String?,
      deliveryMethod = raw['DeliveryMethod'] as String?,
      codec = (raw['Codec'] as String? ?? '').toLowerCase();

  /// Jellyfin's stream index (across all of the file's streams).
  final int index;
  final bool isAudio;
  final String title;
  final bool external;
  final bool isText;
  final String? deliveryUrl;
  final String? deliveryMethod;
  final String codec;

  /// "English" from "English - Dolby Digital - 5.1 - Default".
  String get name => title.split(' - ').first;

  /// The rest, for the right of a menu row: "SRT", "PGS image",
  /// "Dolby Digital · 5.1".
  String get detail {
    if (!isAudio) {
      return switch (codec) {
        'subrip' || 'srt' => 'SRT',
        'ass' || 'ssa' => 'ASS',
        'webvtt' || 'vtt' => 'VTT',
        'pgssub' => 'PGS image',
        'dvdsub' || 'vobsub' => 'DVD image',
        '' => isText ? 'Text' : 'Image',
        _ => isText ? codec.toUpperCase() : '${codec.toUpperCase()} image',
      };
    }
    return title
        .split(' - ')
        .skip(1)
        .where((p) => p != 'Default' && p != 'Forced')
        .join(' · ');
  }
}

/// What Honu can play itself, told to the server so it only converts when
/// it must. libmdk (FFmpeg) decodes nearly everything, so this is broad;
/// the server's conversion is H.264/HEVC in HLS.
/// HDR kinds the player shows itself: HDR10 and HLG are
/// tone-mapped to the screen by the player (mdk, BT.2390); Dolby Vision
/// with an HDR10, HLG or SDR base plays that base. Dolby Vision alone
/// (profile 5, purple and green elsewhere) goes to the server, as does all
/// HDR when [convertHdr] (the device's "Convert HDR on the server").
Map<String, Object> _deviceProfile({bool convertHdr = false}) => {
  ..._baseProfile,
  'CodecProfiles': [
    {
      'Type': 'Video',
      'Conditions': [
        {
          'Condition': 'EqualsAny',
          'Property': 'VideoRangeType',
          'Value': convertHdr
              ? 'SDR'
              : 'SDR|HDR10|HDR10Plus|HLG|DOVIWithHDR10|DOVIWithHDR10Plus|'
                    'DOVIWithHLG|DOVIWithSDR',
          'IsRequired': false,
        },
      ],
    },
  ],
};

final _baseProfile = {
  'Name': 'Honu',
  'DirectPlayProfiles': [
    {
      'Type': 'Video',
      'Container': 'mkv,mp4,m4v,mov,webm,avi,ts,m2ts,mpegts,wmv,ogv,flv,3gp',
      'VideoCodec': 'h264,hevc,av1,vp9,vp8,mpeg2video,mpeg4,vc1,msmpeg4v3,wmv3',
      'AudioCodec':
          'aac,mp3,ac3,eac3,dts,truehd,flac,opus,vorbis,alac,mp2,'
          'pcm_s16le,pcm_s24le',
    },
  ],
  'TranscodingProfiles': [
    {
      'Type': 'Video',
      'Container': 'ts',
      'Protocol': 'hls',
      'Context': 'Streaming',
      'VideoCodec': 'h264,hevc',
      'AudioCodec': 'aac,ac3,eac3',
      'MaxAudioChannels': '6',
      'BreakOnNonKeyFrames': true,
    },
  ],
  'SubtitleProfiles': [
    // Text subtitles: drawn by the player, in the file or as a file.
    for (final f in ['srt', 'subrip', 'ass', 'ssa', 'mov_text', 'webvtt'])
      {'Format': f, 'Method': 'Embed'},
    for (final f in ['srt', 'ass', 'ssa', 'vtt'])
      {'Format': f, 'Method': 'External'},
    // Image subtitles: the player can't draw them, so the server burns
    // them into the picture when one is chosen.
    for (final f in ['pgssub', 'dvdsub', 'vobsub', 'dvbsub'])
      {'Format': f, 'Method': 'Encode'},
  ],
};

/// How a library grid is sorted (Figma 05b).
enum LibrarySort {
  title('Title', 'SortName', 'Ascending'),
  dateAdded('Date added', 'DateCreated', 'Descending'),
  releaseDate('Release date', 'PremiereDate', 'Descending'),
  rating('Rating', 'CommunityRating', 'Descending'),
  runtime('Runtime', 'Runtime', 'Ascending');

  const LibrarySort(this.label, this.by, this.order);
  final String label;
  final String by;
  final String order;
}

/// Sort and filters for a library grid. [decade] is its first year (1970).
typedef LibraryQuery = ({
  LibrarySort sort,
  bool unwatched,
  bool favourites,
  String? genre,
  int? decade,
});

/// How a bookshelf is sorted.
enum BookSort {
  title('Title', 'SortName', 'Ascending'),
  dateAdded('Date added', 'DateCreated,SortName', 'Descending'),
  year('Release year', 'ProductionYear,SortName', 'Descending');

  const BookSort(this.label, this.by, this.order);
  final String label;
  final String by;
  final String order;
}

/// What a music library grid lists.
enum MusicKind { albums, artists, songs }

enum MusicSort {
  name('Name', 'SortName', 'Ascending'),
  artist('Artist', 'AlbumArtist,SortName', 'Ascending'),
  dateAdded('Date added', 'DateCreated,SortName', 'Descending'),
  year('Release year', 'ProductionYear,SortName', 'Descending'),
  plays('Most played', 'PlayCount,SortName', 'Descending'),
  random('Random', 'Random', 'Ascending');

  const MusicSort(this.label, this.by, this.order);
  final String label;
  final String by;
  final String order;

  /// The sorts that make sense for [kind].
  static List<MusicSort> forKind(MusicKind kind) => switch (kind) {
    MusicKind.albums => [name, artist, dateAdded, year, random],
    MusicKind.artists => [name, dateAdded, random],
    MusicKind.songs => [name, artist, dateAdded, plays, random],
  };
}

/// Sort and filters for a music grid. [decade] is its first year (1970).
typedef MusicQuery = ({
  MusicSort sort,
  bool favourites,
  String? genre,
  int? decade,
});

/// A library on the server (Movies, Shows, ...).
typedef Library = ({String id, String name, String? collectionType});

/// The libraries Honu shows, in the tabs' order. The server's own order is
/// each account's (by name when never set), so Home differed between them.
List<Library> shownLibraries(List<Library> all) => [
  for (final type in const ['movies', 'tvshows', 'music', 'books'])
    ...all.where((l) => l.collectionType == type),
];

Duration _ticksToDuration(Object? t) =>
    Duration(microseconds: ((t as num?) ?? 0) ~/ 10);

/// A subtitle the server's providers found (Find subtitles).
typedef RemoteSubtitle = ({
  String id,
  String name,
  String? provider,
  String? format,
  int? downloads,
  bool perfect, // matches this exact file
  bool hearingImpaired,
  bool machine, // machine or AI translated
});

/// A watch party: the host's SyncPlay group, what's playing,
/// who's in and who's invited.
class Party {
  Party.fromJson(Map j)
    : id = j['Id'] as String,
      hostId = (j['Host'] as Map)['Id'] as String,
      hostName = (j['Host'] as Map)['Name'] as String? ?? '',
      groupId = j['GroupId'] as String? ?? '',
      title = switch (j['Item']) {
        final Map i =>
          (i['SeriesName'] as String?) ?? i['Name'] as String? ?? '',
        _ => '',
      },
      members = Jam._people(j['Members']),
      invited = Jam._people(j['Invited']),
      role = j['Role'] as String? ?? 'none',
      said = jsonEncode(j);

  /// All the server said of it: the same, nothing changed.
  final String said;

  final String id, hostId, hostName, groupId;

  /// What's on (the show's name for an episode).
  final String title;
  final List<({String id, String name})> members, invited;

  /// host, member, invited.
  final String role;

  /// Everyone in it: the host, then guests.
  int get people => 1 + members.length;
}

/// Something a jam's guest asked the host's device to do.
typedef JamCommand = ({
  int seq,
  String by,
  String kind,
  List<String> ids,

  /// Volume: the level asked for, 0 to 100.
  int volume,
});

/// A music jam: the host's device plays; guests add songs and,
/// when allowed, control it.
class Jam {
  Jam.fromJson(Map j, [List<Jam> known = const []])
    : id = j['Id'] as String,
      hostId = (j['Host'] as Map)['Id'] as String,
      hostName = (j['Host'] as Map)['Name'] as String? ?? '',
      deviceId = j['DeviceId'] as String? ?? '',
      guestsControl = j['GuestsControl'] == true,
      members = _people(j['Members']),
      invited = _people(j['Invited']),
      items = switch (j['Items']) {
        final List all => [
          for (final i in all.cast<Map>())
            (id: i['ItemId'] as String, addedBy: i['AddedBy'] as String?),
        ],
        _ =>
          known
                  .where((k) => k.itemsRev != null)
                  .where((k) => k.itemsRev == j['ItemsRev'])
                  .firstOrNull
                  ?.items ??
              const [],
      },
      itemsRev = switch (j['ItemsRev']) {
        // (It goes into an address.)
        final String rev when RegExp(r'^[0-9a-fA-F-]{32,36}$').hasMatch(rev) =>
          rev,
        _ => null,
      },
      index = j['Index'] as int? ?? 0,
      position = Duration(
        milliseconds:
            (j['PositionMs'] as int? ?? 0) +
            // Moved on by how old the host's report was, if it's playing.
            (j['Playing'] == true ? j['AgeMs'] as int? ?? 0 : 0),
      ),
      playing = j['Playing'] == true,
      volume = switch (j['Volume']) {
        final num v => v / 100,
        _ => null,
      },
      role = j['Role'] as String? ?? 'none',
      age = Duration(milliseconds: j['AgeMs'] as int? ?? 0),
      heard = DateTime.now();

  static List<({String id, String name})> _people(Object? list) => [
    for (final p in (list as List? ?? const []).cast<Map>())
      (id: p['Id'] as String, name: p['Name'] as String? ?? ''),
  ];

  final String id, hostId, hostName, deviceId;
  final bool guestsControl, playing;

  /// The host's volume (0–1); null from an older plugin.
  final double? volume;
  final List<({String id, String name})> members, invited;
  final List<({String id, String? addedBy})> items;

  /// Changes when [items] do; null from an older plugin.
  final String? itemsRev;
  final int index;

  /// Where the song was when [heard].
  final Duration position;

  /// host, member, invited, or none (heard about nearby).
  final String role;
  final DateTime heard;

  /// How old the host's report was by then.
  final Duration age;

  /// Everyone in it: the host, then guests.
  int get people => 1 + members.length;

  /// A person's name by id (the host or a guest).
  String? nameOf(String? userId) => userId == null
      ? null
      : userId == hostId
      ? hostName
      : members.where((m) => m.id == userId).firstOrNull?.name ??
            invited.where((m) => m.id == userId).firstOrNull?.name;
}

/// Another of your devices: its name and what it's playing, if
/// anything (the song, paused or not, where, and the queue's ids).
typedef OtherDevice = ({
  String sessionId,
  String name,
  MediaItem? playing,
  bool paused,
  Duration position,
  List<String> queue,

  /// The playing song's place in [queue], when the device shared it.
  int? queueIndex,

  /// Its music's repeat (RepeatNone, RepeatAll, RepeatOne) and shuffle, as
  /// it last reported them (null: not said).
  String? repeat,
  bool? shuffle,

  /// Its volume (0–1), likewise.
  double? volume,
});
