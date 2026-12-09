// Find subtitles (PRD PL-4b) against a fake Jellyfin on localhost.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/player/find_subtitles.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('searches your language, exact matches first, downloads', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final asked = <String>[];
    final server = (await t.runAsync(() async {
      final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      s.listen((req) async {
        asked.add('${req.method} ${req.uri.path}');
        final reply = switch (req.uri.path) {
          '/Users/Me' => {
            'Policy': {'EnableSubtitleManagement': true},
            'Configuration': {'SubtitleLanguagePreference': 'nld'},
          },
          '/Localization/Cultures' => [
            {'DisplayName': 'Dutch', 'ThreeLetterISOLanguageName': 'nld'},
            {'DisplayName': 'English', 'ThreeLetterISOLanguageName': 'eng'},
          ],
          '/Items/m1/RemoteSearch/Subtitles/nld' => [
            {
              'Id': 'popular',
              'Name': 'Popular.srt',
              'Format': 'srt',
              'DownloadCount': 12000,
            },
            {
              'Id': 'exact',
              'Name': 'Exact.srt',
              'Format': 'srt',
              'DownloadCount': 5,
              'IsHashMatch': true,
            },
          ],
          _ => null,
        };
        req.response.write(jsonEncode(reply ?? {}));
        await req.response.close();
      });
      return s;
    }))!;
    final jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    expect(await t.runAsync(() => canFindSubtitles(jf)), isTrue);
    bool? got;
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => got = await findSubtitles(
              context,
              jf,
              MediaItem({'Id': 'm1', 'Type': 'Movie', 'Name': 'Kwaidan'}),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pump();
      }
    }

    await settle();
    expect(find.text('DUTCH'), findsOneWidget, reason: 'your language');
    final exact = t.getTopLeft(find.text('Exact.srt')).dy;
    final popular = t.getTopLeft(find.text('Popular.srt')).dy;
    expect(exact, lessThan(popular), reason: 'exact match first');
    expect(find.text('EXACT MATCH · SRT · 5'), findsOneWidget);
    expect(find.text('SRT · 12K'), findsOneWidget);
    await t.tap(find.text('Exact.srt'));
    await settle();
    expect(asked, contains('POST /Items/m1/RemoteSearch/Subtitles/exact'));
    expect(got, isTrue);
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16));
  });
}
