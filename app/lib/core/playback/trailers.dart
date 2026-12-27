// Trailers from YouTube: Honu asks yt-dlp for the video's
// stream address and plays it in its own player, never a browser.
//
// yt-dlp is its own program, not part of Honu: the first trailer fetches one
// fixed version from its GitHub page, checked against the fingerprint below.
// YouTube changes often and yt-dlp keeps up, so that copy then updates itself
// (about weekly, in the background).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../files.dart' show atMost;
import '../log.dart';
import '../home_dir.dart';

/// Where Honu keeps its own updatable copy.
String get _home => '$homeDir/.local/share/honu/yt-dlp';

/// The version fetched first, and each file's SHA-256 (its release's
/// SHA2-256SUMS). Change them together.
const _version = '2026.12.12';
const _files = {
  'macos': (
    'yt-dlp_macos',
    '1f5896e8d8f6a29c97ce1b9831923284cbe852d086a52b9d7286065e5bbed619',
  ),
  'windows': (
    'yt-dlp.exe',
    '4ecf269cf8d492df9a1e5c8b52658a2b531bb18cb7739045229707fa3d8c76b6',
  ),
  'linux': (
    'yt-dlp_linux',
    '57fb976d662123be366065e364f0f4a8924007c2988c7b1ca3b309201333cc7a',
  ),
};

/// The yt-dlp to run: Honu's own copy, else one on the PATH.
Future<String> _ytDlp() async {
  final own = File(_home);
  if (await own.exists()) {
    _maybeUpdate(own);
    return own.path;
  }
  final (name, sha) = _files[Platform.operatingSystem]!;
  final from = Uri.parse(
    'https://github.com/yt-dlp/yt-dlp/releases/download/$_version/$name',
  );
  return await fetchChecked(from, own, sha) ? own.path : 'yt-dlp';
}

/// Fetches the program [from] into [to], only if its SHA-256 is [sha].
@visibleForTesting
Future<bool> fetchChecked(Uri from, File to, String sha) async {
  final client = HttpClient();
  final part = File('${to.path}.part');
  try {
    final req = await client.getUrl(from);
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      log('[trailer] download yt-dlp: ${res.statusCode}');
      return false;
    }
    await to.parent.create(recursive: true);
    await res.pipe(part.openWrite());
    if ('${await sha256.bind(part.openRead()).first}' != sha) {
      log('[trailer] download yt-dlp: not the file expected');
      await part.delete();
      return false;
    }
    if (!Platform.isWindows) await Process.run('chmod', ['+x', part.path]);
    await part.rename(to.path);
    log('[trailer] downloaded yt-dlp');
    return true;
  } on Object catch (e) {
    log('[trailer] download yt-dlp: $e');
    return false;
  } finally {
    client.close();
  }
}

/// About once a week, let yt-dlp update itself (in the background: a
/// trailer never waits for it).
void _maybeUpdate(File ytDlp) {
  final stamp = File('${ytDlp.path}.checked');
  final last = stamp.existsSync() ? stamp.lastModifiedSync() : null;
  if (last != null && DateTime.now().difference(last).inDays < 7) return;
  stamp.writeAsStringSync('');
  Process.run(ytDlp.path, ['-U']).then(
    (r) => log('[trailer] yt-dlp -U: ${r.exitCode}'),
    onError: (Object e) => log('[trailer] yt-dlp -U: $e'),
  );
}

/// [url] if it's a web address, else null. A trailer's address is the
/// server's word, and one like "--update-to=…" is an order to yt-dlp.
Uri? webLink(String url) {
  final uri = Uri.tryParse(url);
  return uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty
      ? uri
      : null;
}

/// A trailer ready to play: [url] for the player, its [subtitles] (WebVTT
/// files, by language), and [close] once done (it may be served from inside
/// Honu).
typedef TrailerStream = ({
  String url,
  List<TrailerSubtitle> subtitles,
  Future<void> Function() close,
});

typedef TrailerSubtitle = ({String name, String url});

/// The video's own subtitles (WebVTT), else YouTube's automatic English
/// captions; never the live chat.
List<TrailerSubtitle> trailerSubtitles(Map info) {
  List<TrailerSubtitle> from(Map? tracks, {String? only, String suffix = ''}) {
    final out = <TrailerSubtitle>[];
    for (final MapEntry(key: lang, value: formats as List)
        in (tracks ?? const {}).entries) {
      if (lang == 'live_chat' || (only != null && lang != only)) continue;
      final all = formats.cast<Map>();
      // Honu reads WebVTT and SRT; the name sits on some formats only.
      final file =
          all.where((f) => f['ext'] == 'vtt').firstOrNull ??
          all.where((f) => f['ext'] == 'srt').firstOrNull;
      if (file == null) continue;
      final name = all.map((f) => f['name']).whereType<String>().firstOrNull;
      out.add((name: '${name ?? lang}$suffix', url: file['url'] as String));
    }
    return out;
  }

  final own = from(info['subtitles'] as Map?);
  return own.isNotEmpty
      ? own
      : from(
          info['automatic_captions'] as Map?,
          only: 'en',
          suffix: ' (automatic)',
        );
}

