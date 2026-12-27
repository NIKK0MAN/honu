// A bad server, or someone on the same Wi-Fi, can't use Honu against the
// person holding it.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/downloads.dart';
import 'package:honu/core/files.dart';
import 'package:honu/core/image_store.dart';
import 'package:honu/core/jellyfin/discovery.dart';
import 'package:honu/core/jellyfin/find_server.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/jellyfin/live.dart';
import 'package:honu/core/layout_mode.dart';
import 'package:honu/core/log.dart';
import 'package:honu/core/playback/jams.dart';
import 'package:honu/core/playback/music.dart';
import 'package:honu/core/playback/parties.dart';
import 'package:honu/core/playback/song_copy.dart';
import 'package:honu/core/playback/sync_play.dart';
import 'package:honu/core/playback/trailers.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/features/books/book_files.dart';
import 'package:honu/features/social/social.dart';

/// A server that says it's [id], and keeps what it was sent.
Future<({String url, List<HttpRequest> asked})> _server(String id) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  final asked = <HttpRequest>[];
  server.listen((r) {
    asked.add(r);
    r.response
      ..headers.contentType = ContentType.json
      ..write(
        r.uri.path == '/HonuSocial/Jams'
            ? '[]'
            : jsonEncode({'Id': id, 'ServerName': 'S', 'Version': '12.4.0'}),
      )
      ..close();
  });
  return (url: 'http://127.0.0.1:${server.port}', asked: asked);
}

bool _hasKey(HttpRequest r) =>
    '${r.headers.value('authorization')}'.contains('secret');

