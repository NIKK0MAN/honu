import 'dart:io';

/// The user's home folder. Windows has no HOME (it has USERPROFILE): there
/// the log and sign-in ended up in a folder called "null".
final String homeDir =
    Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.';
