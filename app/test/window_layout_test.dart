// A computer's window getting narrow and wide again: the phone's pages and
// the desktop's, with where you are and what's playing kept.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/app.dart';
import 'package:honu/core/downloads.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/playback/music.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/core/session/settings.dart';
import 'package:honu/features/details/details_page.dart';
import 'package:honu/features/details/details_settings.dart';
import 'package:honu/features/downloads/download_parts.dart';
import 'package:honu/features/downloads/downloads_page.dart';
import 'package:honu/features/home/home_page.dart';
import 'package:honu/features/home/signed_in.dart';
import 'package:honu/features/library/explore_page.dart';
import 'package:honu/features/library/library_view.dart';
import 'package:honu/features/music/album_page.dart';
import 'package:honu/features/music/mini_player.dart';
import 'package:honu/features/onboarding/services.dart';
import 'package:honu/features/open_page.dart';
import 'package:honu/features/settings/settings_page.dart';
import 'package:honu/features/playback/open_item.dart';
import 'package:honu/features/player/player_page.dart';
import 'package:honu/features/player/video_parts.dart';
import 'package:honu/features/search/search_view.dart';
import 'package:honu/features/social/social.dart';
import 'package:honu/phone/phone_details.dart';
import 'package:honu/phone/phone_downloads.dart';
import 'package:honu/phone/phone_library.dart';
import 'package:honu/phone/phone_mini_player.dart' show phoneMiniMusic;
import 'package:honu/phone/phone_search.dart';
import 'package:honu/phone/phone_shell.dart';
import 'package:honu/phone/phone_sort_sheet.dart' show PhoneMenuRow;
import 'package:honu/phone/phone_ui.dart';
import 'package:honu/phone/phone_whos_watching.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/blurhash.dart';
import 'package:honu/ui/nav.dart';
import 'package:honu/ui/pod.dart';
import 'package:honu/ui/tokens.dart';
import 'package:honu/ui/sheet.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Counts the films opened; plays nothing.
class _Video extends VideoPlayerPlatform with MockPlatformInterfaceMixin {
  int opened = 0;
  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions o) async => ++opened;
  @override
  Stream<VideoEvent> videoEventsFor(int id) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(hours: 2),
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
  Future<Duration> getPosition(int id) async => const Duration(minutes: 9);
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

Map<String, Object?> _film(int i) => _item('m$i');

/// By its id's letter.
Map<String, Object?> _item(String id) => {
  'Id': id,
  'Type': switch (id[0]) {
    'a' => 'MusicAlbum',
    'r' => 'MusicArtist',
    's' => 'Audio',
    'b' => 'Book',
    't' => 'Series',
    'c' => 'BoxSet',
    _ => 'Movie',
  },
  'Name': id[0] == 'm' ? 'Film ${id.substring(1)}' : 'Number $id',
  if (id[0] == 'm' || id[0] == 't')
    'BackdropImageTags': ['b$id'], // Home's hero
  'AlbumArtist': 'Somebody',
  'AlbumId': 'a1',
  'Overview': 'A story long enough to need more than one line. ' * 6,
  'People': [
    {'Id': 'p1', 'Name': 'Ada Lane', 'Role': 'Surveyor', 'Type': 'Actor'},
    {'Id': 'p2', 'Name': 'Nora Reed', 'Type': 'Director'},
  ],
  'ProductionYear': 2024,
  'RunTimeTicks': 72000000000,
  'MediaSources': [
    {'Id': id, 'SupportsDirectPlay': true, 'MediaStreams': <Object>[]},
  ],
};

/// Every picture: one pixel.
final _dot = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// What the server was asked, in order.
final _asked = <String>[];

