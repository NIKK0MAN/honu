// What only the App Store versions do. Run with
// flutter test --dart-define=HONU_STORE=true test/store_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/updates.dart' show storeBuild;
import 'package:honu/features/social/social.dart';

void main() {
  test('reviews wait for a Honu Social that can block and report', () async {
    Map<String, Object?> answer = {'Status': 'Online', 'Friends': <Map>[]};
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) {
      r.response
        ..write(jsonEncode(answer))
        ..close();
    });
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
    );
    final social = Social(jf);
    expect(social.tooOld, isTrue); // until it says
    await social.refresh();
    expect((social.tooOld, social.available), (true, false));
    answer = {...answer, 'Blocked': <Map>[]};
    await social.refresh();
    expect((social.tooOld, social.available), (false, true));
  }, skip: storeBuild ? false : 'only in App Store versions');
}
