// How Honu names and writes its files.
import 'dart:convert';
import 'dart:io';

/// A server's [id] as a file name. An id is the server's word: one like
/// "../../.zshrc" would save outside Honu's folder, so anything but
/// letters, digits, - and _ is refused.
String fileName(String id) {
  if (!isFileName(id)) throw FileSystemException('Not a file name', id);
  return id;
}

bool isFileName(String id) => RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id);

/// Makes [dir] one only this user can open (Linux and Mac; elsewhere the
/// home folder already is).
void privateFolder(Directory dir) {
  dir.createSync(recursive: true);
  _mode('700', dir.path);
}

/// The JSON object in [file]; empty when there's none or it's damaged.
Map<String, dynamic> readJson(File file) {
  try {
    if (file.existsSync()) {
      return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    }
  } on Object catch (e) {
    stdout.writeln('[files] ${file.path} is damaged, starting empty: $e');
  }
  return {};
}

/// Writes all of [text] or nothing: cut off halfway (power gone, app
/// closed), the old file is still whole. [private]: only this user can
/// read it, from before anything is in it.
void writeWhole(File file, String text, {bool private = false}) {
  file.parent.createSync(recursive: true);
  final next = File('${file.path}.new');
  if (private) {
    next.writeAsStringSync('');
    _mode('600', next.path);
  }
  next.writeAsStringSync(text, flush: true);
  next.renameSync(file.path);
}

void _mode(String mode, String path) {
  if (Platform.isLinux || Platform.isMacOS) {
    Process.runSync('chmod', [mode, path]);
  }
}

/// A server that sends more than it could need to.
class TooMuch extends HttpException {
  const TooMuch(super.message);
}

/// More than any film: what a download may take of the disk.
const mostToSave = 128 << 30;

/// [from], given up on past [most] bytes: a server can send without end.
Stream<List<int>> atMost(Stream<List<int>> from, int most) {
  var left = most;
  return from.map((part) {
    if ((left -= part.length) < 0) throw TooMuch('over $most bytes');
    return part;
  });
}
