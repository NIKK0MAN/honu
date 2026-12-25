import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/session/settings.dart';

void main() {
  test('Music mode is kept per profile', () {
    final dir = Directory.systemTemp.createTempSync('honu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = HonuSettings(dir)..activeUser = 'a';
    expect(settings.musicMode, isFalse);
    settings.musicMode = true;
    settings.activeUser = 'b';
    expect(settings.musicMode, isFalse);
    settings.activeUser = 'a';
    expect(settings.musicMode, isTrue);
    // Survives a restart (read back from the file).
    expect(HonuSettings(dir).musicMode, isTrue);
  });
}
