// Jellyfin client: server info, sign-in (password or Quick Connect),
// the Home rows, images and direct-play URLs. Uses dart:io (and the html
// parser, for descriptions).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:html/parser.dart' as html;

import '../files.dart' show atMost;
import '../layout_mode.dart'
    show isTablet, layoutFollowsWindow, layoutJustChanged;

part 'jellyfin_editing.dart';
part 'jellyfin_library.dart';
part 'jellyfin_playback.dart';
part 'jellyfin_playlists.dart';
part 'jellyfin_social.dart';
part 'jellyfin_types.dart';

/// This build's version (Settings › About), from the release tag: release
/// builds pass --dart-define=HONU_VERSION=X.Y.Z; any other build says "dev".
const honuVersion = String.fromEnvironment('HONU_VERSION', defaultValue: 'dev');

/// Honu needs Jellyfin 12 or newer.
const minimumJellyfinMajor = 12;

/// Why a call to the server failed, in terms a screen can act on.
enum JellyfinError { unreachable, unauthorized, other }

class JellyfinException implements Exception {
  JellyfinException(this.error, [this.detail = '']);
  final JellyfinError error;
  final String detail;

  /// The server has no such thing (404).
  bool get missing => detail.endsWith('-> 404');

  /// Honu Social won't post these words (422).
  bool get badWords => detail.endsWith('-> 422');

  /// Honu Social has had enough of these for today (429).
  bool get tooMany => detail.endsWith('-> 429');

  /// Its https certificate can't be trusted (Honu refuses it).
  bool get badCertificate => detail.contains('CERTIFICATE_VERIFY_FAILED');
  @override
  String toString() => 'JellyfinException($error, $detail)';
}

class Jellyfin {
  Jellyfin(this.baseUrl, {required this.deviceId, this.token, this.userId});

  /// Where the server's reached; can move to another of [addresses].
  String baseUrl;

  /// All the server's addresses (home and away), from the profile.
  List<String> addresses = const [];

  /// The server's own id, from the profile. With it, whoever answers at
  /// [baseUrl] is asked who they are before the sign-in key is sent: on
  /// another Wi-Fi, home's address can be someone else's machine. A copied
  /// id still gets through; only https stops that.
  String? serverId;

  /// The address found to be this server, until the network goes.
  String? _known;
  Future<void>? _asking;

  bool get _unsure => serverId != null && token != null && _known != baseUrl;

  /// Asked before anything else once the network has gone: with no answer
  /// here, the server's other addresses are tried, so whatever asks next (a
  /// try again) gets through wherever it's reached now.
  Future<void> findServer() => _asking ??= () async {
    try {
      await publicInfo();
    } on JellyfinException catch (e) {
      if (e.error != JellyfinError.unreachable || !await moveToAnswering()) {
        rethrow;
      }
    }
  }().whenComplete(() => _asking = null);

  /// Throws when what answers at the server's address isn't it (someone
  /// else's network): for what the player opens by itself, with the key.
  Future<void> makeSure() async {
    if (_unsure) await findServer();
  }

  /// Not answering here: moves to another of [addresses] that answers.
  /// Opened offline, Honu takes the first listed, which may not be the
  /// one that works once the network's back.
  Future<bool> moveToAnswering() async {
    for (final a in addresses) {
      if (a == baseUrl) continue;
      try {
        final there = Jellyfin(a, deviceId: deviceId)..serverId = serverId;
        await there.publicInfo().timeout(const Duration(seconds: 3));
      } on Object {
        continue;
      }
      baseUrl = a;
      _known = a; // it said who it is
      lastAnswer = DateTime.now();
      reachable.value = true;
      return true;
    }
    return false;
  }

  final String deviceId;
  String? token;
  String? userId;

  /// False once a request finds no network (airplane mode, the server's
  /// machine off); true again at the next answer. The phone's sections
  /// show the offline message while it's false.
  final reachable = ValueNotifier<bool>(true);

  /// When the server last answered (the phone checks in when it's quiet).
  DateTime lastAnswer = DateTime.now();

  /// Phones: each page's last answer is kept here, so offline the pages
  /// still show what they had (what's not downloaded greyed). Null: none.
  /// shortcut: never trimmed (a few MB of JSON); add a size cap if it grows.
  Directory? pageCache;

