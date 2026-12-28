import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/downloads.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';

void main() {
  test('saves a file, lists it after a restart, and deletes it', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) {
      r.response
        ..headers.contentLength = 5
        ..add('hello'.codeUnits);
      r.response.close();
    });
    final dir = await Directory.systemTemp.createTemp('honu-downloads');
    addTearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
    );
    final item = MediaItem({'Id': 'film1', 'Type': 'Movie', 'Name': 'Red'});

    final store = Downloads(dir.path);
    store.add(jf, [item]);
    while (store.fileOf('film1') == null) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(store.fileOf('film1')!.readAsStringSync(), 'hello');
    expect(store.usedBytes, 5);

    // A fresh store (the app opened again) reads the list back.
    final again = Downloads(dir.path);
    expect(again.all.single.item.name, 'Red');
    expect(again.fileOf('film1'), isNotNull);

    again.remove('film1');
    expect(again.all, isEmpty);
    expect(File('${dir.path}/film1').existsSync(), isFalse);
  });
  test('a computer\'s own Downloads folder is left alone', () {
    expect(Downloads().dir.path, endsWith('.local/share/honu/downloads'));
  });
  test('a film too big for the disk isn\'t started', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) {
      r.response
        ..headers.contentLength = 5
        ..add('hello'.codeUnits);
      r.response.close().ignore();
    });
    final dir = await Directory.systemTemp.createTemp('honu-downloads');
    addTearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
    final store = Downloads(dir.path);
    if (!Platform.isWindows) {
      expect(await store.freeSpace(dir), greaterThan(0));
    }
    store.freeSpace = (_) async => 1 << 20; // under what's kept free
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
    );
    store.add(jf, [
      MediaItem({'Id': 'film1', 'Type': 'Movie', 'Name': 'Red'}),
    ]);
    while (store.all.single.problem == null) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(store.all.single.problem, 'Not enough space');
    expect(dir.listSync().whereType<File>().map((f) => f.path), [
      endsWith('downloads.json'),
    ]);
  });
  test('a server error is never saved as the film', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var asked = false;
    server.listen((r) {
      asked = true;
      r.response
        ..statusCode = 500
        ..write('Oops')
        ..close();
    });
    final dir = await Directory.systemTemp.createTemp('honu-downloads');
    addTearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
    );
    final store = Downloads(dir.path);
    final settled = Completer<void>();
    store.addListener(() {
      if (asked && !settled.isCompleted) settled.complete();
    });
    store.add(jf, [
      MediaItem({'Id': 'film1', 'Type': 'Movie', 'Name': 'Red'}),
    ]);
    await settled.future.timeout(const Duration(seconds: 5));
    expect(store.fileOf('film1'), isNull);
    expect(store.all.single.problem, 'Didn’t finish');
    expect(File('${dir.path}/film1').existsSync(), isFalse);
  });
  test('a download cut off leaves nothing on the disk', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var asked = 0;
    server.listen((r) async {
      asked++;
      r.response.headers.contentLength = 1000;
      final line = await r.response.detachSocket();
      line.add(List.filled(500, 1));
      await line.flush();
      line.destroy();
    });
    final dir = await Directory.systemTemp.createTemp('honu-downloads');
    addTearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
    );
    final store = Downloads(dir.path);
    final film = MediaItem({'Id': 'film1', 'Type': 'Movie', 'Name': 'Red'});
    final gone = Completer<void>();
    store.addListener(() {
      if (asked > 0 && !gone.isCompleted) gone.complete();
    });
    store.add(jf, [film]);
    await gone.future;
    expect(File('${dir.path}/film1.part').existsSync(), isFalse);
    expect(store.fileOf('film1'), isNull);
    await expectLater(
      jf.downloadTo('film1', File('${dir.path}/book')),
      throwsA(anything),
    );
    expect(File('${dir.path}/book.part').existsSync(), isFalse);
  });

  test('iPhone: one too big for the phone says so', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    const ios = MethodChannel('honu/download');
    Object? size;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ios, (call) async {
          if (call.method != 'start') return null;
          size = (call.arguments as Map)['size'];
          return 'noRoom';
        });
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) {
      r.response
        ..write('{"Id":"s","ServerName":"S","Version":"12"}')
        ..close();
    });
    final dir = await Directory.systemTemp.createTemp('honu-downloads');
    addTearDown(() => dir.delete(recursive: true));
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
    );
    final all = Downloads(dir.path, ios)
      ..add(jf, [
        MediaItem({
          'Id': 'film1',
          'Type': 'Movie',
          'Name': 'Red',
          'MediaSources': [
            {'Size': 90000000000},
          ],
        }),
      ]);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(size, 90000000000);
    expect(all.of('film1')?.problem, 'Not enough space');
  });

  test('iPhone: one asked for before Honu closed can be cancelled', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null; // which stops the other tests' servers
    const ios = MethodChannel('honu/download');
    final asked = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ios, (call) async {
          asked.add('${call.method} ${(call.arguments as Map)['id']}');
          return null;
        });
    final dir = await Directory.systemTemp.createTemp('honu-downloads');
    addTearDown(() => dir.delete(recursive: true));
    final jf = Jellyfin('http://127.0.0.1:1', deviceId: 'd', token: 't');
    final film = MediaItem({'Id': 'film1', 'Type': 'Movie', 'Name': 'Red'});
    Downloads(dir.path, ios).add(jf, [film]);
    await Future<void>.delayed(Duration.zero);
    Downloads(dir.path, ios).remove('film1'); // Honu opened again
    await Future<void>.delayed(Duration.zero);
    expect(asked, ['start film1', 'cancel film1']);
  });

  test('a song keeps its lyrics, read back offline', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) {
      final body = r.uri.path.endsWith('/Lyrics')
          ? jsonEncode({
              'Lyrics': [
                {'Start': 12000000, 'Text': 'Hello '},
                {'Text': 'again'},
              ],
            })
          : 'song';
      r.response
        ..headers.contentType = r.uri.path.endsWith('/Lyrics')
            ? ContentType.json
            : ContentType.binary
        ..write(body);
      r.response.close();
    });
    final dir = await Directory.systemTemp.createTemp('honu-lyrics');
    addTearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
    );
    final song = MediaItem({'Id': 's1', 'Type': 'Audio', 'Name': 'Wait'});

    final store = Downloads(dir.path)..add(jf, [song]);
    final saved = File('${dir.path}/s1.lyrics.json');
    while (store.fileOf('s1') == null || !saved.existsSync()) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await server.close(force: true);

    // No server now: the saved ones.
    final offline = Jellyfin('http://127.0.0.1:1', deviceId: 'd', token: 't');
    final lines = await Downloads(dir.path).lyrics(offline, 's1');
    expect(lines.map((l) => (l.at, l.text)), [
      (const Duration(milliseconds: 1200), 'Hello'),
      (null, 'again'),
    ]);

    store.remove('s1');
    expect(saved.existsSync(), isFalse);
  });

  test('offline, a page gets its last answer kept on the phone', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) {
      r.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'Name': 'Kept'}));
      r.response.close();
    });
    final dir = await Directory.systemTemp.createTemp('honu-pages');
    addTearDown(() => dir.delete(recursive: true));
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    )..pageCache = dir;

    expect((await jf.item('a')).name, 'Kept');
    await server.close(force: true);

    // No server now: the same page from the phone, and it says offline.
    // (One dropped connection may be just that one; the next request knows.)
    expect((await jf.item('a')).name, 'Kept');
    expect((await jf.item('a')).name, 'Kept');
    expect(jf.reachable.value, isFalse);
    // A page never seen fails as before.
    await expectLater(jf.item('b'), throwsA(isA<JellyfinException>()));
    // Opened again at the server's other address (offline, the first
    // listed): the same account's pages.
    final away = Jellyfin(
      'http://127.0.0.1:1',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    )..pageCache = dir;
    expect((await away.item('a')).name, 'Kept');
  });

  test('an album or artist counts as downloaded through its songs', () {
    final dir = Directory.systemTemp.createTempSync('honu-has');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/downloads.json').writeAsStringSync(
      jsonEncode([
        {
          'item': {
            'Id': 's1',
            'Type': 'Audio',
            'AlbumId': 'al1',
            'AlbumArtists': [
              {'Id': 'ar1', 'Name': 'A'},
            ],
          },
          'bytes': 4,
          'done': true,
        },
      ]),
    );
    File('${dir.path}/s1').writeAsStringSync('song');
    final store = Downloads(dir.path);
    MediaItem item(String id) => MediaItem({'Id': id});
    expect(store.has(item('s1')), isTrue);
    expect(store.has(item('al1')), isTrue);
    expect(store.has(item('ar1')), isTrue);
    expect(store.has(item('al2')), isFalse);
  });

  test('a library page lists what is saved: series, albums, playlists', () {
    final dir = Directory.systemTemp.createTempSync('honu-shelf');
    addTearDown(() => dir.deleteSync(recursive: true));
    Map<String, Object> saved(Map<String, Object?> item) => {
      'item': item,
      'bytes': 4,
      'done': true,
    };
    File('${dir.path}/downloads.json').writeAsStringSync(
      jsonEncode([
        saved({'Id': 'm1', 'Type': 'Movie', 'Name': 'Low Tide'}),
        saved({
          'Id': 'e1',
          'Type': 'Episode',
          'SeriesId': 'tv1',
          'SeriesName': 'The Harbour',
          'SeriesPrimaryImageTag': 'tag',
        }),
        saved({
          'Id': 'e2',
          'Type': 'Episode',
          'SeriesId': 'tv1',
          'SeriesName': 'The Harbour',
          'SeriesPrimaryImageTag': 'tag',
        }),
        saved({
          'Id': 's1',
          'Type': 'Audio',
          'AlbumId': 'al1',
          'Album': 'Night Swim',
          'AlbumPrimaryImageTag': 'cover',
        }),
        saved({'Id': 'b1', 'Type': 'Book', 'Name': 'Kiln'}),
      ]),
    );
    final store = Downloads(dir.path);
    List<String> ids(String? type) => [
      for (final s in store.shelf(type)) s.item.id,
    ];
    expect(ids('movies'), ['m1']);
    expect(ids('books'), ['b1']);
    expect(ids('tvshows'), ['tv1']);
    final series = store.shelf('tvshows').single;
    expect(series.saved.length, 2);
    expect(series.item.title, 'The Harbour');
    expect(series.item.poster, ('tv1', 'Primary', 'tag'));
    final album = store.shelf('music').single.item;
    expect(
      (album.id, album.name, album.poster),
      ('al1', 'Night Swim', ('al1', 'Primary', 'cover')),
    );

    // Downloaded from a playlist's page: the playlist shows as saved.
    final jf = Jellyfin('http://127.0.0.1:1', deviceId: 'd', token: 't');
    final playlist = MediaItem({
      'Id': 'p1',
      'Type': 'Playlist',
      'Name': 'Road',
    });
    store.add(jf, [
      MediaItem({'Id': 's1', 'Type': 'Audio'}),
    ], from: playlist);
    expect(ids('music'), ['al1', 'p1']);
    expect(store.has(playlist), isTrue);
    expect(Downloads(dir.path).has(playlist), isTrue); // kept in the list
  });

  test('not answering, the client moves to an address that does', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) {
      r.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'Id': 's',
            'ServerName': 'Home',
            'Version': '12.0.0',
            'Items': <Object>[],
          }),
        )
        ..close();
    });
    final live = 'http://127.0.0.1:${server.port}';
    final jf = Jellyfin('http://127.0.0.1:1', deviceId: 'd', token: 't')
      ..addresses = ['http://127.0.0.1:1', live];
    jf.reachable.value = false;
    expect(await jf.moveToAnswering(), isTrue);
    expect(jf.baseUrl, live);
    expect(jf.reachable.value, isTrue);
    // Nowhere else to go.
    jf.addresses = [live];
    expect(await jf.moveToAnswering(), isFalse);

    // Opened offline, then the network's back: a page asking again gets
    // through by itself, at the address that answers.
    final again = Jellyfin('http://127.0.0.1:1', deviceId: 'd', token: 't')
      ..serverId = 's'
      ..addresses = ['http://127.0.0.1:1'];
    await expectLater(again.libraries(), throwsA(isA<JellyfinException>()));
    expect(again.reachable.value, isFalse);
    again.addresses = ['http://127.0.0.1:1', live];
    await again.libraries();
    expect(again.baseUrl, live);
    expect(again.reachable.value, isTrue);
  });

  test('deleting several tells the pages once', () async {
    final dir = await Directory.systemTemp.createTemp('honu-downloads');
    addTearDown(() => dir.delete(recursive: true));
    // Nobody answers there: they stay on their way.
    final jf = Jellyfin('http://127.0.0.1:1', deviceId: 'd', token: 't');
    final store = Downloads(dir.path)
      ..add(jf, [
        for (var i = 0; i < 5; i++)
          MediaItem({'Id': 's$i', 'Type': 'Audio', 'Name': '$i'}),
      ]);
    var told = 0;
    store.addListener(() => told++);
    store.removeAll(['s0', 's1', 's2', 's3']);
    expect(told, 1);
    expect(store.all.single.item.id, 's4');
    expect(Downloads(dir.path).all.single.item.id, 's4');
    store.remove('s4');
  });
}
