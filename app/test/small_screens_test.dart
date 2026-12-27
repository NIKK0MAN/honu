// Small screens and large text (job 11): an iPhone SE, the largest everyday
// iPhone text size, and the smallest window on the Mac. And iPads: whole
// screens, and windows beside another app.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/onboarding/services.dart';
import 'package:honu/core/session/settings.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/core/playback/music.dart';
import 'package:honu/features/details/details_page.dart';
import 'package:honu/features/home/home_page.dart';
import 'package:honu/features/library/library_view.dart';
import 'package:honu/features/music/album_page.dart';
import 'package:honu/features/music/artist_page.dart';
import 'package:honu/features/music/music_view.dart';
import 'package:honu/features/player/player_page.dart';
import 'package:honu/features/player/video_parts.dart';
import 'package:honu/features/social/presence.dart';
import 'package:honu/phone/phone_album.dart';
import 'package:honu/phone/phone_details.dart';
import 'package:honu/phone/phone_library.dart';
import 'package:honu/phone/phone_sort_sheet.dart';
import 'package:honu/phone/phone_now_playing.dart';
import 'package:honu/phone/phone_person.dart';
import 'package:honu/phone/phone_ui.dart' show PhonePod;
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/media.dart';
import 'package:honu/ui/pod.dart';
import 'package:honu/ui/pod_menu.dart';
import 'package:honu/ui/theme.dart';
import 'package:honu/ui/tv_canvas.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Opens anything as nearly three hours long, over an hour in; plays nothing.
class _Video extends VideoPlayerPlatform with MockPlatformInterfaceMixin {
  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions o) async => 1;
  @override
  Stream<VideoEvent> videoEventsFor(int id) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(hours: 2, minutes: 52, seconds: 35),
      size: const Size(1920, 1080),
    ),
  );
  @override
  Future<void> play(int id) async {}
  @override
  Future<void> pause(int id) async {}
  @override
  Future<void> seekTo(int id, Duration to) async {}
  @override
  Future<Duration> getPosition(int id) async =>
      const Duration(hours: 1, minutes: 16, seconds: 23);
  @override
  Future<void> setLooping(int id, bool l) async {}
  @override
  Future<void> setMixWithOthers(bool mix) async {}
  @override
  Future<void> setVolume(int id, double v) async {}
  @override
  Future<void> setPlaybackSpeed(int id, double s) async {}
  @override
  Future<void> dispose(int id) async {}
  @override
  Widget buildViewWithOptions(VideoViewOptions o) => const SizedBox();
}

const _long = 'A name long enough to need two whole lines';

Map<String, Object?> _item(String id) => {
  'Id': id,
  'Name': _long,
  'AlbumArtist': 'Somebody',
  'ProductionYear': 2024,
  'ChildCount': 3,
  'RunTimeTicks': 1800000000,
  'Type': switch (id[0]) {
    'a' => 'MusicAlbum',
    'r' => 'MusicArtist',
    's' => 'Audio',
    _ => 'Movie',
  },
  if (id[0] == 'm')
    'People': [
      {'Id': 'm9', 'Name': 'Ada Lane', 'Role': 'Surveyor', 'Type': 'Actor'},
      {'Id': 'm8', 'Name': 'Nora Reed', 'Type': 'Director'},
    ],
  if (id[0] == 'm')
    'MediaSources': [
      {
        'Id': id,
        'MediaStreams': [
          {'Index': 0, 'Type': 'Video', 'Width': 3840},
          {'Index': 1, 'Type': 'Audio', 'DisplayTitle': 'English'},
          {
            'Index': 2,
            'Type': 'Subtitle',
            'DisplayTitle': 'English',
            'IsTextSubtitleStream': true,
          },
        ],
      },
    ],
};