  /// Named by the account, not the address: a server with a home and an
  /// away address is reached by either, and offline by the first listed.
  File _cached(String path) {
    var h = 0xcbf29ce484222325; // FNV-1a: the same name every run
    for (final b in '${userId ?? baseUrl}$path'.codeUnits) {
      h = ((h ^ b) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return File('${pageCache!.path}/${h.toUnsigned(64).toRadixString(16)}');
  }

  HttpClient _http = _client();
  static HttpClient _client() =>
      HttpClient()..connectionTimeout = const Duration(seconds: 6);

  /// The network went away (airplane mode): kept connections are dead, so
  /// the next request (a try again) opens new ones instead of waiting on
  /// those. Requests still on [used] finish by themselves.
  Never _unreachable(String detail, {bool sure = true, HttpClient? used}) {
    if (used == null || identical(used, _http)) {
      _http.close();
      _http = _client();
      _known = null;
    }
    if (sure) reachable.value = false;
    throw JellyfinException(JellyfinError.unreachable, detail);
  }

  Map<String, String> get headers => {
    'Authorization': authHeader(deviceId: deviceId, token: token),
  };

  /// A computer's window getting narrow or wide builds its pages anew, in
  /// the other layout: they get their last answers from here at once,
  /// without asking the server. Any change made there empties it.
  final _answers = <String, String>{};
  static const _mostAnswers = 80;

  /// Changes made so far: an answer asked for before one isn't kept after it.
  int _changes = 0;

  void _remember(String path, String text) {
    _answers.remove(path);
    if (_answers.length >= _mostAnswers) _answers.remove(_answers.keys.first);
    _answers[path] = text;
  }

  /// Sent all the time; what a page shows doesn't come from it, or the page
  /// asks again by itself. Not Stopped: Continue watching has moved on.
  static final _chatter = RegExp(
    '/Sessions(?!/Playing/Stopped)|/SyncPlay/|/HonuSocial/(Queue|Jam|Party|Status|Bye)',
  );

  /// JSON reply: a map, or a list for a few endpoints (Latest).
  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    ContentType? contentType,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    // Not /System: the server's info is how the phone tells it's back. Nor
    // what's on right now: asked every few seconds, each answer was a write
    // to the phone's storage, and an old one means nothing offline.
    final page =
        method == 'GET' &&
        !path.startsWith(
          RegExp('/System/|/Sessions|/HonuSocial/(Queues|Jam|Part|Friends)'),
        );
    final keep = page && pageCache != null;
    if (layoutFollowsWindow) {
      if (page && layoutJustChanged) {
        if (_answers[path] case final last?) return jsonDecode(last);
      }
    }
    final change = method != 'GET' && !path.startsWith(_chatter);
    if (change) _answers.clear(); // and again once it's made
    try {
      return await _ask(method, path, body, contentType, timeout, page);
    } on JellyfinException catch (e) {
      if (!keep || e.error != JellyfinError.unreachable) rethrow;
      // No server: its last answer, if this phone has one.
      try {
        return jsonDecode(await _cached(path).readAsString());
      } on Object {
        // Never kept, or cut off while it was.
      }
      rethrow;
    } finally {
      if (change) {
        _answers.clear();
        _changes++;
      }
    }
  }

  Future<dynamic> _ask(
    String method,
    String path,
    Object? body,
    ContentType? contentType,
    Duration timeout,
    bool page,
  ) async {
    final who = path == _whoPath;
    if (!who && _unsure) await findServer();
    final at = baseUrl;
    final http = _http, changes = _changes;
    HttpClientRequest? req;
    final HttpClientResponse res;
    final String text;
    try {
      req = await http.openUrl(method, Uri.parse('$at$path'));
      (who ? {'Authorization': authHeader(deviceId: deviceId)} : headers)
          .forEach(req.headers.set);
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
      text = await _text(res, timeout);
    } on SocketException catch (e) {
      _unreachable(e.message, used: http);
    } on TimeoutException {
      // Maybe just a slow answer: the phone's check-in decides.
      req?.abort();
      _unreachable('timed out', sure: false, used: http);
    } on HandshakeException catch (e) {
      _unreachable(e.message, used: http);
    } on HttpException catch (e) {
      // A kept connection dropped (the network went): maybe just that one.
      _unreachable(e.message, sure: false, used: http);
    } on FormatException catch (e) {
      throw JellyfinException(JellyfinError.unreachable, e.message);
    } on ArgumentError catch (e) {
      // Not a web address: typed so, or where the server sent us on to.
      throw JellyfinException(JellyfinError.unreachable, '${e.message}');
    }
    if (who && serverId != null && res.statusCode == 200) {
      if (!text.contains('"$serverId"')) _unreachable('another server');
      _known = at;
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
    final Object? answer;
    try {
      answer = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    } on FormatException {
      // A web page from something in between (a proxy, a hotel's sign-in).
      throw JellyfinException(JellyfinError.other, '$path: not an answer');
    }
    if (layoutFollowsWindow &&
        page &&
        text.length < 1000000 &&
        changes == _changes) {
      _remember(path, text);
    }
    if (page && pageCache != null && text.isNotEmpty) {
      try {
        final f = _cached(path);
        await f.parent.create(recursive: true);
        await f.writeAsString(text);
      } on FileSystemException {
        // Not kept: it just won't show offline.
      }
    }
    return answer;
  }

  /// All of [res], given up on when nothing more comes for [wait].
  static Future<String> _text(Stream<List<int>> res, Duration wait) =>
      const Utf8Decoder(allowMalformed: true)
          .bind(atMost(res.timeout(wait), 100 << 20))
          .join();

  static const _whoPath = '/System/Info/Public';

  /// Name, id and version, without signing in.
  Future<ServerInfo> publicInfo() async {
    final r = await _send('GET', _whoPath);
    if (r is! Map) throw JellyfinException(JellyfinError.other, 'not a server');
    if ((r['Id'], r['ServerName'], r['Version']) case (
      final String? id,
      final String? name,
      final String? version,
    )) {
      return ServerInfo(
        address: baseUrl,
        id: id ?? '',
        name: name ?? 'Jellyfin',
        version: version ?? '0',
      );
    }
    throw JellyfinException(JellyfinError.other, 'not a server');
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

  /// Display name of the signed-in user (set by sign-in).
  String? userName;

  void _takeSession(Object? r) {
    if (r case {
      'AccessToken': final String key,
      'User': {'Id': final String id} && final Map user,
    }) {
      token = key;
      userId = id;
      final name = user['Name'];
      userName = name is String ? name : null;
    } else {
      throw JellyfinException(JellyfinError.other, 'sign-in: not an answer');
    }
  }

  /// Starts Quick Connect; returns (secret, code shown to the user).
  Future<({String secret, String code})> startQuickConnect() async {
    final r = await _send('POST', '/QuickConnect/Initiate');
    if (r case {'Secret': final String secret, 'Code': final String code}) {
      return (secret: secret, code: code);
    }
    throw JellyfinException(JellyfinError.other, 'Quick Connect: no code');
  }

  Future<bool> quickConnectApproved(String secret) async {
    final r = await _send('GET', '/QuickConnect/Connect?secret=$secret');
    return r is Map && r['Authenticated'] == true;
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
  static const _songFields =
      'fields=Overview,Genres,PrimaryImageAspectRatio,MediaStreams'
      '&enableUserData=true&imageTypeLimit=1';

  /// Narrows a library's list to names matching [search], if any.
  static String _searchTerm(String? search) =>
      search == null || search.trim().isEmpty
      ? ''
      : '&searchTerm=${Uri.encodeQueryComponent(search.trim())}';

  /// See [JellyfinLibrary.genres].
  final _genres = <String, Future<List<String>>>{};

  final _similar = <String, Future<List<MediaItem>>>{};

  /// [ids] for an address, a hundred at a time: servers refuse one longer
  /// than about 8 KB (some 245 ids).
  static Iterable<String> _hundreds(List<String> ids) sync* {
    for (var at = 0; at < ids.length; at += 100) {
      yield ids.skip(at).take(100).join(',');
    }
  }

  /// Each user's picture version, as last heard (your own from the server,
  /// friends' from Honu Social).
  static final userImageTags = <String, String>{};

  /// Ends this device's session on the server (sign out).
  Future<void> logout() => _send('POST', '/Sessions/Logout');

  /// Each device's last playback report to the server, as the server
  /// wrote it (a marker: changes with each report, compared as is).
  final checkIns = <String, String>{};

  /// A jam's queue as the host shares it: songs, who added each, the place.
  /// No [items]: as last time.
  static Map<String, Object?> jamState(
    List<({String id, String? addedBy})>? items,
    int index, {
    required Duration position,
    required bool playing,
    double? volume,
  }) => {
    'Items': items == null
        ? null
        : [
            for (final i in items) {'ItemId': i.id, 'AddedBy': i.addedBy},
          ],
    'Index': index,
    'PositionMs': position.inMilliseconds,
    'Playing': playing,
    if (volume != null) 'Volume': (volume * 100).round(),
  };

  /// Closes open connections (sign-out, switching profile, tests).
  void close() => _http.close(force: true);
}