/// A playable stream for a YouTube [url], up to 1080p with sound. Null
/// when it can't be found (no yt-dlp, offline, the video gone).
///
/// YouTube keeps picture and sound apart now, so files with both are
/// rare. Its HLS playlist joins them (the soundtrack as an audio track)
/// but lists every size from 240p up, and a player takes the first. So
/// Honu trims it to the best H.264 picture up to 1080p (hardware-decoded
/// on the box) plus its soundtrack, and serves that to the player on this
/// device only: the player won't follow web links from a local file.
Future<TrailerStream?> trailerStream(String url) async {
  if (webLink(url) == null) {
    log('[trailer] not a web address');
    return null;
  }
  final ytDlp = await _ytDlp();
  final Map info;
  try {
    final r = await Process.run(ytDlp, [
      '--ignore-config',
      '--dump-json',
      '--no-playlist',
      '--no-warnings',
      '--', // what follows is an address, never an option
      url,
    ]).timeout(const Duration(seconds: 25));
    if (r.exitCode != 0) {
      log('[trailer] yt-dlp ${r.exitCode}: ${'${r.stderr}'.trim()}');
      return null;
    }
    info = jsonDecode('${r.stdout}') as Map;
  } on Object catch (e) {
    log('[trailer] yt-dlp: $e');
    return null;
  }
  final formats = (info['formats'] as List? ?? const []).cast<Map>();
  // A file with both, when there is one (older videos, other sites).
  final both =
      formats
          .where(
            (f) =>
                f['vcodec'] != 'none' &&
                f['acodec'] != 'none' &&
                ((f['height'] as num?) ?? 0) <= 1080 &&
                (f['protocol'] as String? ?? '').startsWith('http'),
          )
          .toList()
        ..sort(
          (a, b) => ((a['height'] as num?) ?? 0).compareTo(
            (b['height'] as num?) ?? 0,
          ),
        );
  final manifest = formats
      .map((f) => f['manifest_url'] as String?)
      .whereType<String>()
      .where((u) => u.contains('m3u8') || u.contains('hls'))
      .firstOrNull;
  final subtitles = trailerSubtitles(info);
  if (manifest != null) {
    final served = await _serveTrimmed(manifest);
    if (served != null) {
      return (url: served.url, subtitles: subtitles, close: served.close);
    }
  }
  if (both.isNotEmpty) {
    return (
      url: both.last['url'] as String,
      subtitles: subtitles,
      close: () async {},
    );
  }
  return null;
}

/// Fetches the HLS [master] playlist, keeps the best H.264 picture up to
/// 1080p and its soundtrack, and serves it on 127.0.0.1.
Future<({String url, Future<void> Function() close})?> _serveTrimmed(
  String master,
) async {
  final String text;
  try {
    final client = HttpClient();
    final res = await (await client.getUrl(Uri.parse(master))).close();
    text = await atMost(res, 5 << 20).transform(utf8.decoder).join();
    client.close();
  } on Object catch (e) {
    log('[trailer] playlist: $e');
    return null;
  }
  final trimmed = trimHls(text);
  if (trimmed == null) return null;
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) {
    req.response.headers.contentType = ContentType(
      'application',
      'vnd.apple.mpegurl',
    );
    req.response
      ..write(trimmed)
      ..close();
  });
  return (
    url: 'http://127.0.0.1:${server.port}/trailer.m3u8',
    close: () => server.close(force: true),
  );
}

/// An HLS master playlist cut down to one picture (H.264, the tallest up
/// to 1080p) and its soundtrack (the default one of its audio group).
/// Null when it has no such picture.
String? trimHls(String master) {
  final lines = master.split('\n').map((l) => l.trimRight()).toList();
  String? attr(String line, String name) {
    final m = RegExp('(?:^|[:,])$name=("([^"]*)"|[^,]*)').firstMatch(line);
    return m == null ? null : m.group(2) ?? m.group(1);
  }

  // Pick the picture.
  int? best;
  var bestHeight = 0;
  for (var i = 0; i < lines.length - 1; i++) {
    final l = lines[i];
    if (!l.startsWith('#EXT-X-STREAM-INF')) continue;
    if (!(attr(l, 'CODECS') ?? '').contains('avc1')) continue;
    final res = attr(l, 'RESOLUTION')?.split('x');
    final h = res == null || res.length < 2 ? 0 : int.tryParse(res[1]) ?? 0;
    if (h > 1080 || h <= bestHeight) continue;
    best = i;
    bestHeight = h;
  }
  if (best == null) return null;
  final picture = lines[best];
  final uri = lines[best + 1];
  final group = attr(picture, 'AUDIO');
  final sound = [
    for (final l in lines)
      if (l.startsWith('#EXT-X-MEDIA') &&
          attr(l, 'TYPE') == 'AUDIO' &&
          (group == null || attr(l, 'GROUP-ID') == group))
        l,
  ];
  // The default soundtrack of the group (else the first).
  final keep = sound.where((l) => attr(l, 'DEFAULT') == 'YES').take(1).toList();
  return [
    '#EXTM3U',
    for (final l in lines)
      if (l.startsWith('#EXT-X-VERSION') ||
          l.startsWith('#EXT-X-INDEPENDENT-SEGMENTS'))
        l,
    ...(keep.isNotEmpty ? keep : sound.take(1)),
    picture,
    uri,
    '',
  ].join('\n');
}
