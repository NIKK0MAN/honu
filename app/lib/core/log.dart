// Honu's log: stdout, plus ~/.cache/honu/honu.log so problems on the box
// (where Steam swallows stdout) can be read over SSH. Started fresh each
// launch, so it never grows without bound.
import 'dart:io';

import 'home_dir.dart';

// Written straight through (not buffered), so the last lines before a
// crash are kept: a crash on Windows left the log ending early.
RandomAccessFile? _file;

/// Opens the log file. Call once at start.
void openLog() {
  try {
    final dir = Directory('$homeDir/.cache/honu')..createSync(recursive: true);
    _file = File('${dir.path}/honu.log').openSync(mode: FileMode.write);
  } on Object {
    // No log file; stdout still works.
  }
}

void log(String line) {
  final stamped = '${DateTime.now().toIso8601String().substring(11, 23)} $line';
  stdout.writeln(stamped);
  try {
    _file?.writeStringSync('$stamped\n');
  } on Object {
    // A full disk: stdout still works.
  }
}
