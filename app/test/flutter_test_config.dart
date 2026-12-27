// Runs around every test file: downloads go to a temporary folder, never the
// real one of whoever runs the tests.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/downloads.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final dir = Directory.systemTemp.createTempSync('honu_downloads');
  downloads = Downloads(dir.path);
  tearDownAll(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  await testMain();
}
