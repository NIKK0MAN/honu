// Report and block, from a friend's review and from their page, against a
// fake Honu Social on localhost.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/social/reviews.dart';
import 'package:honu/features/social/social.dart';
import 'package:honu/phone/phone_friend.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => HttpOverrides.global = null);

  late HttpServer server;
  late Jellyfin jf;
  late Social social;
  late List<String> asked;

  Future<void> start(WidgetTester t, {bool old = false}) async {
    desktopLayout = phoneLayout = true;
    asked = [];
    var blocked = false;
    server = (await t.runAsync(() async {
      final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      s.listen((req) async {
        final body = await utf8.decodeStream(req);
        if (req.method != 'GET') asked.add('${req.method} ${req.uri} $body');
        if (req.uri.path == '/HonuSocial/Block/s') {
          blocked = req.method == 'POST';
        }
        if (req.uri.path == '/HonuSocial/Friends') {
          req.response.write(
            jsonEncode({
              'Status': 'Online',
              'Friends': [
                if (!blocked) {'Id': 's', 'Name': 'Sam', 'Status': 'online'},
              ],
              if (!old)
                'Blocked': [
                  if (blocked) {'Id': 's', 'Name': 'Sam'},
                ],
            }),
          );
        } else if (req.uri.path == '/HonuSocial/Friend/s') {
          req.response.write('{}');
        } else {
          req.response.statusCode = req.method == 'GET' ? 404 : 204;
        }
        await req.response.close();
      });
      return s;
    }))!;
    jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    );
    Social.current = social = Social(jf);
    await t.runAsync(social.refresh);
    addTearDown(() => Social.current = null);
    addTearDown(() => desktopLayout = phoneLayout = false);
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> stop(WidgetTester t) async {
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16));
  }

  Widget app(Widget home) => MaterialApp(theme: honuTheme(), home: home);

  Widget cards(VoidCallback onChanged) => app(
    Scaffold(
      body: ReviewCards(
        jellyfin: jf,
        item: MediaItem({'Id': 'm1', 'Type': 'Movie', 'Name': 'Ran'}),
        reviews: (
          average: 2,
          reviews: [
            (userId: 's', name: 'Sam', stars: 2.0, text: 'Awful.', mine: false),
          ],
        ),
        onChanged: onChanged,
      ),
    ),
  );

  testWidgets('a review is reported with a reason', (t) async {
    await start(t);
    // As narrow as a phone: opening it scrolls the whole card into view.
    t.view.physicalSize = const Size(680, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var changed = 0;
    await t.pumpWidget(cards(() => changed++));
    await t.tap(find.text('Sam'));
    await settle(t);
    expect(
      t.getRect(find.bySemanticsLabel('Report or block')).right,
      lessThan(680),
    );
    expect(
      t.getSemantics(find.bySemanticsLabel('Report or block')),
      isSemantics(label: 'Report or block', isButton: true),
    );
    await t.tap(find.bySemanticsLabel('Report or block'));
    await settle(t);
    await t.tap(find.text('Report this review'));
    await settle(t);
    await t.tap(find.text('Hateful'));
    await settle(t);
    expect(asked.single, startsWith('POST /HonuSocial/Report '));
    expect(jsonDecode(asked.single.split(' ').last), {
      'UserId': 's',
      'ItemId': 'm1',
      'Reason': 'Hateful',
    });
    expect(find.text('Reported'), findsOneWidget);
    // Told; the page then loads its reviews again, without this one.
    Navigator.of(t.element(find.text('Reported'))).pop();
    await settle(t);
    expect(changed, 1);
    await stop(t);
  });

  testWidgets('blocking from their page leaves it', (t) async {
    await start(t);
    await t.pumpWidget(app(const Scaffold(body: Text('Home page'))));
    openPhoneProfile(t.element(find.text('Home page')), jf, 's');
    await settle(t);
    expect(
      t.getSemantics(find.bySemanticsLabel('Report or block')),
      isSemantics(label: 'Report or block', isButton: true),
    );
    await t.tap(find.bySemanticsLabel('Report or block'));
    await settle(t);
    await t.tap(find.text('Block Sam'));
    await settle(t);
    expect(asked, ['POST /HonuSocial/Block/s ']);
    Navigator.of(t.element(find.text('Blocked'))).pop();
    await settle(t);
    expect(find.byType(PhoneFriend), findsNothing);
    expect(social.friends, isEmpty);
    expect(social.blocked!.single.name, 'Sam');
    await stop(t);
  });

  testWidgets('an older Honu Social: nothing to press', (t) async {
    await start(t, old: true);
    await t.pumpWidget(cards(() {}));
    await t.tap(find.text('Sam'));
    await settle(t);
    expect(find.text('Awful.'), findsOneWidget);
    expect(find.bySemanticsLabel('Report or block'), findsNothing);
    await stop(t);
  });
}