Future<HttpServer> _serve() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final p = req.uri.path;
    if (!RegExp('^/(Sessions|HonuSocial|System|socket)|/Images/').hasMatch(p)) {
      _asked.add('${req.method} ${req.uri}');
    }
    if (p.contains('/Images/')) {
      req.response.add(_dot);
      await req.response.close();
      return;
    }
    // No Honu Social there.
    if (p.startsWith('/HonuSocial')) {
      req.response.statusCode = 404;
      await req.response.close();
      return;
    }
    final q = req.uri.queryParameters;
    final type = '${q['includeItemTypes'] ?? q['IncludeItemTypes']}';
    final kind = q.keys.any((k) => k.toLowerCase() == 'searchterm')
        ? 'm'
        : p.startsWith('/Artists')
        ? 'r'
        : type.contains('MusicAlbum')
        ? 'a'
        : type.contains('Audio') || '${q['parentId']}'.startsWith('a')
        ? 's'
        : type.contains('Book')
        ? 'b'
        : type.contains('Series')
        ? 't'
        : 'm';
    final Object reply = p == '/UserViews'
        ? {
            'Items': [
              for (final (id, name, type) in [
                ('lib', 'Movies', 'movies'),
                ('tv', 'TV', 'tvshows'),
                ('mu', 'Music', 'music'),
                ('bk', 'Books', 'books'),
              ])
                {'Id': id, 'Name': name, 'CollectionType': type},
            ],
          }
        : p.endsWith('/PlaybackInfo')
        ? {'PlaySessionId': 'p', 'MediaSources': _film(0)['MediaSources']}
        : RegExp(r'^/Items/[a-z]\d$').hasMatch(p)
        ? _item(p.substring(7))
        : p == '/Sessions' || p == '/Items/Latest'
        ? <Object>[]
        : {
            'TotalRecordCount': 9,
            'Items': [
              if ((req.uri.queryParameters['startIndex'] ?? '0') == '0')
                for (var i = 0; i < 9; i++) _item('$kind$i'),
            ],
          };
    req.response.write(jsonEncode(reply));
    await req.response.close();
  });
  return server;
}

