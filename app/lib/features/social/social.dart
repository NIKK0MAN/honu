// Honu Social in the app: checks in with the server
// plugin every few seconds, which keeps you online and brings back your
// friends' statuses and what they're playing. Without the plugin
// [available] stays false and screens show no social parts.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/updates.dart' show storeBuild;
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/log.dart';
import '../../ui/layout.dart';
import '../../ui/nav.dart';

/// What a friend is playing.
typedef FriendActivity = ({
  String itemId,

  /// Jellyfin's item type: Movie, Episode, Audio, Book…
  String type,
  String name,
  String? seriesId,
  String? seriesName,
  int? season,
  int? episode,
  Duration runtime,
  Duration position,

  /// Whose picture to show: the show, the album, else the item itself.
  String artId,

  /// Music: the artist(s) and the album (to open).
  String? artist,
  String? albumId,
});

class Friend {
  Friend(Map raw)
    : id = raw['Id'] as String,
      name = raw['Name'] as String? ?? '',
      status = _status(raw['Status'] as String?),
      activity = switch (raw['Activity']) {
        final Map a => (
          itemId: a['Id'] as String,
          type: a['Type'] as String? ?? '',
          name: a['Name'] as String? ?? '',
          seriesId: a['SeriesId'] as String?,
          seriesName: a['SeriesName'] as String?,
          season: a['ParentIndexNumber'] as int?,
          episode: a['IndexNumber'] as int?,
          runtime: _ticks(a['RunTimeTicks']),
          position: _ticks(a['PositionTicks']),
          artId: a['ArtId'] as String? ?? a['Id'] as String,
          artist:
              a['AlbumArtist'] as String? ??
              (a['Artists'] as List?)?.cast<String>().join(', '),
          albumId: a['AlbumId'] as String?,
        ),
        _ => null,
      };

  final String id;
  final String name;

  /// Null: offline (or Invisible, which looks the same).
  final HonuStatus? status;
  final FriendActivity? activity;

  /// A book's author, looked up once per book (the server sends none).
  String? author;

  /// "Low Tide · S2 E4", "Alright · Kendrick Lamar", "Dune · Frank
  /// Herbert", or a film's name.
  String? get watching => switch (activity) {
    null => null,
    final a when a.type == 'Episode' =>
      '${a.seriesName ?? a.name} · S${a.season ?? 1} E${a.episode ?? 1}',
    final a when a.type == 'Audio' && (a.artist ?? '').isNotEmpty =>
      '${a.name} · ${a.artist}',
    final a when a.type == 'Book' && (author ?? '').isNotEmpty =>
      '${a.name} · $author',
    final a => a.name,
  };

  /// "Watching", "Listening to" or "Reading", before [watching].
  String get doing => switch (activity?.type) {
    'Audio' || 'AudioBook' => 'Listening to',
    'Book' => 'Reading',
    _ => 'Watching',
  };

  /// What their pod shows: a title and the line under it ("S2 E4 · The
  /// Lighthouse", the artist), and what details opens (show, album, film).
  ({String title, String? line, String openId})? get playing =>
      switch (activity) {
        null => null,
        // Books have a series name too (a book series), but no episodes.
        final a when a.type == 'Episode' && a.seriesName != null => (
          title: a.seriesName!,
          line: 'S${a.season ?? 1} E${a.episode ?? 1} · ${a.name}',
          openId: a.seriesId ?? a.itemId,
        ),
        final a when a.type == 'Audio' => (
          title: a.name,
          line: a.artist,
          openId: a.albumId ?? a.itemId,
        ),
        final a when a.type == 'Book' => (
          title: a.name,
          line: (author ?? '').isEmpty ? null : author,
          openId: a.itemId,
        ),
        final a => (title: a.name, line: null, openId: a.itemId),
      };

  static Duration _ticks(Object? t) =>
      Duration(microseconds: ((t as num?) ?? 0) ~/ 10);

  static HonuStatus? _status(String? s) => switch (s) {
    'online' => HonuStatus.online,
    'away' => HonuStatus.away,
    'dnd' => HonuStatus.doNotDisturb,
    _ => null,
  };
}

/// The book open in the reader (its id), told to friends with each
/// check-in; the reader sets it while open.
final nowReading = ValueNotifier<String?>(null);

class Social extends ChangeNotifier with WidgetsBindingObserver {
  Social(
    this.jellyfin, {
    this.every = const Duration(seconds: 10),
    this.idleAfter = const Duration(minutes: 10),
  });

  final Jellyfin jellyfin;
  final Duration every;

  /// Away by itself after this long without input.
  final Duration idleAfter;

  /// The one running (Home's), for pages that open a friend's profile.
  static Social? current;

  /// The plugin answered: social parts show.
  bool available = false;

  /// The status you picked.
  HonuStatus mine = HonuStatus.online;

  /// Everyone else on the server: online first, then by name.
  List<Friend> friends = const [];

  /// People you blocked; null when this server's Honu Social is too old to
  /// block or report.
  List<({String id, String name})>? blocked;

  /// The App Store asks for a way to report and block wherever people's
  /// words show: with a Honu Social that has none, they don't.
  bool tooOld = storeBuild; // until the server says

  /// The server's first answer: only then is [tooOld] known.
  Future<void>? ready;

