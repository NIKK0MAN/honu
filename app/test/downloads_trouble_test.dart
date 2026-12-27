// Downloads when things go wrong: the wrong answer, the wrong server, a
// damaged list, two Honus at once.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/downloads.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/downloads/download_parts.dart';

late Directory dir;
final asked = <HttpRequest>[];

/// Files asked for (a song asks for its lyrics too).
int get files => asked.where((r) => r.uri.path.endsWith('/Download')).length;

MediaItem song(int n) =>
    MediaItem({'Id': 's$n', 'Type': 'Audio', 'Name': 'Song $n'});

Future<Jellyfin> serve(void Function(HttpRequest) answer) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen((r) {
    asked.add(r);
    answer(r);
  });
  return Jellyfin(
    'http://127.0.0.1:${server.port}',
    deviceId: 'd',
    token: 'key',
  );
}

void hello(HttpRequest r) {
  r.response.write('hello');
  r.response.close().ignore();
}

Future<void> until(bool Function() ok) async {
  for (var i = 0; !ok(); i++) {
    if (i > 500) fail('nothing after 5 s');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// Runs [body], noting the long waits it starts instead of waiting them.
Future<List<int>> waits(Future<void> Function() body) async {
  final out = <int>[];
  await runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, time, f) {
        // (Not a reply's own limit, 30 s too.)
        if (time.inSeconds >= 30 &&
            !'${StackTrace.current}'.contains('timeout')) {
          out.add(time.inSeconds);
        }
        return parent.createTimer(zone, time, f);
      },
    ),
  );
  return out;
}

