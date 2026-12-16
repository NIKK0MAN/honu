// Jellyfin client: server info, sign-in (password or Quick Connect),
// the Home rows, images and direct-play URLs. Uses dart:io (and the html
// parser, for descriptions).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:html/parser.dart' as html;

/// This build's version (Settings › About), from the release tag: release
/// builds pass --dart-define=HONU_VERSION=X.Y.Z; any other build says "dev".
const honuVersion = String.fromEnvironment('HONU_VERSION', defaultValue: 'dev');

/// Honu needs Jellyfin 12 or newer (PRD: compatibility).
const minimumJellyfinMajor = 12;

/// Why a call to the server failed, in terms a screen can act on.
enum JellyfinError { unreachable, unauthorized, tooOld, other }

class JellyfinException implements Exception {
  JellyfinException(this.error, [this.detail = '']);
  final JellyfinError error;
  final String detail;
  @override
  String toString() => 'JellyfinException($error, $detail)';
}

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

/// The value Jellyfin expects in the `Authorization` header.
String authHeader({required String deviceId, String? token}) =>
    'MediaBrowser Client="Honu", Device="${Platform.localHostname}", '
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
          text.replaceAll(
            RegExp(r'<br\s*/?>|</p>|</div>|</li>', caseSensitive: false),
            '\n',
          ),
        )
        .text!
        .replaceAll('\u00a0', ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  int? get year => raw['ProductionYear'] as int?;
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
  static Duration _ticks(Object? t) =>
      Duration(microseconds: ((t as num?) ?? 0) ~/ 10);

  Duration get runtime => _ticks(raw['RunTimeTicks']);
  Duration get position => _ticks(_user['PlaybackPositionTicks']);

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

  /// "2022 —" for a running series, "2019 – 2021" for an ended one.
  String? get years {
    if (year == null || !isSeries) return year?.toString();
    final end = DateTime.tryParse(raw['EndDate'] as String? ?? '')?.year;
    if (raw['Status'] == 'Continuing') return '$year —';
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
  List<String> get directors => [
    for (final p in (raw['People'] as List? ?? const []).cast<Map>())
      if (p['Type'] == 'Director') ?p['Name'] as String?,
  ];

  /// A book's ISBN, when the metadata found one.
  String? get isbn {
    final ids = raw['ProviderIds'] as Map? ?? const {};
    return (ids['ISBN'] ?? ids['Isbn']) as String?;
  }

  /// Actors, in billing order.
  List<({String id, String name, String? role, String? imageTag})> get cast => [
    for (final p in (raw['People'] as List? ?? const []).cast<Map>())
      if (p['Type'] == 'Actor')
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

  /// Its subtitle tracks (from the details' media sources).
  List<MediaTrack> get subtitleTracks => [
    for (final s in _streams)
      if (s['Type'] == 'Subtitle') MediaTrack(s),
  ];

  /// The blur Jellyfin sent for one of this item's [image]s (shown while
  /// it loads, PRD BR-5).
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

  /// The file's chapters, in order (PRD PL-9).
  List<({Duration start, String name})> get chapters => [
    for (final (i, c)
        in (raw['Chapters'] as List? ?? const []).cast<Map>().indexed)
      (
        start: _ticks(c['StartPositionTicks']),
        name: (c['Name'] as String?)?.trim().isNotEmpty ?? false
            ? (c['Name'] as String).trim()
            : 'Chapter ${i + 1}',
      ),
  ];

  /// Scrub-bar previews (PRD PL-8): the server's trickplay tiles at the
  /// width closest to [wanted], or null when it hasn't made any.
  Trickplay? trickplay({int wanted = 320}) {
    final bySource = raw['Trickplay'] as Map?;
    final widths = (bySource?[id] ?? bySource?.values.firstOrNull) as Map?;
    if (widths == null || widths.isEmpty) return null;
    final infos = [for (final v in widths.values) v as Map]
      ..sort(
        (a, b) => ((a['Width'] as int) - wanted).abs().compareTo(
          ((b['Width'] as int) - wanted).abs(),
        ),
      );
    final t = infos.first;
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

/// Where the player gets the picture (PRD PL-1): the original file when the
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
/// HDR kinds the player shows itself (PRD PL-11): HDR10 and HLG are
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

Duration _ticksToDuration(Object? t) =>
    Duration(microseconds: ((t as num?) ?? 0) ~/ 10);

class Jellyfin {
  Jellyfin(this.baseUrl, {required this.deviceId, this.token, this.userId});

  final String baseUrl;
  final String deviceId;
  String? token;
  String? userId;

  /// False once a request finds no network (airplane mode, the server's
  /// machine off); true again at the next answer. The phone's sections
  /// show the offline message while it's false.
  final reachable = ValueNotifier<bool>(true);

  /// When the server last answered (the phone checks in when it's quiet).
  DateTime lastAnswer = DateTime.now();

  HttpClient _http = _client();
  static HttpClient _client() =>
      HttpClient()..connectionTimeout = const Duration(seconds: 6);

  /// The network went away (airplane mode): kept connections are dead, so
  /// the next request (a try again) opens new ones instead of waiting on
  /// those.
  Never _unreachable(String detail, {bool sure = true}) {
    _http.close(force: true);
    _http = _client();
    if (sure) reachable.value = false;
    throw JellyfinException(JellyfinError.unreachable, detail);
  }

  Map<String, String> get headers => {
    'Authorization': authHeader(deviceId: deviceId, token: token),
  };

  /// JSON reply: a map, or a list for a few endpoints (Latest).
  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    ContentType? contentType,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final HttpClientResponse res;
    final String text;
    try {
      final req = await _http.openUrl(method, Uri.parse('$baseUrl$path'));
      headers.forEach(req.headers.set);
      req.headers.set('Accept', 'application/json');
      if (contentType != null) {
        // A raw body (an uploaded image, base64 as Jellyfin wants it).
        req.headers.contentType = contentType;
        req.write(body);
      } else if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      res = await req.close().timeout(timeout);
      text = await res.transform(utf8.decoder).join();
    } on SocketException catch (e) {
      _unreachable(e.message);
    } on TimeoutException {
      // Maybe just a slow answer: the phone's check-in decides.
      _unreachable('timed out', sure: false);
    } on HandshakeException catch (e) {
      _unreachable(e.message);
    }
    lastAnswer = DateTime.now();
    reachable.value = true;
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw JellyfinException(JellyfinError.unauthorized);
    }
    if (res.statusCode >= 400) {
      throw JellyfinException(
        JellyfinError.other,
        '$method $path -> ${res.statusCode}',
      );
    }
    return text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
  }

  /// Name, id and version, without signing in. Throws [JellyfinError.tooOld]
  /// for servers older than Jellyfin 12.
  Future<ServerInfo> publicInfo() async {
    final r = await _send('GET', '/System/Info/Public');
    final info = ServerInfo(
      address: baseUrl,
      id: r['Id'] as String? ?? '',
      name: r['ServerName'] as String? ?? 'Jellyfin',
      version: r['Version'] as String? ?? '0',
    );
    return info;
  }

  /// Password sign-in. A wrong password throws [JellyfinError.unauthorized].
  /// The password is only sent to the server, never stored.
  Future<void> signIn(String username, String password) async {
    final r = await _send(
      'POST',
      '/Users/AuthenticateByName',
      body: {'Username': username, 'Pw': password},
    );
    _takeSession(r);
  }

  /// Find subtitles (PRD PL-4b): whether this user may download subtitles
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

  // Editing an item (admins; PRD library tools). Jellyfin takes the whole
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
      final body = [for (final chunk in await res.toList()) ...chunk];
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

  /// Display name of the signed-in user (set by sign-in).
  String? userName;

  void _takeSession(Map<String, dynamic> r) {
    token = r['AccessToken'] as String;
    final user = r['User'] as Map;
    userId = user['Id'] as String;
    userName = user['Name'] as String?;
  }

  /// Starts Quick Connect; returns (secret, code shown to the user).
  Future<({String secret, String code})> startQuickConnect() async {
    final r = await _send('POST', '/QuickConnect/Initiate');
    return (secret: r['Secret'] as String, code: r['Code'] as String);
  }

  Future<bool> quickConnectApproved(String secret) async {
    final r = await _send('GET', '/QuickConnect/Connect?secret=$secret');
    return r['Authenticated'] == true;
  }

  Future<void> finishQuickConnect(String secret) async {
    final r = await _send(
      'POST',
      '/Users/AuthenticateWithQuickConnect',
      body: {'Secret': secret},
    );
    _takeSession(r);
  }

  static const _fields =
      'fields=Overview,Genres,PrimaryImageAspectRatio&enableUserData=true'
      '&imageTypeLimit=1';

  /// Started and not finished, most recent first.
  Future<List<MediaItem>> continueWatching() async => parseItems(
    await _send(
      'GET',
      '/UserItems/Resume?userId=$userId&limit=16&mediaTypes=Video&$_fields',
    ),
  );

  /// The next episode of each show being watched.
  Future<List<MediaItem>> nextUp({String? seriesId}) async => parseItems(
    await _send(
      'GET',
      '/Shows/NextUp?userId=$userId&limit=16&$_fields'
          '${seriesId == null ? '' : '&seriesId=$seriesId&enableRewatching=true'}',
    ),
  );

  /// First episode of a series (when nothing is "next up" yet).
  Future<MediaItem?> firstEpisode(String seriesId) async {
    final r = await _send(
      'GET',
      '/Shows/$seriesId/Episodes?userId=$userId&limit=1&$_fields',
    );
    final items = parseItems(r);
    return items.isEmpty ? null : items.first;
  }

  /// A few unwatched movies and series with backdrops, in random order.
  Future<List<MediaItem>> suggestions() async => parseItems(
    await _send(
      'GET',
      '/Items?userId=$userId&recursive=true&includeItemTypes=Movie,Series'
          '&isPlayed=false&imageTypes=Backdrop&sortBy=Random&limit=5&$_fields',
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
  Future<List<MediaItem>> latest(String libraryId) async => parseItems(
    await _send(
      'GET',
      '/Items/Latest?userId=$userId&parentId=$libraryId&limit=16&$_fields',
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
          '&${_fields.replaceFirst('fields=', 'fields=RecursiveItemCount,ChildCount,')}'
          '${filters.isEmpty ? '' : '&filters=${filters.join(',')}'}'
          '${q.genre == null ? '' : '&genres=${Uri.encodeQueryComponent(q.genre!)}'}'
          '${q.decade == null ? '' : '&years=${[for (var y = q.decade!; y < q.decade! + 10; y++) y].join(',')}'}'
          '${_searchTerm(search)}',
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
          '&sortBy=PremiereDate,ProductionYear,SortName&$_fields',
    ),
  );

  /// Albums newest first (Music › For you).
  Future<List<MediaItem>> latestAlbums(String libraryId) async => parseItems(
    await _send(
      'GET',
      '/Items/Latest?userId=$userId&parentId=$libraryId'
          '&includeItemTypes=MusicAlbum&limit=24&$_fields',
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
    final albums = parseItems(
      await _send('GET', '/Items?userId=$userId&ids=${ids.join(',')}&$_fields'),
    );
    return [for (final id in ids) ?albums.where((a) => a.id == id).firstOrNull];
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

  /// Music playlists.
  Future<List<MediaItem>> playlists() async => parseItems(
    await _send(
      'GET',
      '/Items?userId=$userId&recursive=true&includeItemTypes=Playlist'
          '&mediaTypes=Audio&sortBy=SortName&$_fields',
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

  /// Sets your own playlist's cover through Honu Social (Jellyfin lets only
  /// admins set pictures itself).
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

  /// A random handful of a music library's albums.
  Future<List<MediaItem>> randomAlbums(String libraryId) async => parseItems(
    await _send(
      'GET',
      '/Items?userId=$userId&parentId=$libraryId&recursive=true'
          '&includeItemTypes=MusicAlbum&sortBy=Random&limit=24&$_fields',
    ),
  );

  /// An album's or playlist's songs, in order.
  Future<List<MediaItem>> tracks(MediaItem parent) async => parseItems(
    await _send(
      'GET',
      parent.isPlaylist
          ? '/Playlists/${parent.id}/Items?userId=$userId&$_fields'
          : '/Items?userId=$userId&parentId=${parent.id}'
                '&includeItemTypes=Audio'
                '&sortBy=ParentIndexNumber,IndexNumber,SortName&$_fields',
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
        '&sortOrder=${q.sort.order}&startIndex=$start&limit=$limit&$_fields'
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
          '&${_fields.replaceFirst('fields=', 'fields=People,Path,')}'
          '${favourites ? '&filters=IsFavorite' : ''}'
          '${genre == null ? '' : '&genres=${Uri.encodeQueryComponent(genre)}'}'
          '${_searchTerm(search)}',
    );
    return (items: parseItems(r), total: r['TotalRecordCount'] as int? ?? 0);
  }

  /// Narrows a library's list to names matching [search], if any.
  static String _searchTerm(String? search) =>
      search == null || search.trim().isEmpty
      ? ''
      : '&searchTerm=${Uri.encodeQueryComponent(search.trim())}';

  /// An artist's albums, newest first.
  Future<List<MediaItem>> artistAlbums(String artistId) async => parseItems(
    await _send(
      'GET',
      '/Items?userId=$userId&recursive=true&includeItemTypes=MusicAlbum'
          '&albumArtistIds=$artistId&sortBy=ProductionYear,SortName'
          '&sortOrder=Descending&$_fields',
    ),
  );

  /// Albums by others that [artistId] sings or plays on.
  Future<List<MediaItem>> appearsOn(String artistId) async => [
    for (final a in parseItems(
      await _send(
        'GET',
        '/Items?userId=$userId&recursive=true&includeItemTypes=MusicAlbum'
            '&contributingArtistIds=$artistId&sortBy=ProductionYear,SortName'
            '&sortOrder=Descending&$_fields',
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
          '&sortOrder=Descending,Ascending,Ascending,Ascending&$_fields',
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
          '&limit=$limit&$_fields',
    ),
  );

  /// A station of songs like [itemId] (a song, album or artist).
  Future<List<MediaItem>> instantMix(String itemId) async => parseItems(
    await _send(
      'GET',
      '/Items/$itemId/InstantMix?userId=$userId&limit=100&$_fields',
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
  Future<List<String>> genres(String libraryId) async {
    final r = await _send(
      'GET',
      '/Genres?userId=$userId&parentId=$libraryId&sortBy=SortName',
    );
    return [
      for (final g in (r['Items'] as List? ?? const []).cast<Map>())
        g['Name'] as String,
    ];
  }

  /// A title's own trailer files on the server (PRD DT-4).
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
          '&$_fields',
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
            '/Items/$id/Similar?userId=$userId&limit=16&$_fields',
          ),
        );
      } catch (_) {
        _similar.remove(id); // ask again next time
        rethrow;
      }
    }();
  }

  final _similar = <String, Future<List<MediaItem>>>{};

  Future<List<MediaItem>> seasons(String seriesId) async => parseItems(
    await _send('GET', '/Shows/$seriesId/Seasons?userId=$userId&$_fields'),
  );

  Future<List<MediaItem>> episodes(
    String seriesId,
    String seasonId,
  ) async => parseItems(
    await _send(
      'GET',
      '/Shows/$seriesId/Episodes?userId=$userId&seasonId=$seasonId&$_fields',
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
      '$baseUrl/Items/$id/Images/Primary?tag=$tag&maxWidth=$maxWidth&quality=90';

  /// The picture as it is on the server (no resizing or recompressing): for
  /// the big art (split pages, the home hero), always shown in full.
  String fullImageUrl((String, String, String) image) =>
      '$baseUrl/Items/${image.$1}/Images/${image.$2}?tag=${image.$3}';

  /// Image URL; [maxWidth] keeps decoding cheap on the TV's GPU.
  String imageUrl((String, String, String) image, {required int maxWidth}) =>
      '$baseUrl/Items/${image.$1}/Images/${image.$2}'
      '?tag=${image.$3}&maxWidth=$maxWidth&quality=90';

  /// The account's playback preferences (audio and subtitle languages),
  /// as the server's whole UserConfiguration.
  Future<Map<String, dynamic>> userConfiguration() async {
    final r = await _send('GET', '/Users/$userId');
    return Map<String, dynamic>.from(r['Configuration'] as Map? ?? {});
  }

  /// Saves [config] (the whole object, as Jellyfin expects).
  Future<void> saveUserConfiguration(Map<String, dynamic> config) =>
      _send('POST', '/Users/Configuration?userId=$userId', body: config);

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
    if (ids.isEmpty) return const [];
    final found = parseItems(
      await _send('GET', '/Items?userId=$userId&ids=${ids.join(',')}&$_fields'),
    );
    return [for (final id in ids) ?found.where((i) => i.id == id).firstOrNull];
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

  Future<void> deleteReview(String itemId) =>
      _send('DELETE', '/HonuSocial/Reviews/$itemId');

  /// A user's profile picture (404 when they have none). A known picture
  /// version ([userImageTags]) is part of the address, so a new picture
  /// shows instead of the one already drawn.
  String userImageUrl(String userId, {required int maxWidth}) =>
      '$baseUrl/Users/$userId/Images/Primary?maxWidth=$maxWidth&quality=90'
      '${userImageTags[userId] == null ? '' : '&tag=${userImageTags[userId]}'}';

  /// Each user's picture version, as last heard (your own from the server,
  /// friends' from Honu Social).
  static final userImageTags = <String, String>{};

  /// This user's record as the server has it now: their name (changed in
  /// Jellyfin's dashboard, maybe) and picture version.
  Future<Map<String, dynamic>> me() async {
    final r = (await _send('GET', '/Users/Me') as Map).cast<String, dynamic>();
    userName = r['Name'] as String? ?? userName;
    // 'none': no picture (the address then finds none, rather than an old
    // picture already drawn at the plain address).
    userImageTags[userId!] = r['PrimaryImageTag'] as String? ?? 'none';
    return r;
  }

  // Your own profile (SO-8). Jellyfin 12 lets users change their own name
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

  /// Ends this device's session on the server (sign out).
  Future<void> logout() => _send('POST', '/Sessions/Logout');

  /// Tells the server this device can be controlled from your other
  /// devices (MU-7): it plays music and takes play, pause, skip, seek and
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

  /// Asks the server how to play [item] (PRD PL-1, PL-2). [maxBitrate] in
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
    final text = await res.transform(utf8.decoder).join();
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
            '&$_fields',
      ),
    );
    final i = around.indexWhere((e) => e.id == episode.id);
    return i >= 0 && i + 1 < around.length ? around[i + 1] : null;
  }

  /// The parts worth skipping (PRD PL-6): intros, recaps and credits, as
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

  /// Where the credits start, if the server knows (media segments from a
  /// segment plugin); null otherwise.
  Future<Duration?> creditsStart(String id) async {
    final r = await _send(
      'GET',
      '/MediaSegments/$id?includeSegmentTypes=Outro',
    );
    final ticks =
        ((r['Items'] as List?)?.firstOrNull as Map?)?['StartTicks'] as num?;
    return ticks == null ? null : Duration(microseconds: ticks ~/ 10);
  }

  /// Tells the server what's playing and where (PRD PL-10), so resume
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

  /// Your other devices (MU-7): every session of yours but this one, with
  /// what each is playing. Only your own, even for an admin (who may
  /// control everyone's).
  /// Each device's last playback report to the server, as the server
  /// wrote it (a marker: changes with each report, compared as is).
  final checkIns = <String, String>{};

  Future<List<OtherDevice>> otherDevices() async {
    final r = await _send(
      'GET',
      '/Sessions?controllableByUserId=$userId&activeWithinSeconds=600',
    ) as List;
    // Honu devices share their queues (Honu Social): the server keeps one
    // only from a device's last stopped song, often stale.
    final shared = await sharedQueues();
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
                ? shared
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

  // --- Watch parties (PRD SO-13, SO-14, Honu Social) -----------------------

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
      if (e.detail.endsWith('404')) return null;
      rethrow;
    }
  }

  Future<void> leaveParty(String id) =>
      _send('POST', '/HonuSocial/Party/$id/Leave');

  Future<void> removeFromParty(String id, String userId) =>
      _send('DELETE', '/HonuSocial/Party/$id/People/$userId');

  Future<void> endParty(String id) => _send('DELETE', '/HonuSocial/Party/$id');

  // --- Jams (PRD MU-8, Honu Social) ---------------------------------------

  /// The jams you host, are in, or are invited to.
  Future<List<Jam>> jams() async => [
    for (final j
        in (await _send('GET', '/HonuSocial/Jams') as List).cast<Map>())
      Jam.fromJson(j),
  ];

  /// A jam heard about on the Wi-Fi; null when it isn't on this server (or
  /// is over).
  Future<Jam?> jam(String id) async {
    try {
      return Jam.fromJson(await _send('GET', '/HonuSocial/Jam/$id') as Map);
    } on JellyfinException catch (e) {
      if (e.detail.endsWith('404')) return null;
      rethrow;
    }
  }

  /// Starts a jam on this device with [state] (from [jamState]).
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
            from: c['From'] as int? ?? 0,
            to: c['To'] as int? ?? 0,
            volume: c['Volume'] as int? ?? 0,
          ),
      ];
    } on JellyfinException catch (e) {
      if (e.detail.endsWith('404')) return null;
      rethrow;
    }
  }

  /// A jam's queue as the host shares it: songs, who added each, the place.
  static Map<String, Object?> jamState(
    List<({String id, String? addedBy})> items,
    int index, {
    required Duration position,
    required bool playing,
    double? volume,
  }) => {
    'Items': [
      for (final i in items) {'ItemId': i.id, 'AddedBy': i.addedBy},
    ],
    'Index': index,
    'PositionMs': position.inMilliseconds,
    'Playing': playing,
    if (volume != null) 'Volume': (volume * 100).round(),
  };

  Future<Jam?> joinJam(String id) async {
    try {
      return Jam.fromJson(
        await _send('POST', '/HonuSocial/Jam/$id/Join') as Map,
      );
    } on JellyfinException catch (e) {
      if (e.detail.endsWith('404')) return null;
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

  /// A guest's Add (with [ids]), PlayPause, Next, Previous or Move.
  Future<void> jamCommand(
    String id,
    String kind, {
    List<String> ids = const [],
    int from = 0,
    int to = 0,
    int volume = 0,
  }) => _send(
    'POST',
    '/HonuSocial/Jam/$id/Command',
    body: {
      'Kind': kind,
      'ItemIds': ids,
      'From': from,
      'To': to,
      'Volume': volume,
    },
  );

  Future<void> endJam(String id) => _send('DELETE', '/HonuSocial/Jam/$id');

  /// This device's music queue changed (MU-7): shared with your other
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
  }) => _send(
    'POST',
    '/Sessions/$sessionId/Playing?playCommand=$command&itemIds=${ids.join(',')}'
        '&startIndex=$start&startPositionTicks=${at.inMicroseconds * 10}',
  );

  /// Closes open connections (sign-out, switching profile, tests).
  /// Saves an item's original file (a book) to [to], via a temporary file
  /// so a broken download never leaves half a book behind.
  Future<File> downloadTo(String itemId, File to) async {
    final part = File('${to.path}.part');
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
      await res.pipe(part.openWrite());
      return await part.rename(to.path);
    } on SocketException catch (e) {
      throw JellyfinException(JellyfinError.unreachable, e.message);
    } on TimeoutException {
      throw JellyfinException(JellyfinError.unreachable, 'timed out');
    }
  }

  void close() => _http.close(force: true);
}