/// Twenty of whatever is asked for.
Future<HttpServer> _serve() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final p = req.uri.path, q = req.uri.queryParameters;
    if (p == '/Sessions' || p.toLowerCase().contains('jam')) {
      req.response.write('[]');
      await req.response.close();
      return;
    }
    final one = RegExp(r'^/Items/([amrs]\d+)$').firstMatch(p)?[1];
    final type = '${q['includeItemTypes'] ?? q['IncludeItemTypes']}';
    final kind = p.startsWith('/Artists')
        ? 'r'
        : type.contains('MusicAlbum')
        ? 'a'
        : type.contains('Audio') || '${q['parentId']}'.startsWith('a')
        ? 's'
        : 'm';
    req.response.write(
      jsonEncode(
        p.endsWith('/PlaybackInfo')
            ? {
                'PlaySessionId': 'p',
                'MediaSources': [
                  {
                    ...(_item('m0')['MediaSources']! as List).first as Map,
                    'SupportsDirectPlay': true,
                  },
                ],
              }
            : one != null
            ? _item(one)
            : p == '/Items/Latest'
            ? [for (var i = 0; i < 20; i++) _item('$kind$i')]
            : {
                'TotalRecordCount': 20,
                'Items': [
                  if (q['startIndex'] == null || q['startIndex'] == '0')
                    for (var i = 0; i < 20; i++) _item('$kind$i'),
                ],
              },
      ),
    );
    await req.response.close();
  });
  return server;
}

