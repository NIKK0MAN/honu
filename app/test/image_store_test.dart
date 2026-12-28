import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/image_store.dart';

void main() {
  late HttpServer server;
  late Directory tmp;
  late ImageStore store;
  var served = 0, status = 200;

  setUp(() async {
    served = 0;
    status = 200;
    tmp = await Directory.systemTemp.createTemp('images');
    store = ImageStore(
      cacheFolder: '${tmp.path}/cache',
      keptFolder: '${tmp.path}/kept',
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) {
      served++;
      expect(r.headers.value('authorization'), isNull, reason: 'no key');
      r.response
        ..statusCode = status
        ..add([1, 2, 3, r.uri.queryParameters['maxWidth']!.length])
        ..close();
    });
  });
  tearDown(() async {
    await Future<void>.delayed(const Duration(milliseconds: 50)); // written
    await server.close(force: true);
    await tmp.delete(recursive: true);
  });

  String url(int width, {String id = 'a'}) =>
      'http://127.0.0.1:${server.port}/Items/$id/Images/Primary'
      '?tag=t&maxWidth=$width&quality=90';

  test(
    'cached once, then read from disk; offline any size stands in',
    () async {
      expect(await store.bytes(url(300), {'Authorization': 'k'}), [1, 2, 3, 3]);
      await Future<void>.delayed(const Duration(milliseconds: 50)); // written
      expect(await store.bytes(url(300), {}), [1, 2, 3, 3]);
      expect(served, 1);
      expect(store.cacheBytes, 4);
      // The same picture at the server's other address: from disk.
      final away = url(300).replaceFirst('127.0.0.1', 'localhost');
      expect(await store.bytes(away, {}), [1, 2, 3, 3]);
      expect(served, 1);
      final big = url(1200);
      await server.close(force: true);
      expect(await store.bytes(big, {}), [1, 2, 3, 3]);
      store.clear();
      expect(store.cacheBytes, 0);
      expect(store.bytes(big, {}), throwsA(anything));
    },
  );

  test('a server that is down keeps the pictures; 404 means none', () async {
    await store.bytes(url(300), {});
    await Future<void>.delayed(const Duration(milliseconds: 50)); // written
    status = 503;
    expect(await store.bytes(url(1200), {}), [1, 2, 3, 3]);
    status = 404;
    await expectLater(
      store.bytes(url(1200), {}),
      throwsA(isA<NoSuchPicture>()),
    );
  });

  test('a bigger size already here does for a smaller one', () async {
    await store.bytes(url(900), {});
    await Future<void>.delayed(const Duration(milliseconds: 50)); // written
    expect(await store.bytes(url(300), {}), [1, 2, 3, 3]);
    expect(served, 1);
    await store.bytes(url(100), {}); // nine times: too big to be worth it
    await store.bytes(url(300, id: 'b'), {});
    expect(served, 3);
  });

  test('kept art serves offline and goes when forgotten', () async {
    final small = url(300);
    await store.keep(url(1200), {});
    await server.close(force: true);
    expect(await store.bytes(small, {}), [1, 2, 3, 4]);
    store.forget(['/Items/a/Images/Primary?tag=t']);
    expect(store.bytes(small, {}), throwsA(anything));
  });

  test('a computer or the TV box keeps 2 GB, beside the log', () {
    // These tests run on a computer.
    expect(ImageStore.limit, 2000 * 1000 * 1000);
    expect(ImageStore().cacheDir.path, endsWith('/.cache/honu/images'));
  });

  test('a picture left empty by a cut-off save is fetched again', () async {
    for (final keep in [false, true]) {
      final folder = Directory('${tmp.path}/${keep ? 'kept' : 'cache'}');
      Future<Object?> show() =>
          keep ? store.keep(url(300), {}) : store.bytes(url(300), {});
      await show();
      await Future<void>.delayed(const Duration(milliseconds: 50)); // written
      final file = folder.listSync().whereType<File>().single;
      file.writeAsBytesSync([]);
      await show();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(file.lengthSync(), 4);
      expect(folder.listSync(), hasLength(1), reason: 'nothing left over');
    }
  });

  test('a cover kept for many songs at once is fetched once', () async {
    await Future.wait([for (var i = 0; i < 5; i++) store.keep(url(300), {})]);
    expect(served, 1);
  });

  test('a picture that failed once is asked for again', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    final picture = StoredImage(url(300), const {}, fresh: true);
    for (var i = 1; i <= 2; i++) {
      final failed = Completer<void>();
      picture
          .resolve(ImageConfiguration.empty)
          .addListener(
            ImageStreamListener(
              (_, _) {},
              onError: (_, _) => failed.isCompleted ? null : failed.complete(),
            ),
          );
      await failed.future; // the server's bytes are no picture
      await Future<void>.delayed(Duration.zero);
      expect(served, i);
    }
  });

  test('a full cache drops what was used longest ago', () async {
    final now = DateTime.now();
    for (var i = 0; i < 4; i++) {
      File('${tmp.path}/$i')
        ..writeAsBytesSync(List.filled(10, 0))
        ..setLastModifiedSync(now.subtract(Duration(hours: i)));
    }
    expect(ImageStore.trimForTest(tmp.path, 25), 20);
    expect(File('${tmp.path}/0').existsSync(), isTrue);
    expect(File('${tmp.path}/3').existsSync(), isFalse);
  });
}
