// Your status pod: the statuses together on the left, Settings at the right
// end; on a phone as on the desktop, with room for the longest name.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/features/social/presence.dart';
import 'package:honu/features/social/social.dart';
import 'package:honu/ui/nav.dart';
import 'package:honu/ui/focusable.dart';
import 'package:honu/ui/layout.dart';
import 'package:honu/ui/pod.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() async {
    final font = await File('assets/fonts/DMSans-Variable.ttf').readAsBytes();
    await (FontLoader(
      'DM Sans',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });
  tearDown(() => phoneLayout = false);

  for (final phone in [true, false]) {
    testWidgets(phone ? 'phone' : 'desktop', (t) async {
      phoneLayout = phone;
      t.view.physicalSize = Presence.canvas;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final jf = Jellyfin(
        'http://127.0.0.1:1',
        deviceId: 'd',
        token: 't',
        userId: 'u',
      )..userName = 'Claude';
      addTearDown(jf.close);
      final social = Social(jf)..available = true;
      addTearDown(social.dispose);
      var settings = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: honuTheme(),
          home: Scaffold(
            body: Presence(
              social: social,
              onSettings: () async => settings++,
              onOpen: (_) {},
              onProfile: (_) {},
            ),
          ),
        ),
      );
      Finder button(String label) => find.byWidgetPredicate(
        (w) => w is HonuFocusable && w.semanticLabel == label,
      );
      await t.pump(const Duration(seconds: 1));
      await t.tap(button('Your status, online'));
      await t.pumpAndSettle();
      for (final s in HonuStatus.values) {
        social
          ..mine = s
          // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
          ..notifyListeners();
        await t.pumpAndSettle();
        final at = [
          for (final l in [
            'Online',
            'Away',
            'Do not disturb',
            'Invisible',
            'Settings',
          ])
            t.getRect(button(l)),
        ];
        final gap = at[1].left - at[0].right;
        expect(at[2].left - at[1].right, closeTo(gap, 0.1));
        expect(at[3].left - at[2].right, closeTo(gap, 0.1));
        expect(
          at[4].left - at[3].right,
          greaterThanOrEqualTo(gap),
          reason: '$s',
        );
        final pod = t.getRect(find.byType(HonuPod));
        expect(pod.right - at[4].right, inInclusiveRange(15, 30));
      }
      await t.tap(button('Settings'));
      expect(settings, 1);
    });
  }
}
