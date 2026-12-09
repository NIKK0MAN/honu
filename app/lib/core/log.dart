// Honu's log: stdout, plus ~/.cache/honu/honu.log so problems on the box
// (where Steam swallows stdout) can be read over SSH. Started fresh each
// launch, so it never grows without bound.
import 'dart:io';

IOSink? _file;

/// Opens the log file. Call once at start.
void openLog() {
  try {
    final dir = Directory('${Platform.environment['HOME']}/.cache/honu')
      ..createSync(recursive: true);
    _file = File('${dir.path}/honu.log').openWrite();
  } on Object {
    // No log file; stdout still works.
  }
}

void log(String line) {
  final stamped = '${DateTime.now().toIso8601String().substring(11, 23)} $line';
  stdout.writeln(stamped);
  _file?.writeln(stamped);
}
