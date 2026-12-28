// The phone's pod growing back out of the tab bar: people's pictures show as
// far as the plastic round them has grown, in a jam and a watch party.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/playback/devices.dart';
import 'package:honu/core/playback/jams.dart';
import 'package:honu/core/playback/music.dart';
import 'package:honu/core/playback/parties.dart';
import 'package:honu/features/music/jam_faces.dart';
import 'package:honu/phone/phone_mini_player.dart';
import 'package:honu/phone/phone_party_pod.dart';
import 'package:honu/ui/baked_paint.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/nav.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

final _song = MediaItem({'Id': 's1', 'Type': 'Audio', 'Name': 'Low Tide'});

class _Music extends MusicPlayer {
  @override
  MediaItem? get current => _song;
}

void main() {
  setUpAll(() => HttpOverrides.global = null);

  late HttpServer server;
  late Jellyfin jf;
  var guests = <String>[];

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final group = {
        'Id': 'g',
        'Host': {'Id': 'h', 'Name': 'Alex'},
        'GroupId': 'g1',
        'Role': 'member',
        'Members': [
          for (final n in guests) {'Id': n, 'Name': n},
        ],
      };
      req.response.write(
        jsonEncode(switch (req.uri.path) {
          '/HonuSocial/Jams' || '/HonuSocial/Parties' => [group],
          '/Sessions' || '/HonuSocial/Queues' => const [],
          _ => const <String, Object?>{},
        }),
      );
      await req.response.close();
    });
    jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
  });

  tearDown(() => server.close(force: true));

  /// How far the plastic round the pictures has grown, as it's drawn.
  double plastic(WidgetTester t) {
    final body = t
        .widgetList<BakedPaint>(find.byType(BakedPaint))
        .map((p) => p.painter)
        .firstWhere((p) => '${p.runtimeType}' == '_PodBody');
    final perches = (body as dynamic).perches as List<(double, double)>;
    return perches.firstOrNull?.$2 ?? 0;
  }

  double pictures(WidgetTester t, Type faces) => t
      .widgetList<Opacity>(
        find.ancestor(of: find.byType(faces), matching: find.byType(Opacity)),
      )
      .fold(1, (all, o) => all * o.opacity);

  for (final jam in [true, false]) {
    testWidgets('${jam ? 'a jam' : 'a party'}: pictures arrive with their '
        'plastic', (t) async {
      phoneLayout = true;
      t.view.physicalSize = const Size(390, 300);
      t.view.devicePixelRatio = 1;
      addTearDown(() {
        phoneLayout = false;
        t.view.reset();
      });
      Future<void> look() async {
        await t.runAsync(() => jam ? jams.lookNow() : parties.lookNow());
        await t.pump();
      }

      guests = ['Mika', 'Kai'];
      devices.attach(jf);
      jam
          ? jams.attach(jf, MusicPlayer())
          : parties.attach(jf, const Stream.empty());
      await look();

      final music = _Music();
      final faces = jam ? JamFaces : PartyFaces;
      Future<void> show(double fold) => t.pumpWidget(
        MaterialApp(
          theme: honuTheme(),
          home: Scaffold(
            body: Center(
              child: jam
                  ? PhoneMiniPlayer(music: music, fold: fold)
                  : PhonePartyPod(
                      party: parties.current!,
                      item: _song,
                      fold: fold,
                    ),
            ),
          ),
        ),
      );
      void together() {
        // (Under 0.02 the plastic isn't drawn.)
        expect(pictures(t, faces), closeTo(plastic(t), 0.021));
      }

      final read = find.bySemanticsLabel('Mika');
      final tappable = find.byType(HonuAvatar).hitTestable();

      // First seen folded: nobody.
      await show(1);
      await t.pump();
      expect(pictures(t, faces), 0);
      expect(read, findsNothing);
      expect(tappable, findsNothing);

      // Someone joins meanwhile; unfolded, all arrive together.
      guests = ['Mika', 'Kai', 'Noor', 'Theo', 'Sam'];
      await look();
      await show(0);
      expect(pictures(t, faces), 0);
      final seen = <double>[];
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 40));
        together();
        seen.add(pictures(t, faces));
      }
      expect(seen, orderedEquals([...seen]..sort()));
      expect(seen.first, inExclusiveRange(0, 0.5));

      // Scrolled away halfway: gone ahead of the plastic, never after it.
      var before = pictures(t, faces);
      for (final fold in [0.05, 0.1, 0.15, 0.2]) {
        await show(fold);
        expect(pictures(t, faces), lessThan(before));
        before = pictures(t, faces);
        expect(tappable, findsNothing);
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(before, 0);
      expect(plastic(t), greaterThan(0));

      // Back again before the plastic has gone: on from where it is.
      await show(0);
      together();
      expect(pictures(t, faces), inExclusiveRange(0, 1));
      await t.pump(const Duration(milliseconds: 500));
      expect(pictures(t, faces), 1);
      expect(plastic(t), 1);
      expect(find.text('+3'), findsOneWidget);
      expect(read, findsOneWidget);
      expect(tappable, findsNWidgets(4));

      jam ? jams.detach() : parties.detach();
      devices.detach();
      jf.close();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }
}