void main() {
  setUp(() => HttpOverrides.global = null);

  const outside = ['../../x', '/etc/x', r'..\x', '..', '', 'a/b', 'a\u0000'];

  test('a trailer that is not a web address never reaches yt-dlp', () async {
    for (final url in [
      '--update-to=x/y@z',
      '-U',
      'file:///etc/passwd',
      'https:',
      'javascript:alert(1)',
      '',
    ]) {
      expect(webLink(url), isNull, reason: url);
    }
    expect(await trailerStream('--update-to=x/y@z'), isNull);
    expect(webLink('https://www.youtube.com/watch?v=abc')?.host, isNotEmpty);
  });

  test('a program that is not the one expected is thrown away', () async {
    final server = await _server('s');
    final dir = await Directory.systemTemp.createTemp('honu');
    addTearDown(() => dir.delete(recursive: true));
    final to = File('${dir.path}/yt-dlp');
    final from = Uri.parse('${server.url}/yt-dlp');
    expect(await fetchChecked(from, to, 'a' * 64), isFalse);
    expect(dir.listSync(), isEmpty);
    final right = sha256.convert(
      utf8.encode(
        jsonEncode({'Id': 's', 'ServerName': 'S', 'Version': '12.4.0'}),
      ),
    );
    expect(await fetchChecked(from, to, '$right'), isTrue);
    expect(to.existsSync(), isTrue);
  });

  test("a server's id can't name a file outside Honu's folder", () async {
    final home = await Directory.systemTemp.createTemp('honu');
    final was = bookHome;
    bookHome = home.path;
    addTearDown(() {
      bookHome = was;
      home.deleteSync(recursive: true);
    });
    final saved = Downloads('${home.path}/Downloads');
    final jf = Jellyfin('http://127.0.0.1:1', deviceId: 'd');
    for (final id in outside) {
      expect(() => fileName(id), throwsA(isA<FileSystemException>()));
      expect(() => saved.fileFor(id), throwsA(isA<FileSystemException>()));
      final book = MediaItem({'Id': id, 'Type': 'Book', 'Path': 'a.epub'});
      await expectLater(
        bookFile(jf, book),
        throwsA(isA<FileSystemException>()),
      );
      saved.add(jf, [book]);
    }
    expect(saved.all, isEmpty);
    expect(fileName('0a1B-c_9'), '0a1B-c_9');
  });

  test('another server at the address never gets the key', () async {
    final other = await _server('someone-else');
    final jf = Jellyfin(other.url, deviceId: 'd', token: 'secret', userId: 'u')
      ..serverId = 'mine';
    await expectLater(jf.me(), throwsA(isA<JellyfinException>()));
    expect(other.asked, isNotEmpty);
    expect(other.asked.where(_hasKey), isEmpty);

    // Nor when moving to another of its addresses.
    jf
      ..baseUrl = 'http://127.0.0.1:1'
      ..addresses = [other.url];
    expect(await jf.moveToAnswering(), isFalse);
    expect(other.asked.where(_hasKey), isEmpty);

    // Its own server: asked who it is once, then used.
    final mine = await _server('mine');
    jf.addresses = [mine.url];
    expect(await jf.moveToAnswering(), isTrue);
    await jf.me();
    await jf.me();
    expect(mine.asked.where(_hasKey), hasLength(2));
    expect(mine.asked, hasLength(4)); // moving, making sure, then the two
  });

  test('jams heard on the Wi-Fi: only real ids, and only a few', () async {
    final server = await _server('s');
    final jf = Jellyfin(server.url, deviceId: 'd', token: 'secret');
    final jams = Jams()..attach(jf, MusicPlayer());
    addTearDown(jams.detach);
    List<int> say(String id) =>
        utf8.encode(jsonEncode({'honu': 'jam', 'id': id}));
    int asked() =>
        server.asked.where((r) => r.uri.path.contains('/Jam/')).length;
    await jams.heard(say('../../Users/Me'));
    await jams.heard(say('abc'));
    expect(asked(), 0);
    expect(server.asked.where((r) => r.uri.path == '/Users/Me'), isEmpty);
    for (var i = 0; i < 100; i++) {
      await jams.heard(say(i.toRadixString(16).padLeft(32, '0')));
    }
    expect(asked(), 10);
  });

  test('the log keeps no sign-in keys', () {
    for (final line in [
      'open http://s/Videos/1?ApiKey=secret&x=1',
      'open http://s/Videos/1?api_key=secret',
      'Authorization: MediaBrowser Client="Honu", Token="secret"',
    ]) {
      expect(withoutKeys(line), isNot(contains('secret')));
    }
    expect(withoutKeys('?ApiKey=secret&x=1'), '?ApiKey=…&x=1');
  });

  test('a password going over an open connection gets a warning', () {
    for (final url in [
      'http://jellyfin.example.com:8096',
      'http://203.0.113.7:8096',
      'http://100.128.0.1:8096',
    ]) {
      expect(isExposed(url), isTrue, reason: url);
    }
    for (final url in [
      'https://jellyfin.example.com',
      'http://192.168.1.20:8096',
      'http://10.0.0.2:8096',
      'http://nas.local:8096',
      'http://nas:8096',
      'http://100.64.0.7:8096',
      'http://box.tail1234.ts.net:8096',
      'http://127.0.0.1:8096',
      'http://[fd00::1]:8096',
    ]) {
      expect(isExposed(url), isFalse, reason: url);
    }
  });

  test(
    'a typed address finds a plain server when https is not there',
    () async {
      final server = await _server('s');
      final typed = server.url.replaceFirst('http://', '');
      final found = await findServer(typed, deviceId: 'd');
      expect(found.jf.baseUrl, server.url);
      expect(found.info.id, 's');
      await expectLater(
        findServer('127.0.0.1:1', deviceId: 'd'),
        throwsA(isA<JellyfinException>()),
      );
    },
  );

  test('only this user can read the file of sign-in keys', () async {
    final dir = await Directory.systemTemp.createTemp('honu');
    addTearDown(() => dir.delete(recursive: true));
    final vault = SecureTokenVault(dir);
    await vault.write('p', 'secret');
    expect(await vault.read('p'), 'secret');
    final kept = File('${dir.path}/tokens.json').statSync().modeString();
    expect(kept, 'rw-------');
    expect(dir.statSync().modeString(), 'rwx------');
  }, testOn: 'mac-os || linux');

  test('a damaged profile or downloads file never stops Honu', () async {
    final dir = await Directory.systemTemp.createTemp('honu');
    addTearDown(() => dir.delete(recursive: true));
    File('${dir.path}/profiles.json').writeAsStringSync('{"profiles": [{"se');
    File('${dir.path}/downloads.json').writeAsStringSync('[{"item":');
    expect(ProfileStore(dir, SecureTokenVault(dir)).profiles, isEmpty);
    expect(Downloads(dir.path).all, isEmpty);
    // Written whole, beside the old one: nothing half done is left.
    writeWhole(File('${dir.path}/a.json'), '{"a":1}');
    expect(readJson(File('${dir.path}/a.json')), {'a': 1});
    expect(File('${dir.path}/a.json.new').existsSync(), isFalse);
  });

  Future<Jellyfin> odd(Future<void> Function(HttpRequest) answer) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) => answer(r).catchError((Object _) {}));
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    addTearDown(jf.close);
    return jf;
  }

  test('an answer or picture without end is given up on', () async {
    final jf = await odd((r) async {
      final part = List.filled(1 << 20, 32);
      r.response.bufferOutput = false;
      for (var i = 0; i < 300; i++) {
        r.response.add(part);
        await r.response.flush();
      }
      await r.response.close();
    });
    await expectLater(jf.publicInfo(), throwsA(isA<JellyfinException>()));
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = ImageStore(cacheFolder: dir.path, keptFolder: dir.path);
    await expectLater(
      store.bytes('${jf.baseUrl}/Items/a/Images/Primary?tag=t', const {}),
      throwsA(isA<HttpException>()),
    );
    expect(
      await SongCopy.open(
        Uri.parse('${jf.baseUrl}/a'),
        const {},
        folder: Directory('${dir.path}/songs'),
      ),
      isNull,
    );
  });

  test('what is not an address says so, typed or sent on to', () async {
    for (final typed in [
      'http://a:b',
      'http://[bad',
      '://',
      'http://',
      'ftp://nas',
      'file:///etc/passwd',
    ]) {
      await expectLater(
        findServer(typed, deviceId: 'd'),
        throwsA(isA<JellyfinException>()),
        reason: typed,
      );
    }
    expect(parseDiscoveryReply('{"Address": "http://[bad"}'), isNull);
    final jf = await odd((r) async {
      r.response
        ..statusCode = 302
        ..headers.set('location', 'gopher://x');
      await r.response.close();
    });
    await expectLater(jf.publicInfo(), throwsA(isA<JellyfinException>()));
  });

  test('a live message without end drops the line, which comes back', () async {
    var lines = 0, sent = 0;
    final jf = await odd((r) async {
      if (r.uri.path != '/socket') return r.response.close();
      lines++;
      if (lines > 1) {
        (await WebSocketTransformer.upgrade(r))
            .add('{"MessageType": "Play", "Data": {}}');
        return;
      }
      r.response
        ..statusCode = 101
        ..headers.set('Connection', 'Upgrade')
        ..headers.set('Upgrade', 'websocket');
      final line = await r.response.detachSocket();
      unawaited(line.done.catchError((_) {}));
      line.listen((_) {}, onError: (_) {});
      // Pieces of 1 MB, none of them the last.
      final piece = [
        0,
        127,
        0,
        0,
        0,
        0,
        0,
        16,
        0,
        0,
        ...List.filled(1 << 20, 97),
      ];
      try {
        for (; sent < 100 && lines == 1; sent++) {
          line.add(sent == 0 ? [1, ...piece.skip(1)] : piece);
          await line.flush();
        }
      } on Object {
        // Dropped, as it should be.
      }
    });
    final live = JellyfinLive(jf)..start();
    expect((await live.commands.first).type, 'Play');
    expect(sent, lessThan(60));
    live.close();
  });

  test('a live line that answers too late is dropped', () async {
    final first = Completer<Socket>();
    var lines = 0;
    final jf = await odd((r) async {
      if (r.uri.path != '/socket') return r.response.close();
      if (++lines > 1) {
        final line = await WebSocketTransformer.upgrade(r);
        // Whole messages, together more than one may be.
        for (var i = 0; i < 20; i++) {
          line.add('"${'a' * (1 << 20)}"');
        }
        return line.add('{"MessageType": "Play", "Data": {}}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
      r.response
        ..statusCode = 101
        ..headers.set('Connection', 'Upgrade')
        ..headers.set('Upgrade', 'websocket');
      first.complete(await r.response.detachSocket());
    });
    final was = JellyfinLive.answerWithin;
    JellyfinLive.answerWithin = const Duration(milliseconds: 300);
    addTearDown(() => JellyfinLive.answerWithin = was);
    final live = JellyfinLive(jf)..start();
    expect((await live.commands.first).type, 'Play');
    expect(lines, 2, reason: 'the second line stays');
    final late = await first.future;
    await late.drain<void>().catchError((_) {}); // closed from this side
    live.close();
  });

  test('a picture that says it is enormous is refused', () async {
    final head =
        ByteData(53) // and an empty picture part
          ..setUint32(8, 13)
          ..setUint32(16, 60000)
          ..setUint32(20, 60000);
    final png = head.buffer.asUint8List()
      ..setAll(0, const [137, 80, 78, 71, 13, 10, 26, 10])
      ..setAll(12, ascii.encode('IHDR'))
      ..setAll(24, const [8, 0, 0, 0, 0]);
    head
      ..setUint32(29, getCrc32(png.sublist(12, 29)))
      ..setUint32(33, 8);
    png.setAll(37, ascii.encode('IDAT'));
    head.setUint32(49, getCrc32(png.sublist(37, 49)));
    final jf = await odd((r) async {
      r.response.add(png);
      await r.response.close();
    });
    final dir = await Directory.systemTemp.createTemp('honu');
    addTearDown(() => dir.delete(recursive: true));
    final store = ImageStore(cacheFolder: dir.path, keptFolder: dir.path);
    await expectLater(
      store.bytes('${jf.baseUrl}/Items/a/Images/Primary?tag=t', const {}),
      throwsA(isA<NoSuchPicture>()),
    );
  });

  test('odd messages and answers are left alone', () async {
    final sockets = <WebSocket>[];
    Object? answer;
    final jf = await odd((r) async {
      if (r.uri.path == '/socket') {
        return sockets.add(await WebSocketTransformer.upgrade(r));
      }
      r.response.write(jsonEncode(answer));
      await r.response.close();
    });
    answer = const {};
    final wild = <Object>[], kinds = <String>[];
    await runZonedGuarded(() async {
      final live = JellyfinLive(jf)..start();
      final sync = SyncPlay(jf, live.commands);
      live.commands.listen((c) => kinds.add(c.type));
      while (sockets.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      for (final m in [
        '{"MessageType": 5}',
        '[1]',
        '{"MessageType": "ForceKeepAlive", "Data": 1e400}',
        '{"MessageType": "SyncPlayCommand", "Data": {"Command": "Pause"}}',
        '{"MessageType": "SyncPlayGroupUpdate", "Data": '
            '{"Type": "PlayQueue", "Data": {"Playlist": [{}]}}}',
        '{"MessageType": "Play", "Data": {}}',
      ]) {
        sockets.first.add(m);
      }
      while (!kinds.contains('Play')) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      live.close();
      await sync.close();
      for (answer in [
        [
          {'Id': 5},
        ],
        {'a': 1},
        [
          {'Id': 'j', 'Host': null},
        ],
      ]) {
        jams.attach(jf, MusicPlayer());
        parties.attach(jf, const Stream.empty());
        await jams.lookNow();
        await parties.lookNow();
        expect(jams.available || parties.available, isFalse);
        jams.detach();
        parties.detach();
      }
    }, (e, _) => wild.add(e));
    expect(wild, isEmpty);
  });

  test('an odd answer never signs in halfway or stalls sign-in', () async {
    Object? answer;
    final jf = await odd((r) async {
      r.response.write(jsonEncode(answer));
      await r.response.close();
    });
    for (answer in [
      const [],
      null,
      'x',
      const {'Id': 5, 'AccessToken': 5, 'Secret': 5},
    ]) {
      jf.token = null;
      for (final ask in [
        () => findServer(jf.baseUrl, deviceId: 'd'),
        () => jf.signIn('a', 'b'),
        jf.startQuickConnect,
      ]) {
        await expectLater(ask(), throwsA(isA<JellyfinException>()));
      }
      expect(await jf.quickConnectApproved('s'), isFalse);
      expect(jf.token, isNull);
      final social = Social(jf);
      await social.refresh();
      expect(social.available, answer is Map);
    }
  });

  test('a description made to fill the memory', () {
    final open = [for (var i = 0; i < 1000; i++) '<b a=$i>'].join();
    final t = Stopwatch()..start();
    final film = MediaItem({'Id': 'a', 'Overview': '$open${'<p>x' * 9000}'});
    expect(film.overview, startsWith('x'));
    expect(t.elapsedMilliseconds, lessThan(1000));
    expect(
      MediaItem({'Id': 'a', 'Overview': 'A <b>bold</b> <a href="x">one</a>'})
          .overview,
      'A bold one',
    );
  });

  test('numbers no film has', () {
    expect(fromTicks(jsonDecode('1e400')), Duration.zero);
    expect(fromTicks('soon'), Duration.zero);
    expect(fromTicks(25000000), const Duration(milliseconds: 2500));
    final tiles = {
      'Width': 320,
      'Height': 180,
      'TileWidth': 10,
      'TileHeight': 10,
      'ThumbnailCount': 5,
      'Interval': 10000,
    };
    MediaItem film(Map t) => MediaItem({
      'Id': 'a',
      'Trickplay': {
        'a': {'320': t},
      },
    });
    expect(film(tiles).trickplay(), isNotNull);
    for (final k in tiles.keys) {
      expect(film({...tiles, k: 0}).trickplay(), isNull, reason: k);
    }
  });

  test('a page asked for before a change is not kept after it', () async {
    layoutFollowsWindow = true;
    desktopLayout = true;
    addTearDown(
      () => desktopLayout = layoutFollowsWindow = phoneLayout = phoneWindow =
          false,
    );
    final slow = Completer<void>();
    Future<void>? hold;
    var gets = 0;
    final jf = await odd((r) async {
      if (r.method == 'GET' && gets++ == 0) await slow.future;
      if (r.method == 'POST') await hold;
      r.response.write('{"Id": "a", "Name": "${gets == 1 ? 'old' : 'new'}"}');
      await r.response.close();
    });
    final before = jf.item('a');
    while (gets == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await jf.saveReview('a', 4, null);
    slow.complete();
    expect((await before).name, 'old');
    expect(fitWindow(400), isTrue); // narrow now: pages built anew
    expect((await jf.item('a')).name, 'new');
    // Nor shown again while the next change is on its way.
    final asked = gets, saving = Completer<void>();
    hold = saving.future;
    final change = jf.saveReview('a', 5, null);
    await jf.item('a');
    expect(gets, asked + 1);
    saving.complete();
    await change;
  });
}
