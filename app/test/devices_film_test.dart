// A desktop with music paused under a show reports each in turn: the show
// stays the device's film through the music's reports.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/playback/devices.dart';

void main() {
  test('the show stays while the paused music reports in between', () async {
    var show = true;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.write(
        jsonEncode(switch (req.uri.path) {
          '/Sessions' => [
            {
              'Id': 'desk',
              'UserId': 'u',
              'DeviceId': 'other',
              'DeviceName': 'Desktop',
              'SupportsRemoteControl': true,
              'NowPlayingItem': show
                  ? {'Id': 'e', 'Type': 'Episode', 'Name': 'E'}
                  : {'Id': 's', 'Type': 'Audio', 'Name': 'S'},
              'PlayState': {'PositionTicks': 0, 'IsPaused': !show},
            },
          ],
          _ => {},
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
    final mine = Devices()..attach(jf);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(mine.film?.playing?.id, 'e');
    show = false; // the paused song's report comes in
    await Future<void>.delayed(const Duration(milliseconds: 2300));
    expect(mine.film?.playing?.id, 'e');
    expect(mine.pausedOf(mine.film!), isFalse);
    mine.detach();
    await server.close(force: true);
  });

  test('a show closing goes straight to the music paused under it', () async {
    String? now = 's'; // the song, then the show, then nothing
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.write(
        jsonEncode(switch (req.uri.path) {
          '/Sessions' => [
            {
              'Id': 'desk',
              'UserId': 'u',
              'DeviceId': 'other',
              'DeviceName': 'Desktop',
              'SupportsRemoteControl': true,
              if (now == 's')
                'NowPlayingItem': {'Id': 's', 'Type': 'Audio', 'Name': 'S'},
              if (now == 'e')
                'NowPlayingItem': {'Id': 'e', 'Type': 'Episode', 'Name': 'E'},
              'PlayState': {'PositionTicks': 0, 'IsPaused': now == 's'},
            },
          ],
          _ => {},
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
    final mine = Devices()..attach(jf);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(mine.elsewhere?.playing?.id, 's');
    now = 'e';
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    expect(mine.film?.playing?.id, 'e');
    now = null; // the show closed; the song hasn't reported yet
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    expect(mine.film, isNull);
    expect(mine.elsewhere?.playing?.id, 's');
    expect(mine.elsewhere?.paused, isTrue);
    mine.detach();
    await server.close(force: true);
  });
}
