import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';

void main() {
  test('More like this is asked once, and again after a failure', () async {
    var asked = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      asked++;
      // The first ask fails; later ones answer.
      req.response.statusCode = asked == 1 ? 500 : 200;
      req.response.write(
        jsonEncode({
          'Items': [
            {'Id': 'm2', 'Name': 'Two', 'Type': 'Movie'},
          ],
        }),
      );
      await req.response.close();
    });
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    await expectLater(jf.similar('m1'), throwsA(anything));
    expect((await jf.similar('m1')).single.id, 'm2');
    expect((await jf.similar('m1')).single.id, 'm2');
    expect(asked, 2, reason: 'kept after the first answer');
    jf.close();
    await server.close(force: true);
  });
}
