// Honu Social in the app, against a fake plugin on localhost.
import 'dart:convert';
import 'dart:io';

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
