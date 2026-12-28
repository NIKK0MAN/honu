// Honu Social in the app, against a fake plugin on localhost.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/social/social.dart';
import 'package:honu/ui/nav.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  test('reads friends, sends your status, hides without the plugin', () async {
    var installed = true;
    final asked = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      asked.add('${req.method} ${req.uri}');
      if (!installed) {
        req.response.statusCode = 404;
      } else if (req.uri.path == '/HonuSocial/Friends') {
        req.response.write(
          jsonEncode({
            'Status': 'Dnd',
            'Friends': [
              {
                'Id': 'a',
                'Name': 'Mika',
                'Status': 'online',
                'Activity': {
                  'Id': 'e',
                  'Name': 'The Lighthouse',
                  'Type': 'Episode',
                  'SeriesName': 'Low Tide',
                  'ParentIndexNumber': 2,
                  'IndexNumber': 4,
                  'RunTimeTicks': 36000000000,
                  'PositionTicks': 18000000000,
                },
              },
              {'Id': 'b', 'Name': 'Ola', 'Status': 'offline'},
              {
                'Id': 'c',
                'Name': 'Wren',
                'Status': 'online',
                'Activity': {'Id': 'bk', 'Type': 'Book', 'Name': 'Dune'},
              },
            ],
          }),
        );
      } else if (req.uri.path == '/Items/bk') {
        req.response.write(
          jsonEncode({
            'Id': 'bk',
            'Type': 'Book',
            'Name': 'Dune',
            'People': [
              {'Name': 'Frank Herbert', 'Type': 'Author'},
            ],
          }),
        );
      } else {
        req.response.statusCode = 204;
      }
      await req.response.close();
    });
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    final social = Social(jf);

    await social.refresh();
    expect(social.available, isTrue);
    expect(social.mine, HonuStatus.doNotDisturb);
    expect(social.online.map((f) => f.name), ['Mika', 'Wren']);
    // A friend's book: its author is looked up once, then kept.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final wren = social.online.last;
    expect(wren.author, 'Frank Herbert');
    expect(wren.playing!.line, 'Frank Herbert');
    final lookups = asked.where((a) => a.contains('/Items/bk')).length;
    await social.refresh();
    expect(social.online.last.author, 'Frank Herbert');
    expect(asked.where((a) => a.contains('/Items/bk')).length, lookups);
    final mika = social.online.first;
    expect(mika.watching, 'Low Tide · S2 E4');
    expect(mika.activity!.position, const Duration(minutes: 30));
    expect(asked.last, contains('idle=false'));

    await social.setStatus(HonuStatus.invisible);
    expect(asked.last, 'POST /HonuSocial/Status?status=Invisible');

    installed = false;
    await social.refresh();
    expect(social.available, isFalse);
    expect(social.friends, isEmpty);

    social.dispose();
    jf.close();
    await server.close();
  });

  testWidgets('back on the phone, or touched after a rest: active at once', (
    t,
  ) async {
    await t.runAsync(() async {
      final asked = <String>[];
      var down = 0; // the network, just back, fails this many times
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        asked.add('${req.method} ${req.uri}');
        if (down > 0) {
          down--;
          req.response.statusCode = 500;
        } else {
          req.response.write(
            jsonEncode({'Status': 'Dnd', 'Friends': const []}),
          );
        }
        await req.response.close();
      });
      final jf = Jellyfin(
        'http://127.0.0.1:${server.port}',
        deviceId: 'd',
        token: 't',
        userId: 'u',
      );
      const rest = Duration(milliseconds: 300);
      Future<void> wait(int ms) =>
          Future<void>.delayed(Duration(milliseconds: ms));
      // No round of its own in this test.
      final social = Social(
        jf,
        every: const Duration(hours: 1),
        idleAfter: rest,
      )..start();
      await wait(400);
      await social.refresh();
      expect(asked.last, contains('idle=true'), reason: 'left alone');

      down = 1;
      asked.clear();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await wait(200);
      expect(asked.single, contains('idle=false'));
      await wait(1100);
      expect(asked, hasLength(2), reason: 'asked again: the first one failed');

      asked.clear();
      await t.tapAt(const Offset(5, 5));
      await wait(200);
      expect(asked.single, contains('idle=false'), reason: 'one for the tap');
      expect(social.mine, HonuStatus.doNotDisturb);
      expect(asked.where((a) => a.startsWith('POST')), isEmpty);
      social.dispose();
      await wait(100);
      jf.close();
      await server.close(force: true);
    });
  });

  test('what a friend\'s pod shows for a show, a song and a film', () {
    Friend f(Map a) =>
        Friend({'Id': 'a', 'Name': 'Mika', 'Status': 'online', 'Activity': a});
    final show = f({
      'Id': 'e',
      'Type': 'Episode',
      'Name': 'The Lighthouse',
      'SeriesName': 'Low Tide',
      'SeriesId': 's',
      'ParentIndexNumber': 2,
      'IndexNumber': 4,
      'ArtId': 's',
    }).playing!;
    expect(show.title, 'Low Tide');
    expect(show.line, 'S2 E4 · The Lighthouse');
    expect(show.openId, 's');
    final song = f({
      'Id': 't',
      'Type': 'Audio',
      'Name': 'Alright',
      'AlbumId': 'al',
      'AlbumArtist': 'Kendrick Lamar',
      'ArtId': 'al',
    });
    expect(song.playing!.line, 'Kendrick Lamar');
    expect(song.playing!.openId, 'al');
    expect(song.activity!.artId, 'al');
    final film = f({'Id': 'm', 'Name': 'Red Horizon'}).playing!;
    expect((film.title, film.line, film.openId), ('Red Horizon', null, 'm'));
    // A book in a series: just its title, not "S1 E1"; read, not watched.
    final book = f({
      'Id': 'b',
      'Type': 'Book',
      'Name': 'Dune Messiah',
      'SeriesName': 'Dune',
    });
    expect((book.playing!.title, book.playing!.line), ('Dune Messiah', null));
    expect(book.watching, 'Dune Messiah');
    expect(book.doing, 'Reading');
    // Its author (looked up once per book) goes under the title, as an
    // artist does for a song.
    book.author = 'Frank Herbert';
    expect(book.playing!.line, 'Frank Herbert');
    expect(book.watching, 'Dune Messiah · Frank Herbert');
    expect(song.watching, 'Alright · Kendrick Lamar');
    expect(song.doing, 'Listening to');
  });
}