void main() {
  const wide = Size(1440, 900), narrow = Size(420, 860);
  late HttpServer server;
  late Jellyfin jf;
  late Directory dir;
  late _Video video;

  setUpAll(() async {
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
  setUp(() {
    HttpOverrides.global = null;
    VideoPlayerPlatform.instance = video = _Video();
    desktopLayout = layoutFollowsWindow = true;
    dir = Directory.systemTemp.createTempSync('honu_window');
    downloads = Downloads('${dir.path}/downloads');
  });
  tearDown(() {
    phoneMiniMusic.value = null;
    desktopLayout = layoutFollowsWindow = phoneLayout = phoneWindow = false;
    dir.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> resize(WidgetTester t, Size size) async {
    t.view.physicalSize = size;
    await settle(t);
  }

  NavigatorState nav(WidgetTester t) => t.state(find.byType(Navigator).first);

  /// Honu, signed in, in a wide window ([before] Home asks the server).
  Future<void> open(WidgetTester t, {Future<void> Function()? before}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = wide;
    addTearDown(t.view.reset);
    server = (await t.runAsync(_serve))!;
    jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    await t.pumpWidget(
      HonuApp(
        store: ProfileStore(dir, SecureTokenVault(dir)),
        settings: HonuSettings(dir),
        homeBuilder: (jf) => SignedIn(jellyfin: jf),
      ),
    );
    await before?.call();
    final context = nav(t).context;
    HonuServices.of(context).goHome(nav(t).overlay!.context, jf);
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    nav(t).popUntil((r) => r.isFirst);
    await settle(t);
    phoneMiniMusic.value = null; // the app's, about to go
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
    jf.close();
    await t.runAsync(server.close);
  }

  test('the layout changes at one width going down, another going up', () {
    expect(fitWindow(830), isFalse, reason: 'still the desktop');
    expect(fitWindow(810), isTrue);
    expect(phoneLayout && phoneWindow, isTrue);
    expect(fitWindow(830), isFalse, reason: 'no flicking back');
    expect(fitWindow(844), isTrue);
    expect(phoneLayout || phoneWindow, isFalse);
    desktopLayout = false;
    expect(fitWindow(400), isFalse, reason: 'the TV layout has its own');
  });

  testWidgets('Home: the same section, and Social carries on', (t) async {
    await open(t);
    expect(find.byType(HomePage), findsOneWidget);
    final social = Social.current;
    await t.tap(find.text('Movies'));
    await settle(t);
    await resize(t, narrow);
    expect(find.byType(PhoneShell), findsOneWidget);
    expect(find.byType(HomePage), findsNothing);
    expect(find.byType(PhoneLibraryPage), findsOneWidget);
    expect(Social.current, same(social));
    await resize(t, wide);
    expect(find.byType(LibraryView), findsOneWidget);
    expect(Social.current, same(social));
    await close(t);
  });

  testWidgets('a film\'s page stays, with a Back button and Esc', (t) async {
    await open(t);
    openItem(nav(t).overlay!.context, jf, MediaItem(_film(3)));
    await settle(t);
    expect(find.byType(DetailsPage), findsOneWidget);
    await resize(t, narrow);
    expect(t.widget<PhoneDetails>(find.byType(PhoneDetails)).item.id, 'm3');
    await resize(t, wide);
    expect(t.widget<DetailsPage>(find.byType(DetailsPage)).item.id, 'm3');
    await resize(t, narrow);
    await t.tap(find.byType(PhoneBack));
    await settle(t);
    expect(find.byType(PhoneDetails), findsNothing);
    expect(find.byType(PhoneShell), findsOneWidget);
    openItem(nav(t).overlay!.context, jf, MediaItem(_film(3)));
    await settle(t);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(find.byType(PhoneDetails), findsNothing);
    await resize(t, wide);
    openItem(nav(t).overlay!.context, jf, MediaItem(_film(3)));
    await settle(t);
    await resize(t, narrow);
    expect(find.byType(PhoneDetails), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(find.byType(PhoneDetails), findsNothing, reason: 'Esc, resized');
    await close(t);
  });

  testWidgets('a film\'s second screen stays as the window is resized', (
    t,
  ) async {
    await open(t);
    openItem(nav(t).overlay!.context, jf, MediaItem(_film(3)));
    await settle(t);
    final page = find.byType(DetailsPage);
    ScrollPosition at() => t
        .stateList<ScrollableState>(
          find.descendant(of: page, matching: find.byType(Scrollable)),
        )
        .firstWhere((s) => s.position.axis == Axis.vertical)
        .position;
    double split() => splitHeight(t.element(page));
    at().jumpTo(split());
    await settle(t);
    for (final size in [const Size(1106, 900), const Size(1500, 860)]) {
      await resize(t, size);
      expect(at().pixels, closeTo(split(), 1), reason: '$size');
    }
    await close(t);
  });

  testWidgets('a film plays on', (t) async {
    await open(t);
    nav(t).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerPage(jellyfin: jf, item: MediaItem(_film(0))),
      ),
    );
    await settle(t);
    expect(video.opened, 1);
    await resize(t, narrow);
    // A click on the picture leaves the controls up, as it does when wide.
    await t.tapAt(t.getCenter(find.byType(PlayerPage)));
    await settle(t);
    bool hidden() => t
        .widget<ShowControls>(find.byType(ShowControls, skipOffstage: false))
        .hidden;
    expect(hidden(), isFalse);
    await resize(t, wide);
    expect(find.byType(PlayerPage), findsOneWidget);
    expect(video.opened, 1, reason: 'not opened again');
    await close(t);
  });

  testWidgets('a page under another is at its top once back', (t) async {
    await open(t);
    await resize(t, const Size(964, 702));
    openItem(nav(t).overlay!.context, jf, MediaItem(_film(3)));
    await settle(t);
    nav(t).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerPage(jellyfin: jf, item: MediaItem(_film(3))),
      ),
    );
    await settle(t);
    for (final shape in const [
      Size(422, 642),
      Size(1512, 949),
      Size(461, 702),
      Size(1512, 949),
    ]) {
      await resize(t, shape);
    }
    nav(t).pop();
    await settle(t);
    final page = find.descendant(
      of: find.byType(DetailsPage),
      matching: find.byType(Scrollable),
    );
    expect(t.state<ScrollableState>(page.first).position.pixels, 0);
    await close(t);
  });

  testWidgets('a film saved on the computer: its button, the nav\'s, the '
      'Downloads page, and playing with no server', (t) async {
    await open(t);
    final button = find.bySemanticsLabel(RegExp('^Downloads'));
    expect(button, findsNothing, reason: 'nothing saved yet');
    openItem(nav(t).context, jf, MediaItem(_item('m1').cast()));
    await settle(t);
    await t.tap(find.byType(DownloadButton));
    await settle(t);
    // Real files: slower on a busy computer.
    for (var i = 0; i < 20 && downloads.fileOf('m1') == null; i++) {
      await settle(t);
    }
    expect(downloads.fileOf('m1'), isNotNull);
    nav(t).pop();
    await settle(t);

    await t.tap(button);
    await settle(t);
    expect(find.byType(DownloadsPage), findsOneWidget);
    await resize(t, narrow);
    expect(find.byType(PhoneDownloads), findsOneWidget, reason: 'the phone\'s');
    await resize(t, wide);

    // The server goes: it plays from here.
    await t.runAsync(() => server.close(force: true));
    jf.reachable.value = false;
    await settle(t);
    expect(find.text('Offline'), findsOneWidget);
    await t.tap(find.text('Film 1'));
    await settle(t);
    expect(find.byType(PlayerPage), findsOneWidget);
    expect(video.opened, 1);
    nav(t).pop();
    await settle(t);

    // Right-click deletes it, and the nav's button goes.
    await t.tap(find.text('Film 1'), buttons: kSecondaryButton);
    await settle(t);
    await t.tap(find.textContaining('Delete from this'));
    await settle(t);
    expect(downloads.all, isEmpty);
    nav(t).popUntil((r) => r is! PageRoute || r.isFirst);
    await close(t);
  });

  testWidgets('opened with no server: what\'s saved is one click away', (
    t,
  ) async {
    await open(
      t,
      before: () async {
        downloads.add(jf, [MediaItem(_item('m1').cast())]);
        while (downloads.fileOf('m1') == null) {
          await settle(t);
        }
        await t.runAsync(() => server.close(force: true));
      },
    );
    await t.tap(find.text('Downloads'));
    await settle(t);
    expect(find.byType(DownloadsPage), findsOneWidget);
    expect(find.text('Film 1'), findsOneWidget);
    await close(t);
  });

  testWidgets('an album saved on the computer lists its songs offline', (
    t,
  ) async {
    await open(t);
    downloads.add(jf, [
      for (final n in [2, 1])
        MediaItem({
          'Id': 's$n',
          'Type': 'Audio',
          'Name': 'Song $n',
          'Album': 'Reef',
          'AlbumId': 'a1',
          'IndexNumber': n,
        }),
    ]);
    while (downloads.all.any((d) => !d.done)) {
      await settle(t);
    }
    await t.runAsync(() => server.close(force: true));
    jf.reachable.value = false;
    openDownloads(nav(t).context, jf);
    await settle(t);
    await t.tap(find.text('Reef'));
    await settle(t);
    expect(find.text('Song 1'), findsWidgets);
    expect(
      t.getTopLeft(find.text('Song 1').last).dy,
      lessThan(t.getTopLeft(find.text('Song 2').last).dy),
    );
    await close(t);
  });

  for (final (name, size) in [
    ('wide', const Size(1383, 868)),
    ('split', const Size(900, 700)),
    ('narrow', const Size(420, 800)),
  ]) {
    testWidgets('$name: a show\'s episodes are picked on its page', (t) async {
      await open(t);
      await resize(t, size);
      openItem(nav(t).overlay!.context, jf, MediaItem(_item('t1')));
      await settle(t);
      downloads.add(jf, [MediaItem(_item('m0'))]);
      await settle(t);
      final press = t
          .widget<DownloadButton>(find.byType(DownloadButton))
          .onPressed!;
      Future<void> choose() async {
        press(); // (scrolled out of sight the second time)
        await settle(t);
      }

      await choose();
      expect(find.text('Choose episodes'), findsOneWidget);
      // Back stops the choosing, not the page.
      await nav(t).maybePop();
      await settle(t);
      expect(find.byType(PickMark), findsNothing);
      expect(find.text('Film 1', skipOffstage: false), findsWidgets);
      await choose();
      // Down at the seasons, clear of the Back button.
      final cancel = t.getTopLeft(find.text('Cancel')).dy;
      expect(cancel, inInclusiveRange(60, size.height / 2));
      await t.tap(find.text('Select all'));
      await settle(t);
      final all = t.widgetList(find.byType(PickMark)).length;
      expect(find.text('Download $all episodes'), findsOneWidget);
      await t.tap(find.text('Select none'));
      await settle(t);
      await t.tap(find.byType(PickMark).first);
      await settle(t);
      await t.tap(find.text('Download 1 episode'));
      await settle(t);
      expect(downloads.all, hasLength(2));
      expect(find.byType(PickMark), findsNothing);
      for (final d in downloads.all) {
        downloads.remove(d.item.id);
      }
      nav(t).popUntil((r) => r is! PageRoute || r.isFirst);
      await close(t);
    });
  }

  testWidgets('an open menu is kept: the layout waits for it', (t) async {
    await open(t);
    await resize(t, narrow);
    await t.tap(find.bySemanticsLabel('Menu').first);
    await settle(t);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Downloads'), findsOneWidget);
    await resize(t, wide);
    expect(find.text('Settings'), findsOneWidget);
    expect(phoneWindow, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(phoneWindow, isFalse);
    expect(find.byType(HomePage), findsOneWidget);
    await close(t);
  });

  testWidgets('what\'s typed in Search is kept', (t) async {
    await open(t);
    await t.enterText(find.byType(EditableText), 'film');
    await settle(t);
    expect(find.byType(SearchView), findsOneWidget);
    await resize(t, narrow);
    expect(find.byType(PhoneSearch), findsOneWidget);
    expect(find.text('Film 1'), findsWidgets);
    await resize(t, wide);
    expect(find.byType(PhoneSearch), findsNothing);
    final field = t.widget<EditableText>(find.byType(EditableText));
    expect(field.controller.text, 'film');
    await close(t);
  });

  // Every shape a window can be dragged to, or passes through as it zooms.
  final shapes = [
    for (final h in [640.0, 760.0, 949.0, 1300.0])
      for (final w in [
        375.0,
        480.0,
        599.0,
        600.0,
        660.0,
        760.0,
        825.0,
        860.0,
        960.0,
        1010.0, //
        1023.0, 1024.0, 1100.0, 1001.0, 999.0, 700.0, 407.0, 1016.0,
        1366.0, 400.0,
      ])
        Size(w, h),
  ];
  Future<void> sweep(WidgetTester t) async {
    final problems = <String>[];
    final report = FlutterError.onError;
    late Size now;
    FlutterError.onError = (d) => problems.add('$now ${d.toString()}');
    for (final shape in shapes) {
      t.view.physicalSize = now = shape;
      await t.pump(const Duration(milliseconds: 50));
      await t.pump(const Duration(milliseconds: 300));
    }
    FlutterError.onError = report;
    expect(problems, isEmpty);
  }

  for (final (name, page) in <(String, Widget Function(MusicPlayer))>[
    ('a film', (_) => itemPage(jf, MediaItem(_film(3)))),
    ('a show', (_) => itemPage(jf, MediaItem(_item('t1')))),
    ('a collection', (_) => itemPage(jf, MediaItem(_item('c1')))),
    ('an album', (_) => itemPage(jf, MediaItem(_item('a1')))),
    ('an artist', (_) => itemPage(jf, MediaItem(_item('r1')))),
    ('a book', (_) => itemPage(jf, MediaItem(_item('b1')))),
    (
      'a person',
      (_) => personPage(jf, (
        id: 'p1',
        name: 'Ada Lane',
        role: 'Surveyor',
        imageTag: null,
      ), job: 'Actor'),
    ),
    ('Now Playing', nowPlayingPage),
    ('Settings', (_) => SettingsPage(jellyfin: jf)),
  ]) {
    testWidgets('$name fits a window of any shape', (t) async {
      await open(t);
      final music = HonuServices.of(nav(t).context).music!;
      await t.runAsync(
        () => music.play(jf, [
          for (var i = 1; i < 9; i++) MediaItem(_item('s$i')),
        ], here: true),
      );
      // Home narrow behind it, with the mini player.
      await resize(t, narrow);
      nav(t).push(MaterialPageRoute<void>(builder: (_) => page(music)));
      await settle(t);
      await sweep(t);
      expect(find.byType(ErrorWidget), findsNothing);
      await t.runAsync(music.stop);
      await close(t);
    });
  }

  testWidgets('the sections of Home fit a window of any shape', (t) async {
    await open(t);
    for (final tab in ['Home', 'Movies', 'TV', 'Music', 'Books']) {
      await resize(t, wide);
      await t.tap(find.text(tab).first);
      await settle(t);
      await sweep(t);
    }
    await close(t);
  });

  testWidgets('an album\'s songs run from the pod\'s left end to its right', (
    t,
  ) async {
    await open(t);
    openItem(nav(t).overlay!.context, jf, MediaItem(_item('a1')));
    for (final size in const [
      Size(1512, 949),
      Size(1000, 760),
      Size(850, 700),
    ]) {
      await resize(t, size);
      final pod = t.getRect(
        find.descendant(
          of: find.byType(AlbumPage),
          matching: find.byType(HonuPod),
        ),
      );
      final row = find.byType(TrackRow).first;
      final words = find.descendant(of: row, matching: find.byType(Text));
      expect(
        t.getRect(words.first).left,
        closeTo(pod.left, 1),
        reason: '$size',
      );
      expect(
        t.getRect(words.last).right,
        closeTo(pod.right, 1),
        reason: '$size',
      );
      final page = t.getRect(find.byType(AlbumPage));
      final art = artSide(t.element(find.byType(AlbumPage)));
      final canvas = MediaQuery.sizeOf(t.element(find.byType(AlbumPage)));
      final left = page.left + art * page.width / canvas.width;
      expect(pod.left - left, closeTo(page.right - pod.right, 1));
    }
    await close(t);
  });

  testWidgets('friends stay clear of the nav in any desktop window', (t) async {
    await open(t);
    // The bar at its longest: Downloads, one on its way.
    downloads.add(jf, [MediaItem(_item('s2'))]);
    addTearDown(() => downloads.remove('s2'));
    for (final width in [846.0, 900.0, 990.0, 1100.0]) {
      await resize(t, Size(width, 700));
      final social = Social.current!
        ..available = true
        ..friends = [
          for (var i = 0; i < 8; i++)
            Friend({'Id': 'f$i', 'Name': 'Friend $i', 'Status': 'online'}),
        ];
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      social.notifyListeners();
      await settle(t);
      final more = find.bySemanticsLabel(RegExp(r'more friends online$'));
      expect(more, findsOneWidget, reason: '$width');
      expect(
        t.getRect(more).left,
        greaterThan(t.getRect(find.byType(HonuNavBar)).right),
        reason: '$width',
      );
    }
    await close(t);
  });

  testWidgets('narrow: a song lights up under the mouse', (t) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await open(t);
    await resize(t, narrow);
    openItem(nav(t).overlay!.context, jf, MediaItem(_item('a1')));
    await settle(t);
    final song = find.text('Number s1').first;
    final face = find.descendant(
      of: find.ancestor(of: song, matching: find.byType(PhoneRowFace)).first,
      matching: find.byType(PhoneFace),
    );
    expect(face, findsNothing);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(song));
    await settle(t);
    // As the desktop's rows: a cream face, dark text.
    expect(face, findsOneWidget);
    expect(t.widget<Text>(song).style!.color, HonuColors.dark.focusOn);
    await mouse.moveTo(Offset.zero);
    await settle(t);
    expect(face, findsNothing);
    await mouse.removePointer();
    await close(t);
  });

  testWidgets('a menu opened mid-press leaves the highlights working', (
    t,
  ) async {
    await open(t);
    await resize(t, narrow);
    openItem(nav(t).overlay!.context, jf, MediaItem(_item('a1')));
    await settle(t);
    final song = find.text('Number s1');
    final at = t.getCenter(song);
    // Held until the menu opens under it, which cuts the press short.
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: at);
    await mouse.down(at);
    await t.pump(const Duration(milliseconds: 700));
    await settle(t);
    expect(find.byType(PhoneMenuRow), findsWidgets);
    await mouse.up();
    await mouse.moveTo(const Offset(200, 60));
    await mouse.down(const Offset(200, 60));
    await mouse.up();
    await settle(t);
    expect(find.byType(PhoneMenuRow), findsNothing);
    await mouse.moveTo(at);
    await settle(t);
    final lit = find.byWidgetPredicate((w) => w is PhoneFace && w.lit);
    expect(lit, findsOneWidget, reason: 'the song under the mouse');
    // A key puts the mouse's highlight out; only one thing is ever lit.
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await settle(t);
    expect(lit.evaluate().length, lessThan(2));
    await mouse.moveTo(at + const Offset(2, 0));
    await settle(t);
    expect(lit, findsOneWidget);
    await resize(t, wide);
    final row = find.byType(TrackRow).at(1);
    await mouse.moveTo(t.getCenter(row));
    await settle(t);
    final title = find.descendant(of: row, matching: find.text('Number s1'));
    expect(
      t.widget<Text>(title).style!.color,
      HonuColors.dark.focusOn,
      reason: 'and the desktop\'s, made wide',
    );
    await mouse.removePointer();
    await close(t);
  });

  testWidgets('narrow: a right-click opens the menu, "/" the search', (
    t,
  ) async {
    await open(t);
    await t.tap(find.text('Movies'));
    await settle(t);
    await resize(t, narrow);
    await t.tap(
      find.bySemanticsLabel(RegExp('Film 1')).first,
      buttons: kSecondaryButton,
    );
    await settle(t);
    expect(find.text('Mark as watched'), findsOneWidget);
    expect(find.textContaining('Download to this'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    await t.sendKeyEvent(LogicalKeyboardKey.slash);
    await settle(t);
    expect(find.byType(PhoneSearch), findsOneWidget);
    await close(t);
  });

  testWidgets('Explore opened wide still opens a film narrow', (t) async {
    await open(t);
    await t.tap(find.text('Movies'));
    await settle(t);
    await t.tap(find.text('Explore'));
    await settle(t);
    await resize(t, narrow);
    final wall = t.widget<ExplorePage>(find.byType(ExplorePage));
    wall.onOpen(MediaItem(_film(2)));
    await settle(t);
    expect(t.widget<PhoneDetails>(find.byType(PhoneDetails)).item.id, 'm2');
    await close(t);
  });

  for (final (name, page) in <(String, Widget Function()?)>[
    ('Home', null),
    ('Movies', null),
    ('TV', null),
    ('Music', null),
    ('Books', null),
    ('a film', () => itemPage(jf, MediaItem(_film(3)))),
    ('a show', () => itemPage(jf, MediaItem(_item('t1')))),
    ('an album', () => itemPage(jf, MediaItem(_item('a1')))),
    ('an artist', () => itemPage(jf, MediaItem(_item('r1')))),
    ('a book', () => itemPage(jf, MediaItem(_item('b1')))),
  ]) {
    testWidgets('$name isn\'t asked for again as the layout changes', (
      t,
    ) async {
      await open(t);
      if (page == null) {
        await t.tap(find.text(name).first);
      } else {
        nav(t).push(MaterialPageRoute<void>(builder: (_) => page()));
      }
      await settle(t);
      for (final shape in [narrow, wide, narrow]) {
        _asked.clear();
        await resize(t, shape);
        expect(_asked, isEmpty, reason: '$shape');
      }
      await close(t);
    });
  }

  testWidgets('the music\'s disc sits on the pod in a window of any shape', (
    t,
  ) async {
    await open(t);
    final music = HonuServices.of(nav(t).context).music!;
    await t.runAsync(
      () => music.play(jf, [MediaItem(_item('s1'))], here: true),
    );
    openItem(nav(t).overlay!.context, jf, MediaItem(_film(3)));
    await settle(t);
    for (final shape in const [
      Size(420, 860), Size(599, 900), Size(880, 900), //
      Size(1030, 940), Size(1130, 940), Size(1280, 700), Size(1512, 949),
    ]) {
      await resize(t, shape);
      await settle(t);
      final pod = t.getRect(
        find.descendant(
          of: find.byType(phoneLayout ? PhoneDetails : DetailsPage),
          matching: find.byType(HonuPod),
        ),
      );
      final disc = t.getRect(find.byType(MusicDisc).last);
      // In pod units, from its right end and its top edge.
      final unit = pod.height / 150;
      expect(
        (pod.right - disc.center.dx) / unit,
        closeTo(83, 6),
        reason: '$shape',
      );
      expect(
        (disc.center.dy - pod.top) / unit,
        closeTo(14, 6),
        reason: '$shape',
      );
      expect(pod.bottom, greaterThan(shape.height - 60), reason: '$shape');
    }
    await t.runAsync(music.stop);
    await close(t);
  });

  testWidgets('a typed server and username stay as the window changes', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = narrow;
    addTearDown(t.view.reset);
    addTearDown(() => signInTyped = (server: '', user: ''));
    await t.pumpWidget(
      HonuApp(
        store: ProfileStore(dir, SecureTokenVault(dir)),
        settings: HonuSettings(dir),
        homeBuilder: (_) => const SizedBox(),
      ),
    );
    await settle(t);
    await t.enterText(find.byType(TextField).at(0), 'media.example:8096');
    await t.enterText(find.byType(TextField).at(1), 'ada');
    await resize(t, wide);
    expect(find.text('Pick a server'), findsOneWidget);
    await resize(t, narrow);
    expect(find.text('media.example:8096'), findsOneWidget);
    expect(find.text('ada'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
  });

  testWidgets('a narrow window works from the keyboard', (t) async {
    await open(t);
    await resize(t, narrow);
    final opened = nav(t);
    var reached = false;
    expect(find.byType(PhoneDetails), findsNothing);
    // From the hero's slide.
    Focus.of(
      t.element(
        find
            .descendant(
              of: find.byWidgetPredicate(
                (w) => w is PhoneTap && w.label.contains('suggested, 1 of'),
              ),
              matching: find.byType(HonuImage),
            )
            .first,
      ),
    ).requestFocus();
    await t.pump();
    // Tab past the hero until a film's tile has focus, then
    // Return.
    for (var i = 0; i < 20; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump(const Duration(milliseconds: 200));
      final at = FocusManager.instance.primaryFocus?.context;
      final label = at?.findAncestorWidgetOfExactType<PhoneTap>()?.label ?? '';
      // Never one of the slides off the screen: they go round for ever.
      expect(label, isNot(contains('suggested')));
      if (label.startsWith('Film')) {
        reached = true;
        break;
      }
    }
    expect(reached, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(t);
    expect(find.byType(PhoneDetails), findsOneWidget);
    expect(opened.canPop(), isTrue);
    await close(t);
  });

  testWidgets('a filled field still says its name', (t) async {
    final typed = TextEditingController(text: 'ada');
    addTearDown(typed.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Material(
          child: PhoneField(controller: typed, semanticLabel: 'Username'),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Username'), findsOneWidget);
    expect(
      t.getSemantics(find.byType(EditableText)),
      isSemantics(isTextField: true, label: 'Username', value: 'ada'),
    );
  });

  testWidgets("a sign-in left unfinished isn't in the next person's", (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = narrow;
    addTearDown(t.view.reset);
    addTearDown(() => signInTyped = (server: '', user: ''));
    final store = ProfileStore(dir, SecureTokenVault(dir));
    await t.pumpWidget(
      HonuServices(
        store: store,
        settings: HonuSettings(dir),
        homeBuilder: (_) => const SizedBox(),
        child: MaterialApp(
          theme: honuTheme(),
          home: const PhoneWhosWatchingPage(),
        ),
      ),
    );
    signInTyped = (server: 'other.example', user: 'ada');
    await t.tap(find.text('Add profile'));
    await settle(t);
    expect(find.byType(PhoneField), findsWidgets);
    expect(find.text('ada'), findsNothing);
    expect(find.text('other.example'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
  });

  testWidgets('what\'s chosen on a page is kept as the window changes', (
    t,
  ) async {
    await open(t);
    openItem(nav(t).overlay!.context, jf, MediaItem(_item('t1')));
    await settle(t);
    DetailsSettings page() =>
        t.state(find.byType(phoneLayout ? PhoneDetails : DetailsPage))
            as DetailsSettings;
    page()
      ..picks = {'m1': MediaItem(_item('m1'))}
      ..audioTrack = 2;
    await resize(t, narrow);
    expect(page().picks!.keys, ['m1']);
    expect(page().audioTrack, 2);
    await resize(t, wide);
    expect(page().picks!.keys, ['m1']);
    // Opened again later, it starts afresh.
    nav(t).popUntil((r) => r.isFirst);
    await settle(t);
    openItem(nav(t).overlay!.context, jf, MediaItem(_item('t1')));
    await settle(t);
    expect(page().picks, isNull);
    await close(t);
  });

  testWidgets('the layout waits while someone signs in', (t) async {
    await open(t);
    final page = Object();
    layoutHeldBy.value = page;
    await resize(t, narrow);
    expect(phoneLayout, isFalse);
    releaseLayout(Object()); // not its to let go
    await settle(t);
    expect(phoneLayout, isFalse);
    releaseLayout(page);
    await settle(t);
    expect(phoneLayout, isTrue);
    await close(t);
  });
}
