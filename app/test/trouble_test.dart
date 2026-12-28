// When one thing goes wrong, only that goes wrong: a dropped, slow or odd answer, and lists too long for an address.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/image_store.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';

void main() {
  late HttpServer server;
  late Jellyfin jf;
  final asked = <Uri>[];

  setUp(() async {
    HttpOverrides.global = null;
    asked.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      asked.add(r.uri);
      final path = r.uri.path;
      if (path.contains('drop')) {
        (await r.response.detachSocket(writeHeaders: false)).destroy();
        return;
      }
      if (path.contains('slow')) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      if (path.contains('missing')) {
        r.response.statusCode = 404;
      } else if (path.contains('page')) {
        r.response.write('<html>Sign in to the hotel Wi-Fi</html>');
      } else if (path.contains('half')) {
        r.response
          ..contentLength = 100
          ..write('{"Name": "ha');
        await r.response.flush();
        return; // nothing more, ever
      } else if (r.uri.queryParameters['ids'] case final ids?) {
        r.response.write(
          jsonEncode({
            'Items': [
              for (final id in ids.split(',').reversed) {'Id': id},
            ],
          }),
        );
      } else {
        r.response.write(jsonEncode({'Id': 'x', 'Name': 'Fine'}));
      }
      await r.response.close();
    });
    jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
  });
  tearDown(() async {
    jf.close();
    await server.close(force: true);
  });

  Matcher fails(JellyfinError error) =>
      throwsA(isA<JellyfinException>().having((e) => e.error, 'error', error));

  test('a dropped request leaves the others, and the app, alone', () async {
    final slow = [for (var i = 0; i < 5; i++) jf.item('slow$i')];
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await expectLater(jf.item('drop'), fails(JellyfinError.unreachable));
    expect(
      [for (final i in await Future.wait(slow)) i.name],
      [for (var i = 0; i < 5; i++) 'Fine'],
    );
    expect(jf.reachable.value, isTrue);
    expect((await jf.item('next')).name, 'Fine');
  });

  test('a missing picture leaves the others alone', () async {
    final tmp = await Directory.systemTemp.createTemp('images');
    addTearDown(() => tmp.delete(recursive: true));
    final store = ImageStore(
      cacheFolder: '${tmp.path}/cache',
      keptFolder: '${tmp.path}/kept',
    );
    String url(String id) =>
        '${jf.baseUrl}/Items/$id/Images/Primary?tag=t&maxWidth=300';
    final slow = [for (var i = 0; i < 5; i++) store.bytes(url('slow$i'), {})];
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await expectLater(store.bytes(url('missing'), {}), throwsA(anything));
    await expectLater(store.bytes(url('drop'), {}), throwsA(anything));
    expect((await Future.wait(slow)).every((b) => b.isNotEmpty), isTrue);
    // All five saved, or the folder can't be deleted yet.
    final cache = Directory('${tmp.path}/cache');
    final end = DateTime.now().add(const Duration(seconds: 10));
    bool saved() {
      final files = cache.existsSync()
          ? cache.listSync(recursive: true).whereType<File>().toList()
          : const <File>[];
      return files.length == 5 &&
          !files.any((f) => f.uri.pathSegments.last.startsWith('new'));
    }

    while (!saved()) {
      expect(DateTime.now().isBefore(end), isTrue, reason: 'never saved');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  });

  test("an answer that isn't Jellyfin's is an error pages know", () async {
    await expectLater(jf.item('page'), fails(JellyfinError.other));
  });

  test('half an answer is given up on', () async {
    await expectLater(
      jf.subtitleText('half', 'm', 1),
      throwsA(isA<TimeoutException>()),
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('long lists go a hundred at a time, in order', () async {
    final ids = [for (var i = 0; i < 250; i++) 'i$i'];
    expect([for (final i in await jf.itemsById(ids)) i.id], ids);
    expect(asked, hasLength(3));

    asked.clear();
    await jf.addToPlaylist('p', ids);
    expect([
      for (final u in asked) ...u.queryParameters['ids']!.split(','),
    ], ids);

    // A queue on another device: the song it starts at comes first, the
    // rest is added behind.
    asked.clear();
    await jf.playOnDevice('s', ids, start: 150);
    final sent = [for (final u in asked) u.queryParameters];
    expect([for (final q in sent) q['playCommand']], ['PlayNow', 'PlayLast']);
    final first = sent.first['itemIds']!.split(',');
    expect(first[int.parse(sent.first['startIndex']!)], 'i150');
    expect(sent.last['itemIds']!.split(',').last, 'i249');

    // Play next: the last hundred first, so they end up in order.
    asked.clear();
    await jf.playOnDevice('s', ids, command: 'PlayNext');
    expect(asked.last.queryParameters['itemIds'], startsWith('i0,'));
  });
}
