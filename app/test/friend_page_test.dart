// A friend's profile against a fake Honu Social on localhost.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/social/friend_page.dart';
import 'package:honu/features/social/social.dart';
import 'package:honu/phone/phone_friend.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/nav.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => HttpOverrides.global = null);

  testWidgets('name, status, recently watched and favourites', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = (await t.runAsync(() async {
      final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      s.listen((req) async {
        final ids = req.uri.queryParameters['ids']?.split(',') ?? const [];
        final reply = switch (req.uri.path) {
          '/HonuSocial/Friend/a' => {
            'Recent': ['s1', 'm1'],
            'Listened': ['al1'],
            'Read': ['b1'],
            'Favourites': ['m2'],
          },
          '/Items' => {
            'Items': [
              for (final id in ids)
                {
                  'Id': id,
                  'Type': switch (id[0]) {
                    's' => 'Series',
                    'a' => 'MusicAlbum',
                    'b' => 'Book',
                    _ => 'Movie',
                  },
                  'Name': {
                    's1': 'Low Tide',
                    'm1': 'Red Horizon',
                    'm2': 'Neon Bloom',
                    'al1': 'Kind of Blue',
                    'b1': 'Dune',
                  }[id],
                  'ProductionYear': 2020,
                },
            ],
          },
          _ => null,
        };
        if (reply == null) req.response.statusCode = 404;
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
    final social = Social(jf)
      ..available = true
      ..friends = [
        Friend({
          'Id': 'a',
          'Name': 'Mika',
          'Status': 'online',
          'Activity': {
            'Id': 'e',
            'Type': 'Episode',
            'Name': 'The Lighthouse',
            'SeriesName': 'Low Tide',
            'ParentIndexNumber': 2,
            'IndexNumber': 4,
          },
        }),
      ];
    MediaItem? opened;
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: FriendPage(
          social: social,
          friendId: 'a',
          onOpen: (i) => opened = i,
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump();
    }
    expect(find.text('Mika'), findsOneWidget);
    expect(
      t.getSize(find.byType(SingleChildScrollView).first).width,
      1920,
      reason: 'the page fills the screen',
    );
    expect(find.text('ONLINE · WATCHING LOW TIDE · S2 E4'), findsOneWidget);
    // Name and status: close together, in the picture's middle.
    final face = t.getRect(find.byType(HonuAvatar));
    final named = t.getRect(find.text('Mika'));
    final under = t.getRect(find.text('ONLINE · WATCHING LOW TIDE · S2 E4'));
    expect(under.top - named.bottom, inInclusiveRange(0, 12));
    expect((named.top + under.bottom) / 2, closeTo(face.center.dy, 2));
    // Favourites first, then watched, listened to and read.
    final order = [
      'FAVOURITES',
      'RECENTLY WATCHED',
      'RECENTLY LISTENED TO',
      'RECENTLY READ',
    ].map((l) => t.getTopLeft(find.text(l)).dy).toList();
    expect(order, [...order]..sort());
    expect(find.text('Kind of Blue'), findsOneWidget);
    expect(find.text('Dune'), findsOneWidget);
    expect(find.text('Low Tide'), findsOneWidget);
    expect(find.text('FAVOURITES'), findsOneWidget);
    expect(find.text('Neon Bloom'), findsOneWidget);
    // Focus starts on the first favourite; down to recently watched,
    // right, then A opens it.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(opened?.id, 'm1');
    // Your own page (from your status pod): your name and status, though
    // you're not in the friends list.
    jf.userName = 'Alex';
    social.mine = HonuStatus.invisible;
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: FriendPage(social: social, friendId: 'u', onOpen: (_) {}),
      ),
    );
    await t.pump();
    expect(find.text('Alex'), findsOneWidget);
    expect(find.text('INVISIBLE'), findsOneWidget);
    jf.close();
    await t.runAsync(server.close);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16));
  });

  testWidgets('on a phone: what they play under their status, and only a '
      'pencil to edit your own', (t) async {
    phoneLayout = true;
    addTearDown(() => phoneLayout = false);
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final jf = Jellyfin(
      'http://127.0.0.1:1',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    )..userName = 'Alex';
    addTearDown(jf.close);
    final social = Social(jf)
      ..available = true
      ..friends = [
        Friend({
          'Id': 'a',
          'Name': 'Mika',
          'Status': 'online',
          'Activity': {
            'Id': 'm',
            'Type': 'Movie',
            'Name': 'A very long title that would never fit on one line',
          },
        }),
      ];
    addTearDown(social.dispose);
    Future<void> show(String id) => t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: PhoneFriend(key: ValueKey(id), social: social, friendId: id),
      ),
    );
    await show('a');
    final status = t.getRect(find.text('ONLINE'));
    final film = t.getRect(find.textContaining('WATCHING A VERY LONG'));
    expect(film.top, greaterThan(status.bottom));
    expect(film.height, status.height, reason: 'one line');
    await show('u');
    expect(find.text('Edit profile'), findsNothing);
    final edit = find.byWidgetPredicate(
      (w) => w is HonuFocusable && w.semanticLabel == 'Edit profile',
    );
    expect(t.getSize(edit), const Size(44, 44));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 16));
  });
}
