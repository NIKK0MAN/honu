import 'dart:io';

/// The user's home folder. Windows has no HOME (it has USERPROFILE): there
/// the log and sign-in ended up in a folder called "null". Phones have no
/// HOME either, and only their app folder can be written to: its temp
/// folder sits inside it (iOS keeps an app's own files in its Library).
final String homeDir = Platform.isIOS
    ? '${Directory.systemTemp.parent.path}/Library'
    : Platform.isAndroid
    ? Directory.systemTemp.parent.path
    : Platform.environment['HOME'] ??
          Platform.environment['USERPROFILE'] ??
          '.';
