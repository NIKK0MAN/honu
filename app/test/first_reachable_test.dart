import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/session/profiles.dart';

class _NoVault implements TokenVault {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String token) async {}
  @override
  Future<void> delete(String key) async {}
}

void main() {
  test(
    'the address that answers wins without waiting for one that hangs',
    () async {
      // Home's address away from home: takes the call, never answers.
      final hangs = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      hangs.listen((_) {});
      final answers = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      answers.listen((r) {
        r.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'Id': 'srv'}))
          ..close();
      });
      final home = 'http://127.0.0.1:${hangs.port}';
      final away = 'http://127.0.0.1:${answers.port}';
      final dir = await Directory.systemTemp.createTemp('honu');
      final store = ProfileStore(dir, _NoVault());
      final profile = Profile(
        serverUrl: home,
        serverName: 'Home',
        userId: 'u',
        userName: 'u',
        serverId: 'srv',
        addresses: [home, away],
      );
      final clock = Stopwatch()..start();
      expect(await store.firstReachable(profile), away);
      expect(clock.elapsed, lessThan(const Duration(seconds: 2)));
      // Who's watching's picture comes from there too, not home's.
      expect(
        profile.picture(100, at: store.answered[profile.key]),
        startsWith('$away/Users/u/'),
      );
      await hangs.close(force: true);
      await answers.close(force: true);
      await dir.delete(recursive: true);
    },
  );
}
