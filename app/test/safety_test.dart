// A bad server, or someone on the same Wi-Fi, can't use Honu against the
// person holding it.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/downloads.dart';
import 'package:honu/core/files.dart';
import 'package:honu/core/jellyfin/find_server.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/log.dart';
import 'package:honu/core/playback/jams.dart';
import 'package:honu/core/playback/music.dart';
import 'package:honu/core/playback/trailers.dart';
import 'package:honu/core/session/profiles.dart';
import 'package:honu/features/books/book_files.dart';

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
}