/// A subtitle the server's providers found (Find subtitles, PRD PL-4b).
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

/// Another of your devices (MU-7): its name and what it's playing, if
/// anything (the song, paused or not, where, and the queue's ids).
/// A watch party (PRD SO-13): the host's SyncPlay group, what's playing,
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
      role = j['Role'] as String? ?? 'none';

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
  int from,
  int to,

  /// Volume: the level asked for, 0 to 100.
  int volume,
});

/// A music jam (PRD MU-8): the host's device plays; guests add songs and,
/// when allowed, control it.
class Jam {
  Jam.fromJson(Map j)
    : id = j['Id'] as String,
      hostId = (j['Host'] as Map)['Id'] as String,
      hostName = (j['Host'] as Map)['Name'] as String? ?? '',
      deviceId = j['DeviceId'] as String? ?? '',
      guestsControl = j['GuestsControl'] == true,
      members = _people(j['Members']),
      invited = _people(j['Invited']),
      items = [
        for (final i in (j['Items'] as List? ?? const []).cast<Map>())
          (id: i['ItemId'] as String, addedBy: i['AddedBy'] as String?),
      ],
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
  final int index;

  /// Where the song was when [heard].
  final Duration position;

  /// host, member, invited, or none (heard about nearby).
  final String role;
  final DateTime heard;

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
