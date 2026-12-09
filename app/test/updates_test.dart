// Updates (PRD Distribution): which release is newer, which file each
// system downloads, and the Home pod showing once one is ready.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/updates.dart';
import 'package:honu/features/home/update_pod.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('a higher version is newer; the same or lower is not', () {
    expect(isNewer('v0.6.0', '0.5.0'), isTrue);
    expect(isNewer('v0.5.1', '0.5.0'), isTrue);
    expect(isNewer('v1.0.0', '0.9.9'), isTrue);
    expect(isNewer('v0.10.0', '0.9.0'), isTrue, reason: 'numbers, not text');
    expect(isNewer('v0.5.0', '0.5.0'), isFalse);
    expect(isNewer('v0.4.9', '0.5.0'), isFalse);
  });

  test('a test build updates to the release of its number', () {
    expect(isNewer('v0.5.0', '0.5.0-test.1'), isTrue);
    expect(isNewer('v0.4.0', '0.5.0-test.1'), isFalse);
    expect(isNewer('v0.5.0-test.3', '0.5.0-test.2'), isTrue);
    expect(isNewer('v0.5.0-test.2', '0.5.0-test.2'), isFalse);
    expect(isNewer('v0.5.0-test.9', '0.5.0'), isFalse, reason: 'release stays');
  });

  test('development builds never update', () {
    expect(isNewer('v9.0.0', 'dev'), isFalse);
  });

  test('each system downloads its own package', () {
    expect(
      assetFor(linux: true, windows: false, macos: false, appImage: '/a'),
      'Honu-x86_64.AppImage',
    );
    // Run from a build folder, not an AppImage: nothing to replace.
    expect(assetFor(linux: true, windows: false, macos: false), isNull);
    expect(
      assetFor(linux: false, windows: true, macos: false),
      'Honu-Windows-Setup.exe',
    );
    expect(assetFor(linux: false, windows: false, macos: true), 'Honu.dmg');
  });

  testWidgets('Home shows the pod once an update is ready', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: honuTheme(),
        home: const Scaffold(body: Center(child: UpdatePod(music: null))),
      ),
    );
    expect(find.text('Update ready'), findsNothing);
    updateReady.value = ReadyUpdate('0.6.0', 'Notes', File('x'));
    await t.pump();
    expect(find.text('Update ready'), findsOneWidget);
    expect(find.text('Restart'), findsOneWidget);
    updateReady.value = null;
  });
}