void main() {
  setUp(() async {
    asked.clear();
    dir = await Directory.systemTemp.createTemp('honu-downloads');
    addTearDown(() => dir.delete(recursive: true));
  });

  test('stopping an album keeps the songs already here', () async {
    downloads = Downloads(dir.path);
    final jf = await serve((r) {
      if (r.uri.path.contains('s1')) hello(r); // the second never comes
    });
    final album = [song(1), song(2)];
    downloads.add(jf, album);
    await until(() => downloads.of('s1')!.done && files > 1);
    final stop = downloadChoice(jf, album);
    expect(stop.label, 'Stop downloading');
    stop.act();
    expect(downloads.all.single.item.id, 's1');
    expect(downloads.fileOf('s1'), isNotNull);
  });

  test('a sign-in page or an empty reply is never the film', () async {
    final answers = <void Function(HttpResponse)>[
      (r) => r
        ..headers.contentType = ContentType.html
        ..write('<html>Welcome to the hotel</html>'),
      (r) => r.statusCode = 204,
      (r) => r.headers.contentLength = 0,
    ];
    for (final (i, answer) in answers.indexed) {
      final jf = await serve((r) {
        answer(r.response);
        r.response.close().ignore();
      });
      final store = Downloads(dir.path)..add(jf, [song(i)]);
      await until(() => store.of('s$i')!.problem != null);
      expect(store.of('s$i')!.done, isFalse);
      expect(File('${dir.path}/s$i').existsSync(), isFalse);
      store.remove('s$i');
    }
  });

  test('the key isn\'t sent to a machine that isn\'t the server', () async {
    final jf = await serve((r) {
      r.response.write(jsonEncode({'Id': 'another', 'ServerName': 'Cafe'}));
      r.response.close().ignore();
    });
    jf.serverId = 'home';
    final store = Downloads(dir.path)..add(jf, [song(1)]);
    await until(() => store.of('s1')!.problem != null);
    expect(asked, isNotEmpty);
    expect(
      [for (final r in asked) '${r.headers}${r.uri}'].join(),
      isNot(contains('key')),
    );
  });

  test('an album that fails waits once, then longer', () async {
    final jf = await serve((r) {
      r.response.statusCode = 500;
      r.response.close().ignore();
    });
    late Downloads store;
    final long = await waits(() async {
      store = Downloads(dir.path)
        ..add(jf, [for (var i = 0; i < 4; i++) song(i)]);
      await until(() => store.all.every((d) => d.problem != null));
      store.resume(jf);
      await until(
        () => files == 8 && store.all.every((d) => d.problem != null),
      );
    });
    expect(long, [30, 60]);
    store.stop(jf);
  });

  test('stopping one leaves another\'s retry; signing out ends it', () async {
    final jf = await serve((r) {
      if (!r.uri.path.contains('s1')) return; // hangs
      r.response.statusCode = 500;
      r.response.close().ignore();
    });
    late Downloads store;
    expect(
      await waits(() async {
        store = Downloads(dir.path)..add(jf, [song(1), song(2)]);
        await until(() => files == 2);
        store.remove('s2');
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }),
      [30],
    );
    expect(
      await waits(() async {
        store.add(jf, [song(3)]);
        await until(() => files == 3);
        store.stop(jf);
        await until(() => store.of('s3')!.problem != null);
      }),
      isEmpty,
    );
  });

  test('refused: says so, and isn\'t asked again by itself', () async {
    final jf = await serve((r) {
      r.response.statusCode = 403;
      r.response.close().ignore();
    });
    late Downloads store;
    expect(
      await waits(() async {
        store = Downloads(dir.path)..add(jf, [song(1)]);
        await until(() => store.of('s1')!.problem != null);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }),
      isEmpty,
    );
    expect(store.of('s1')!.problem, 'Your server doesn’t allow it');
  });

  test('one server isn\'t asked for another\'s', () async {
    final jf = await serve(hello);
    File('${dir.path}/downloads.json').writeAsStringSync(
      jsonEncode([
        {'item': song(1).raw, 'server': 'old'},
        {'item': song(2).raw, 'server': 'new'},
      ]),
    );
    jf.serverId = 'new';
    final asking = await serve((r) {
      r.response.write(
        r.uri.path.contains('Public')
            ? jsonEncode({'Id': 'new', 'ServerName': 'N', 'Version': '12.0.0'})
            : 'hello',
      );
      r.response.close().ignore();
    });
    asking.serverId = 'new';
    final store = Downloads(dir.path)..resume(asking);
    await until(() => store.of('s2')!.done);
    expect(asked.any((r) => r.uri.path.contains('s1')), isFalse);
  });

  test(
    'each person sees their own; a file two saved goes with the last',
    () async {
      final jf = await serve(hello);
      Jellyfin by(String id) =>
          Jellyfin(jf.baseUrl, deviceId: 'd', token: id, userId: id);
      MediaItem seen(int n, int at) => MediaItem({
        ...song(n).raw,
        'UserData': {'PlaybackPositionTicks': at},
      });
      int at(Downloads s) =>
          (s.of('s2')!.item.raw['UserData'] as Map)['PlaybackPositionTicks']
              as int;
      var store = Downloads(dir.path)..signedIn('ann');
      store.add(by('ann'), [song(1), seen(2, 7)]);
      await until(
        () => store.all.length == 2 && store.all.every((d) => d.done),
      );

      store.signedIn('ben');
      expect(store.all, isEmpty);
      expect(store.usedBytes, 0);
      expect(store.fileOf('s1'), isNull);
      expect(store.shelf('music'), isEmpty);
      store.remove('s1'); // not theirs to delete
      final before = files;
      store.add(by('ben'), [seen(2, 9)]);
      expect(store.fileOf('s2'), isNotNull); // here at once
      expect(files, before);
      expect(at(store), 9);

      // Honu opened again: the same.
      store = Downloads(dir.path)..signedIn('ann');
      expect(store.all.length, 2);
      expect(at(store), 7);
      store.remove('s2');
      expect(store.of('s2'), isNull);
      store.signedIn('ben');
      expect(store.fileOf('s2'), isNotNull);
      store.forget(); // Ben's profile leaves
      expect(File('${dir.path}/s2').existsSync(), isFalse);
      store.signedIn('ann');
      expect(store.all.single.item.id, 's1');
    },
  );

  test('a saved album is called what the library calls it', () async {
    final jf = await serve(hello);
    final store = Downloads(dir.path)
      ..add(jf, [
        MediaItem({...song(1).raw, 'AlbumId': 'al', 'Album': 'Tag'}),
      ], from: MediaItem({'Id': 'al', 'Type': 'MusicAlbum', 'Name': 'Album'}));
    await until(() => store.of('s1')!.done);
    expect(Downloads(dir.path).shelf('music').single.item.name, 'Album');
  });

  test('one person\'s unfinished ones aren\'t fetched as another', () async {
    final jf = await serve(hello)
      ..userId = 'ben';
    File('${dir.path}/downloads.json').writeAsStringSync(
      jsonEncode([
        {'item': song(1).raw, 'user': 'ann'},
        {'item': song(2).raw, 'user': 'ben'},
      ]),
    );
    final store = Downloads(dir.path)
      ..signedIn('ben')
      ..resume(jf);
    await until(() => store.of('s2')!.done);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(files, 1);
    // Ben wants Ann's unfinished one too: now it's fetched, for both.
    store.add(jf, [song(1)]);
    await until(() => store.of('s1')!.done);
    store.signedIn('ann');
    expect(store.fileOf('s1'), isNotNull);
  });

  test('those saved before: everyone\'s, or the only profile\'s', () {
    File('${dir.path}/downloads.json').writeAsStringSync(
      jsonEncode([
        {'item': song(1).raw, 'done': true, 'bytes': 5},
      ]),
    );
    final store = Downloads(dir.path)..signedIn('ann');
    expect(store.all, hasLength(1));
    store.signedIn('ben');
    expect(store.all, hasLength(1));
    Downloads(dir.path).signedIn('ann', only: true);
    final later = Downloads(dir.path)..signedIn('ben');
    expect(later.all, isEmpty);
    later.signedIn('ann');
    expect(later.all, hasLength(1));
  });

  test('a damaged entry costs only itself, and the list is kept', () {
    final list = File('${dir.path}/downloads.json')
      ..writeAsStringSync(
        jsonEncode([
          'nonsense',
          {'item': song(1).raw, 'done': true, 'bytes': 5},
        ]),
      );
    final before = list.readAsStringSync();
    final store = Downloads(dir.path);
    expect(store.all.single.item.id, 's1');
    expect(
      File('${dir.path}/downloads.damaged.json').readAsStringSync(),
      before,
    );
    // Its file was deleted by hand: it isn't played from here.
    expect(store.fileOf('s1'), isNull);
  });

  test('a second Honu changes nothing until the first closes', () async {
    final list = File('${dir.path}/downloads.json')
      ..writeAsStringSync(
        jsonEncode([
          {'item': song(1).raw, 'done': true, 'bytes': 5},
        ]),
      );
    File('${dir.path}/s1').writeAsStringSync('hello');
    final before = list.readAsStringSync();
    final first = await Process.start('python3', [
      '-I',
      '-c',
      'import fcntl,sys\nf=open(sys.argv[1],"w")\nfcntl.lockf(f,fcntl.LOCK_EX)\n'
          'print("held",flush=True)\nsys.stdin.read()',
      '${dir.path}/lock',
    ]);
    addTearDown(first.kill);
    await first.stdout.first;

    final jf = await serve(hello);
    final second = Downloads(dir.path)..alone = false;
    second
      ..remove('s1')
      ..add(jf, [song(2)]);
    expect(second.of('s2')!.problem, 'Honu is open twice');
    expect(second.fileOf('s1'), isNotNull);
    expect(list.readAsStringSync(), before);
    expect(asked, isEmpty);

    await first.stdin.close();
    await first.exitCode;
    second.resume(jf);
    await until(() => second.of('s2')!.done);
    expect(second.of('s1')!.done, isTrue);
  }, skip: Platform.isWindows ? 'needs python3' : false);
}
