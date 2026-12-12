import 'dart:io';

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
}