void main() {
  late HttpServer server;
  late Jellyfin jf;

  setUpAll(() async {
    HttpOverrides.global = null;
    for (final (family, file) in [
      ('DM Sans', 'DMSans-Variable'),
      ('DM Mono', 'DMMono-Regular'),
    ]) {
      final f = File('assets/fonts/$file.ttf');
      if (!f.existsSync()) continue;
      final font = await f.readAsBytes();
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(font)))).load();
    }
  });
  setUp(() => VideoPlayerPlatform.instance = _Video());
  tearDown(() => phoneLayout = desktopLayout = false);

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// [page] on a screen of [size], text [scale] times as big; anything that
  /// doesn't fit fails as an overflow. [display]: the whole screen, when the
  /// page is in a window on it.
  Future<void> open(
    WidgetTester t,
    Size size,
    Widget Function() page, {
    double scale = 1,
    EdgeInsets padding = EdgeInsets.zero,
    bool phone = true,
    Size? display,
  }) async {
    desktopLayout = true;
    phoneLayout = phone;
    t.view.physicalSize = size;
    t.view.display.size = display ?? size;
    t.view.devicePixelRatio = t.view.display.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(t.view.display.reset);
    server = (await t.runAsync(_serve))!;
    jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              padding: padding,
              viewPadding: padding,
            ),
            child: phone ? child! : TvCanvas(child: child!),
          );
        },
        home: page(),
      ),
    );
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1)); // anything still waiting
    jf.close();
    await t.runAsync(server.close);
  }

  final film = MediaItem(_item('m0'));
  const se = Size(375, 667), bar = EdgeInsets.only(top: 20);

  for (final (name, size, island) in [
    ('iPhone SE', const Size(667, 375), 0.0),
    ('iPhone 17', const Size(874, 402), 62.0),
  ]) {
    testWidgets('$name: the video player fits, its buttons 44 points', (
      t,
    ) async {
      await open(
        t,
        size,
        () => PlayerPage(jellyfin: jf, item: film),
        padding: EdgeInsets.symmetric(horizontal: island),
      );
      final screen = Offset.zero & size;
      void inside(Finder f) {
        final r = t.getRect(f);
        expect(
          screen.contains(r.topLeft) && screen.contains(r.bottomRight),
          isTrue,
          reason: '$f at $r',
        );
      }

      final faces = find.descendant(
        of: find.byType(HonuVideoPod),
        matching: find.byType(PodButton),
      );
      expect(faces, findsWidgets);
      for (var i = 0; i < faces.evaluate().length; i++) {
        expect(t.getRect(faces.at(i)).height, greaterThanOrEqualTo(43.9));
      }
      inside(find.byType(HonuVideoPod));
      inside(find.byType(ScrubBar));
      // Its dot, half of it past the end, is clear of the Dynamic Island.
      final bar = t.getRect(find.byType(ScrubBar));
      expect(bar.left, greaterThan(island + 13));
      expect(bar.right, lessThan(size.width - island - 13));
      final time = t.getSize(find.text('1:16:23 / 2:52:35'));
      expect(time.height, lessThan(30), reason: 'one line');
      inside(find.bySemanticsLabel('Back'));
      expect(
        t.getRect(find.bySemanticsLabel('Back')).height,
        greaterThanOrEqualTo(44),
      );

      // Its menu: all of it on the screen, the last row a scroll away.
      await t.tap(find.bySemanticsLabel('Settings'));
      await settle(t);
      inside(find.byType(PodMenuPanel));
      final last = find.byType(PodMenuRow, skipOffstage: false).last;
      await t.ensureVisible(last);
      await settle(t);
      inside(last);
      await close(t);
    });
  }

  testWidgets('iPhone SE: a film\'s settings scroll to the last', (t) async {
    await open(
      t,
      se,
      () => PhoneDetails(jellyfin: jf, item: film),
      padding: bar,
    );
    await t.tap(find.bySemanticsLabel('Options'));
    await settle(t);
    final rows = find.byType(PhoneMenuRow);
    final shown = [
      for (var i = 0; i < rows.evaluate().length; i++) t.getRect(rows.at(i)),
    ].where((r) => r.bottom <= se.height).length;
    expect(shown, greaterThanOrEqualTo(3));
    await close(t);
  });

  testWidgets('a director opens; back from a cast member keeps your place', (
    t,
  ) async {
    await open(
      t,
      const Size(402, 874),
      () => PhoneDetails(jellyfin: jf, item: film),
      padding: bar,
    );
    await t.tap(find.text('NORA REED'));
    await settle(t);
    expect(find.byType(PhonePerson), findsOneWidget);
    expect(find.textContaining('DIRECTOR'), findsWidgets);
    t.state<NavigatorState>(find.byType(Navigator).first).pop();
    await settle(t);

    final face = find.text('Ada Lane');
    await t.scrollUntilVisible(
      face,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    final place = t.getTopLeft(face);
    await t.tap(face);
    await settle(t);
    expect(find.byType(PhonePerson), findsOneWidget);
    t.state<NavigatorState>(find.byType(Navigator).first).pop();
    await settle(t);
    expect(find.byType(PhonePerson), findsNothing);
    expect(t.getTopLeft(face), place);
    await close(t);
  });

  testWidgets('iPhone SE: the click wheel is big enough to use', (t) async {
    final music = MusicPlayer();
    final nav = GlobalKey();
    await open(t, se, () => SizedBox(key: nav), padding: bar);
    await t.runAsync(
      () => music.play(jf, [MediaItem(_item('s1'))], here: true),
    );
    openPhoneNowPlaying(nav.currentContext!, music);
    await settle(t);
    final menu = t.getCenter(find.bySemanticsLabel('Menu'));
    final play = t.getCenter(find.bySemanticsLabel(RegExp(r'^(Play|Pause)$')));
    expect(play.dy - menu.dy, greaterThan(170));
    expect(play.dy, lessThan(se.height));
    await t.runAsync(music.stop);
    await close(t);
  });

  for (final (name, size) in [
    ('iPad mini', const Size(1133, 744)),
    ('iPad', const Size(1180, 820)),
    ('iPad 13-inch', const Size(1376, 1032)),
  ]) {
    testWidgets('$name: Now Playing is the desktop\'s sideways, the wheel '
        'upright', (t) async {
      final music = MusicPlayer();
      final nav = GlobalKey();
      await open(t, size, () => SizedBox(key: nav), padding: bar);
      await t.runAsync(
        () => music.play(jf, [
          for (var i = 1; i < 9; i++) MediaItem(_item('s$i')),
        ], here: true),
      );
      openPhoneNowPlaying(nav.currentContext!, music);
      await settle(t);
      final menu = find.bySemanticsLabel('Menu');
      expect(menu, findsNothing);
      // The seek bar over the art, level with the pod beside it.
      final art = math.min(size.height, size.width - 420);
      final seek = t.getRect(find.byType(MusicSeekBar));
      final pod = t.getRect(find.byType(PhonePod));
      expect(seek.right, lessThan(art));
      expect(pod.left, greaterThan(art));
      expect(seek.center.dy, closeTo(pod.center.dy, 1));
      await t.tapAt(seek.center);
      await t.pump();
      await t.tap(find.bySemanticsLabel('Repeat, Off'));
      await t.pump();
      expect(music.repeat, isNot(MusicRepeat.off));
      await t.tap(find.text('Lyrics'));
      await settle(t);
      expect(find.text('No lyrics for this song'), findsOneWidget);
      // Turned with a song playing: the wheel, and back.
      t.view.physicalSize = size.flipped;
      await settle(t);
      expect(menu, findsOneWidget);
      expect(find.byType(MusicSeekBar), findsNothing);
      t.view.physicalSize = size;
      await settle(t);
      expect(menu, findsNothing);
      expect(music.current, isNotNull);
      // Pulled down on the art, it closes.
      await t.flingFrom(const Offset(200, 200), const Offset(0, 300), 1500);
      await t.pumpAndSettle();
      expect(find.byType(PhoneNowPlaying), findsNothing);
      await t.runAsync(music.stop);
      await close(t);
    });
  }

  for (final (scale, across) in [(1.0, 3), (1.35, 3), (2.0, 2)]) {
    testWidgets('phone text $scale times: whole names, $across across', (
      t,
    ) async {
      await open(
        t,
        const Size(402, 874),
        () => Scaffold(
          body: PhoneLibraryPage(
            title: 'Movies',
            jellyfin: jf,
            library: (id: 'm', name: 'Movies', collectionType: 'movies'),
          ),
        ),
        scale: scale,
      );
      final names = find.text(_long);
      final top = t.getTopLeft(names.first).dy;
      final row = names.evaluate().indexed.where(
        (e) => t.getTopLeft(names.at(e.$1)).dy == top,
      );
      expect(row, hasLength(across));
      await close(t);

      await open(
        t,
        const Size(402, 874),
        () => PhoneAlbum(jellyfin: jf, album: MediaItem(_item('a1'))),
        scale: scale,
      );
      await close(t);
      await open(
        t,
        const Size(402, 874),
        () => PhoneDetails(jellyfin: jf, item: film),
        scale: scale,
      );
      await close(t);
    });
  }

  const ipad = Size(820, 1180);
  testWidgets('an album sideways: the desktop\'s lines and tabs', (t) async {
    final dir = Directory.systemTemp.createTempSync('honu_album');
    addTearDown(() => dir.deleteSync(recursive: true));
    final music = MusicPlayer();
    await open(
      t,
      const Size(1180, 820),
      () => HonuServices(
        store: ProfileStore(dir, SecureTokenVault(dir)),
        settings: HonuSettings(dir),
        music: music,
        homeBuilder: (_) => const SizedBox(),
        child: PhoneAlbum(jellyfin: jf, album: MediaItem(_item('a1'))),
      ),
    );
    final about = find.textContaining(RegExp(r'^ALBUM · '));
    expect(about, findsOneWidget);
    await t.tap(find.text('Queue'));
    await t.pumpAndSettle();
    expect(find.text('Nothing playing'), findsOneWidget);
    await t.tap(find.text('Album'));
    await t.pumpAndSettle();
    expect(find.text('Nothing playing'), findsNothing);
    // Upright: the phone's arrangement, one line under the name.
    t.view.physicalSize = const Size(820, 1180) * t.view.devicePixelRatio;
    await t.pumpAndSettle();
    expect(find.text('Queue'), findsNothing);
    expect(about, findsNothing);
    await close(t);
  });

  testWidgets('a film sideways: one swipe from the art to the rest and back', (
    t,
  ) async {
    const size = Size(1180, 820);
    await open(t, size, () => PhoneDetails(jellyfin: jf, item: film));
    final pod = find.byType(PhonePod);
    final before = t.getRect(pod);
    await t.flingFrom(const Offset(300, 500), const Offset(0, -150), 900);
    await t.pumpAndSettle();
    final page = t.state<ScrollableState>(find.byType(Scrollable).first);
    expect(page.position.pixels, size.height);
    // Turned upright and back: still there.
    t.view.physicalSize = size.flipped * t.view.devicePixelRatio;
    await t.pumpAndSettle();
    expect(page.position.pixels, greaterThan(size.height));
    t.view.physicalSize = size * t.view.devicePixelRatio;
    await t.pumpAndSettle();
    expect(page.position.pixels, size.height);
    await t.flingFrom(const Offset(300, 300), const Offset(0, 150), 900);
    await t.pumpAndSettle();
    expect(page.position.pixels, 0);
    expect(t.getRect(pod), before);
    await close(t);
  });

  for (final (name, size, display, across) in [
    ('iPad mini', const Size(744, 1133), null, 4),
    ('iPad', ipad, null, 4),
    ('iPad sideways', const Size(1180, 820), null, 6),
    ('iPad 13-inch', const Size(1032, 1376), null, 5),
    ('iPad 13-inch sideways', const Size(1376, 1032), null, 7),
    ('a phone-sized window on an iPad', const Size(375, 755), ipad, 3),
    ('a short window on an iPad', const Size(820, 486), ipad, 4),
  ]) {
    testWidgets('$name: pods fit their page, $across films across', (t) async {
      await open(
        t,
        size,
        display: display,
        () => Scaffold(
          body: PhoneLibraryPage(
            title: 'Movies',
            jellyfin: jf,
            library: (id: 'm', name: 'Movies', collectionType: 'movies'),
          ),
        ),
      );
      final names = find.text(_long);
      final top = t.getTopLeft(names.first).dy;
      final row = names.evaluate().indexed.where(
        (e) => t.getTopLeft(names.at(e.$1)).dy == top,
      );
      expect(row, hasLength(across));
      await close(t);

      for (final page in [
        () => PhoneDetails(jellyfin: jf, item: film),
        () => PhoneAlbum(jellyfin: jf, album: MediaItem(_item('a1'))),
      ]) {
        await open(t, size, display: display, page);
        final pod = t.getRect(find.byType(PhonePod).first);
        expect(pod.width, lessThanOrEqualTo(560));
        // A wide window: in the column right of the art, as tall as it is.
        final left = size.width > size.height
            ? math.min(size.height, size.width - 420)
            : 0;
        expect(pod.center.dx, closeTo((left + size.width) / 2, 1));
        expect(pod.bottom, lessThanOrEqualTo(size.height));
        await close(t);
      }

      await open(
        t,
        size,
        display: display,
        () => PlayerPage(jellyfin: jf, item: film),
      );
      final pod = t.getRect(find.byType(HonuVideoPod));
      expect(pod.left, greaterThanOrEqualTo(0));
      expect(pod.right, lessThanOrEqualTo(size.width));
      await close(t);
    });
  }

  const window = Size(1024, 640);

  testWidgets('smallest window: text no smaller, five films across', (t) async {
    await open(
      t,
      window,
      phone: false,
      () => Scaffold(
        body: LibraryView(
          jellyfin: jf,
          library: (id: 'm', name: 'Movies', collectionType: 'movies'),
          onOpen: (_) {},
          onHome: () {},
          serverName: 'S',
          scroll: ScrollController(),
        ),
      ),
    );
    final films = find.byType(HonuPoster);
    final top = t.getTopLeft(films.first).dy;
    final row = [
      for (var i = 0; i < films.evaluate().length; i++) t.getRect(films.at(i)),
    ].where((r) => r.top == top).toList();
    expect(row, hasLength(5));
    // As wide as in a 1280 window, where seven fit.
    expect(row.first.width, closeTo(213 * 1280 / 1920, 1));
    expect(row.last.right, closeTo(window.width - row.first.left, 1));
    await close(t);
  });

  testWidgets('smallest window: your status is still at Home\'s right', (
    t,
  ) async {
    await open(t, window, phone: false, () => HomePage(jellyfin: jf));
    expect(t.getRect(find.byType(Presence)).right, closeTo(window.width, 1));
    await close(t);
  });

  for (final (name, page) in [
    ('a film', () => DetailsPage(jellyfin: jf, item: film)),
    (
      'music',
      () => Scaffold(
        body: MusicView(
          jellyfin: jf,
          library: (id: 'mu', name: 'Music', collectionType: 'music'),
        ),
      ),
    ),
    (
      'an artist',
      () => ArtistPage(jellyfin: jf, artist: MediaItem(_item('r1'))),
    ),
    ('an album', () => AlbumPage(jellyfin: jf, album: MediaItem(_item('a1')))),
  ]) {
    testWidgets('smallest window: $name fits', (t) async {
      await open(t, window, page, phone: false);
      final pod = find.byType(HonuPod);
      if (name != 'music') {
        final r = t.getRect(pod.first);
        expect(r.right, lessThan(window.width - 20));
        expect(r.left, greaterThan(window.width / 2));
      }
      await close(t);
    });
  }
}
