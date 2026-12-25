// Updates: which release is newer, which file each
// system downloads, and the Home pod showing once one is ready.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/updates.dart';
import 'package:honu/features/home/update_pod.dart';
import 'package:honu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

/// A throwaway key's public half, and what `openssl dgst -sha256 -sign` made
/// of [_signed] with the other one: the same way tools/release.sh signs.
const _key =
    'AC6714126296BAA55D8E1B5A025BE3AF10086C53C0254E34236CD89C61AE150B98D96D'
    'A9F9AA2F25E275ACE1A49BB86FB22E315B6A2DF53FCF8CFB684692BEFC010F9C3D19DB'
    'A00961902F504597ABCA98C61320B2B9FA0E16D00F945F09E1BD5DD9C942F55108D89E'
    '9F1A7B043A40821191F49DA9D10919B134B1AC5AECED376F4C44A8356AD38376D1F89D'
    '92B75BE2D2AB0DC70362455F45E616EDB71794EE0BB6AEB953E59FF84AEDA65411C092'
    'EDBFFB9EAC836D5985F6F22BF01F5DB940563CF8D1FB9B462516331F005B7351A52226'
    '2DDA1C4D6B5D377955BAA552FDAFAE901652CEB16DA2B36A1016FDBD484AB4DDAD1273'
    '1D96108C64A464CE5BB495';
const _signature =
    'bWUg1YoOMNzuxs4yCLu1KZm2tifpNPs5QCTw+Y0NoP4YOJTPR0MQ9sHKJcCYaU5v8kU8sR'
    'pUJG/7q2b2MRj3VeOD+LSnOSFnSvxStY/7kKTKk7LiG1T4fFAIPKrNswLesAjZU1LrI651'
    'fh31X9Q444Nf9slYaE5G/9JSemkOg5O+/cbDUGt9tU8DIovPWOTt3t2yezhPq0+Y72+PHh'
    '7KHT9cmH0kYwYBu+1FzSwxcFMuSrYaVjjX1wk2YXSWb/I52Ct+Kt5S0EzSwt4TNvlSKY4N'
    'HBH20nT8TY2uMqzigYtcjobNukouoJuBZIlUKoZy7W8Q/y0IZD3+SVz1HkKkdQ==';
const _signed =
    'Honu 0.7.0\n'
    '6d6ad925b9897a850a14b33de5bf4b8f57f4d17f853e1b89ae918b36710a929e'
    '  Honu.dmg\n';

/// GitHub with one release, and what came of asking it.
Future<(UpdateStatus, ReadyUpdate?, File)> _update({
  String tag = 'v0.7.0',
  String current = '0.6.1',
  String file = 'new honu',
  String list = _signed,
  String key = _key,
  bool signature = true,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  final url = 'http://127.0.0.1:${server.port}';
  final assets = {
    'Honu.dmg': utf8.encode(file),
    'SHA256SUMS': utf8.encode(list),
    if (signature) 'SHA256SUMS.sig': base64.decode(_signature),
  };
  server.listen((r) {
    final asset = assets[r.uri.pathSegments.last];
    r.response.add(
      asset ??
          utf8.encode(
            jsonEncode({
              'tag_name': tag,
              'body': 'Notes',
              'assets': [
                for (final name in assets.keys)
                  {'name': name, 'browser_download_url': '$url/$name'},
              ],
            }),
          ),
    );
    r.response.close();
  });
  final dir = Directory.systemTemp.createTempSync('honu-update');
  addTearDown(() => dir.deleteSync(recursive: true));
  final to = File('${dir.path}/Honu.dmg');
  final (status, update) = await findUpdate(
    from: Uri.parse('$url/latest'),
    current: current,
    name: 'Honu.dmg',
    to: to,
    key: key,
  );
  return (status, update, to);
}

void main() {
  setUp(() => HttpOverrides.global = null);

  test('a newer release signed by its maker downloads and is ready', () async {
    final (status, update, to) = await _update();
    expect(status, UpdateStatus.ready);
    expect(update!.version, '0.7.0');
    expect(update.notes, 'Notes');
    expect(to.readAsStringSync(), 'new honu');
  });

  test('nothing newer: nothing is downloaded', () async {
    final (status, update, to) = await _update(current: '0.7.0');
    expect(status, UpdateStatus.upToDate);
    expect(update, isNull);
    expect(to.existsSync(), isFalse);
  });

  test('an update its maker did not sign is never ready', () async {
    for (final (why, asked) in [
      ('one byte changed, same size', _update(file: 'new hono')),
      ('cut off', _update(file: 'new')),
      ('no signature', _update(signature: false)),
      ('list changed', _update(list: _signed.replaceFirst('6d6a', '6d6b'))),
      ('an old release under a newer number', _update(tag: 'v0.8.0')),
      ('another key', _update(key: _key.replaceFirst('AC67', 'AC69'))),
      ('no key yet', _update(key: '')),
    ]) {
      final (status, update, to) = await asked;
      expect(status, UpdateStatus.failed, reason: why);
      expect(update, isNull, reason: why);
      expect(to.existsSync(), isFalse, reason: why);
    }
  });

  test('a Mac app that cannot be swapped is told apart', () {
    final dir = Directory.systemTemp.createTempSync('honu-app');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(canReplace('${dir.path}/Honu.app'), isTrue);
    expect(dir.listSync(), isEmpty, reason: 'leaves nothing behind');
    expect(canReplace('/Volumes/Honu/Honu.app'), isFalse);
    expect(canReplace('/private/x/AppTranslocation/y/d/Honu.app'), isFalse);
    expect(canReplace('/nowhere/Honu.app'), isFalse);
  });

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