  /// You run this server: you may delete others' reviews.
  bool admin = false;

  Future<void> block(String id, {bool on = true}) async {
    await jellyfin.block(id, on: on);
    await refresh();
  }

  List<Friend> get online => [
    for (final f in friends)
      if (f.status != null) f,
  ];

  Timer? _timer;
  DateTime _lastInput = DateTime.now();

  /// Books' authors by item id ('' when a book has none).
  final _authors = <String, String>{};

  void start() {
    current = this;
    FocusManager.instance.addListener(_input);
    // Touch and the mouse mostly leave the focus where it is.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    WidgetsBinding.instance.addObserver(this);
    nowReading.addListener(refresh);
    // Locked: every third time still keeps you online (Honu Social waits
    // 40 s for a check-in).
    _timer ??= Timer.periodic(every, (t) {
      if (!phoneAway || t.tick % 3 == 0) refresh();
    });
    ready = refresh();
  }

  DateTime _checked = DateTime(0);

  /// In use: friends are at most about 5 s old, and being away ends now.
  void _input() {
    final now = DateTime.now();
    final idle = now.difference(_lastInput) >= idleAfter;
    _lastInput = now;
    if (idle || now.difference(_checked) >= const Duration(seconds: 5)) {
      refresh();
    }
  }

  void _pointer(PointerEvent _) => _input();

  /// Back from the lock screen or another app: checked in at once, asked
  /// again while the network comes back.
  @override
  Future<void> didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state != AppLifecycleState.resumed) return;
    _lastInput = DateTime.now();
    for (var i = 0; i < 4 && _timer != null && !await refresh(); i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  /// Statuses picked here: an answer asked for before the last one is old.
  int _picked = 0;

  /// The last check asked and the last answered: an older answer coming
  /// late isn't news.
  int _asked = 0, _answered = 0;

  /// Checks in; whether the server answered.
  Future<bool> refresh() async {
    final picked = _picked, ask = ++_asked;
    _checked = DateTime.now();
    try {
      final r = await jellyfin.socialFriends(
        idle: DateTime.now().difference(_lastInput) >= idleAfter,
        reading: nowReading.value,
      );
      if (picked != _picked || ask < _answered) return true;
      _answered = ask;
      tooOld = storeBuild && r['Blocked'] == null;
      if (tooOld) return true;
      available = true;
      mine = switch (r['Status']) {
        'Away' => HonuStatus.away,
        'Dnd' => HonuStatus.doNotDisturb,
        'Invisible' => HonuStatus.invisible,
        _ => HonuStatus.online,
      };
      friends = [
        for (final f in (r['Friends'] as List? ?? const []).cast<Map>())
          Friend(f),
      ];
      blocked = [
        for (final b in (r['Blocked'] as List? ?? const []).cast<Map>())
          (id: b['Id'] as String, name: b['Name'] as String? ?? ''),
      ];
      if (r['Blocked'] == null) blocked = null;
      admin = r['Admin'] == true;
      // A friend's new picture shows on the next check (an older plugin
      // sends no version: their picture shows as first loaded).
      for (final f in (r['Friends'] as List? ?? const []).cast<Map>()) {
        if (f.containsKey('ImageTag')) {
          Jellyfin.userImageTags[f['Id'] as String] =
              f['ImageTag'] as String? ?? 'none';
        }
      }
      for (final f in friends) {
        final a = f.activity;
        if (a?.type != 'Book') continue;
        f.author = _authors[a!.itemId];
        if (f.author == null) _lookUpAuthor(a.itemId);
      }
    } on JellyfinException catch (e) {
      // Not installed (404) hides social; any other trouble keeps what was
      // there until the next try.
      if (!e.missing) return false;
      available = false;
      friends = const [];
    } on Object catch (e) {
      log('[social] an odd answer: $e');
      return true;
    }
    if (_timer != null) notifyListeners();
    return true;
  }

  Future<void> _lookUpAuthor(String bookId) async {
    _authors[bookId] = ''; // asked once
    try {
      final author = (await jellyfin.item(bookId)).author ?? '';
      _authors[bookId] = author;
      if (author.isEmpty) return;
      for (final f in friends) {
        if (f.activity?.itemId == bookId) f.author = author;
      }
      if (_timer != null) notifyListeners();
    } on JellyfinException {
      _authors.remove(bookId); // try again next time
    }
  }

  Future<void> setStatus(HonuStatus status) async {
    final old = mine;
    _picked++;
    mine = status;
    notifyListeners();
    try {
      await jellyfin.setSocialStatus(switch (status) {
        HonuStatus.online => 'Online',
        HonuStatus.away => 'Away',
        HonuStatus.doNotDisturb => 'Dnd',
        HonuStatus.invisible => 'Invisible',
      });
    } on JellyfinException {
      mine = old;
      notifyListeners();
    }
    _picked++; // answers from while it was being saved
  }

  @override
  void dispose() {
    if (current == this) current = null;
    // Switching profile (or leaving): offline right away. Older plugins
    // don't know Bye; that's fine.
    if (_timer != null && available) {
      jellyfin.socialBye().then((_) {}, onError: (_) {});
    }
    if (_timer != null) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    }
    _timer?.cancel();
    _timer = null;
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance.removeListener(_input);
    nowReading.removeListener(refresh);
    super.dispose();
  }
}
