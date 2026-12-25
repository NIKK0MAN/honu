import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/playback/song_copy.dart';

void main() {
  test('a song’s copy: every part right, a jump’s part first', () async {
    final song = Uint8List.fromList([
      for (var i = 0; i < 100500; i++) (i * 31 + i ~/ 256) % 256,
    ]);
    final asked = <int>[];
    var drops = 1;
    final server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((r) async {
      if (r.headers.value('x-key') != 'k' || r.uri.path == '/whole') {
        r.response.add(song); // no pieces from this one
        return r.response.close();
      }
      final m = RegExp(r'bytes=(\d+)-(\d+)')
          .firstMatch(r.headers.value('range')!)!;
      final from = int.parse(m[1]!);
      final to = int.parse(m[2]!).clamp(0, song.length - 1);
      asked.add(from ~/ 1000);
      await Future<void>.delayed(const Duration(milliseconds: 15));
      if (from == 3000 && drops-- > 0) {
        return (await r.response.detachSocket()).destroy();
      }
      r.response.statusCode = 206;
      r.response.headers.set('content-range', 'bytes $from-$to/${song.length}');
      r.response.add(Uint8List.sublistView(song, from, to + 1));
      await r.response.close();
    });
    final dir = Directory.systemTemp.createTempSync('honu');
    final http = HttpClient();
    Future<(int, List<int>)> get(Uri from, [String? range]) async {
      final req = await http.getUrl(from);
      if (range != null) req.headers.set('range', range);
      final res = await req.close();
      return (res.statusCode, [await for (final p in res) ...p]);
    }

    Future<SongCopy?> open(String path) => SongCopy.open(
      Uri.parse('http://127.0.0.1:${server.port}/$path'),
      {'x-key': 'k'},
      folder: dir,
      piece: 1000,
    );
    final copy = (await open('song'))!;
    final jump = await get(copy.address, 'bytes=70500-71499');
    expect(jump.$1, 206);
    expect(jump.$2, song.sublist(70500, 71500));
    expect(asked.length, lessThan(30), reason: 'didn’t wait for the rest');
    expect((await get(copy.address)).$2, song);
    expect((await get(copy.address, 'bytes=100400-')).$2, song.sublist(100400));
    expect((await get(copy.address.replace(path: '/guess'))).$1, 404);
    expect(dir.listSync().length, 1);
    await copy.close();
    expect(dir.listSync(), isEmpty);
    expect(await open('whole'), null);
    http.close(force: true);
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  });
}
