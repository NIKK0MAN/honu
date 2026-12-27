// Honu's own updates: on launch and then daily
// Honu asks GitHub for the latest release. When it's newer than this build and
// signed by its maker (tools/release.sh), it downloads this system's package quietly in the background, and Home shows
// the "Update ready, restart to apply" pod. Nothing happens until Restart is
// pressed, so an update never interrupts anything.
//
// Applying it, by system:
// - Linux (AppImage): the new file replaces the old one; Honu exits with
//   [restartCode] and the AppImage's launcher starts the new one, so it stays
//   the same Steam game.
// - Windows: the installer runs silently (it closes nothing else, as Honu has
//   already quit) and starts Honu again.
// - macOS: a small script waits for Honu to quit, copies the new Honu.app
//   from the DMG over this one, and opens it.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'jellyfin/jellyfin_client.dart' show honuVersion;
import 'files.dart' show atMost;
import 'log.dart';
import 'update_key.dart';

/// The App Store's build (tools/store.sh): the store updates it, and Apple
/// allows no downloaded programs, so no updater and no yt-dlp.
const storeBuild = bool.fromEnvironment('HONU_STORE');

/// The release friends get: GitHub's latest, which is never a test build
/// (those are pre-releases). A test build (0.5.0-test.2) follows the newest
/// release of any kind instead, so test releases update each other. Trying the updater, a build can follow a
/// pre-release instead: --dart-define=HONU_RELEASE_URL=
/// https://api.github.com/repos/NIKK0MAN/honu/releases/tags/v0.5.0-test.1
const _releases = 'https://api.github.com/repos/NIKK0MAN/honu/releases';
const _latest = String.fromEnvironment(
  'HONU_RELEASE_URL',
  defaultValue: '$_releases/latest',
);

const _followsTests = !bool.hasEnvironment('HONU_RELEASE_URL');

/// Honu exits with this to ask the AppImage's launcher to start it again.
const restartCode = 75;

/// A newer version, downloaded and ready to apply.
class ReadyUpdate {
  const ReadyUpdate(this.version, this.notes, this.file);
  final String version;

  /// The release notes, written for friends in plain words.
  final String notes;
  final File file;
}

/// Set once an update is downloaded; Home shows its pod.
final updateReady = ValueNotifier<ReadyUpdate?>(null);

/// Where the last check got to (Settings › About › Updates).
enum UpdateStatus {
  checking,
  upToDate,
  ready,
  failed,
  notInstalled,

  /// macOS: run from the DMG or Downloads, where it can't be replaced.
  wrongPlace,
}

final updateStatus = ValueNotifier(UpdateStatus.checking);

/// Whether [latest] (a tag like v0.6.0) is newer than [current] (this build,
/// e.g. 0.5.0 or 0.5.0-test.1). A test build is older than the release of
/// the same number, and test.3 is newer than test.2. Development builds
/// ("dev") never update.
bool isNewer(String latest, String current) {
  List<int>? parts(String v) {
    final m = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)').firstMatch(v);
    return m == null ? null : [for (var i = 1; i <= 3; i++) int.parse(m[i]!)];
  }

  final a = parts(latest), b = parts(current);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  int? test(String v) => v.contains('-')
      ? int.tryParse(RegExp(r'(\d+)$').firstMatch(v)?[1] ?? '') ?? 0
      : null;
  final t = test(latest), c = test(current);
  if (c == null) return false; // a release: the same number isn't newer
  return t == null || t > c;
}

/// The release file for this system, or null when this copy of Honu can't
/// update itself (run from a build folder rather than installed).
String? assetFor({
  required bool linux,
  required bool windows,
  required bool macos,
  String? appImage,
}) {
  if (linux) return appImage == null ? null : 'Honu-x86_64.AppImage';
  if (windows) return 'Honu-Windows-Setup.exe';
  if (macos) return 'Honu.dmg';
  return null;
}

/// The Honu.app this is running from (macOS).
String get _macApp =>
    File(Platform.resolvedExecutable).parent.parent.parent.path;

/// Whether [text] was signed with the other half of [modulus] (RSA, SHA-256,
/// as `openssl dgst -sha256 -sign` does; the exponent is 65537).
bool signedWith(String modulus, List<int> text, List<int> signature) {
  final n = BigInt.tryParse(modulus, radix: 16);
  if (n == null || n.bitLength < 2048) return false; // no real key
  final size = (n.bitLength + 7) ~/ 8;
  if (signature.length != size) return false;
  String hex(Iterable<int> bytes) =>
      [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();
  final opened = BigInt.parse(
    hex(signature),
    radix: 16,
  ).modPow(BigInt.from(65537), n).toRadixString(16).padLeft(size * 2, '0');
  // The whole of it must be exactly this (PKCS #1 v1.5), not only the end.
  final end = '003031300d060960864801650304020105000420${sha256.convert(text)}';
  return opened == '0001${'f' * (size * 2 - 4 - end.length)}$end';
}

/// Asks [from] (one release, or a list to follow tests) for one newer than
/// [current], and downloads its [name] to [to]. Ready only when the file is
/// the very one named in the release's list, and that list was signed with
/// [key] for this version.
Future<(UpdateStatus, ReadyUpdate?)> findUpdate({
  required Uri from,
  required String current,
  required String name,
  required File to,
  String key = updateKey,
}) async {
  const failed = (UpdateStatus.failed, null);
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  Future<HttpClientResponse?> get(Uri url) async {
    final req = await http.getUrl(url);
    if (url == from) req.headers.set('Accept', 'application/vnd.github+json');
    final res = await req.close().timeout(_wait);
    return res.statusCode == 200 ? res : null;
  }

  try {
    final res = await get(from);
    if (res == null) return failed;
    final body = jsonDecode(await utf8.decodeStream(res.timeout(_wait)));
    // Testing: the newest vX.Y.Z release of any kind (not the rolling dev).
    final release = body is List
        ? body.cast<Map>().firstWhere(
            (r) => '${r['tag_name']}'.startsWith(RegExp(r'v\d')),
          )
        : body as Map;
    final tag = release['tag_name'] as String;
    if (!isNewer(tag, current)) return (UpdateStatus.upToDate, null);
    final version = tag.replaceFirst('v', '');
    final assets = {
      for (final a in (release['assets'] as List).cast<Map>())
        a['name']: Uri.parse(a['browser_download_url'] as String),
    };
    Future<List<int>?> small(String asset) async {
      final url = assets[asset];
      final res = url == null ? null : await get(url);
      if (res == null) return null;
      return [await for (final p in atMost(res.timeout(_wait), 1 << 20)) ...p];
    }

    final list = await small('SHA256SUMS');
    final signature = await small('SHA256SUMS.sig');
    if (list == null ||
        signature == null ||
        !signedWith(key, list, signature)) {
      log('[update] $tag has no good signature: left alone');
      return failed;
    }
    final lines = utf8.decode(list).split('\n');
    final sum = lines
        .where((l) => l.endsWith('  $name'))
        .firstOrNull
        ?.split(' ')
        .first;
    if (lines.first != 'Honu $version' || sum == null) {
      log('[update] $tag is signed as something else: left alone');
      return failed;
    }
    log('[update] downloading $tag');
    final dl = await get(assets[name]!);
    if (dl == null) return failed;
    await dl.timeout(_wait).pipe(to.openWrite());
    if ('${await sha256.bind(to.openRead()).first}' != sum) {
      log("[update] $tag isn't the file that was signed: thrown away");
      await to.delete();
      return failed;
    }
    log('[update] $tag ready');
    return (
      UpdateStatus.ready,
      ReadyUpdate(version, (release['body'] as String? ?? '').trim(), to),
    );
  } on Object catch (e) {
    log('[update] check failed: $e');
    return failed;
  } finally {
    http.close(force: true);
  }
}

/// Whether [app] can be swapped for a new one: not run from inside the DMG
/// or from the hidden copy macOS makes of a freshly downloaded app, and in a
/// folder this person may change.
bool canReplace(String app) {
  if (app.startsWith('/Volumes/') || app.contains('/AppTranslocation/')) {
    return false;
  }
  try {
    File(app).parent.createTempSync('.honu').deleteSync();
    return true;
  } on FileSystemException {
    return false;
  }
}

DateTime? _checked;
bool _checking = false;

/// Looks for an update at most once a day ([again]: when asked in Settings),
/// and downloads it when there is one. Quiet on any failure (offline, GitHub
/// down): Settings shows it, and the next call tries again.
Future<void> checkForUpdate({bool again = false}) async {
  if (storeBuild) return;
  final last = _checked;
  final lately =
      last != null && DateTime.now().difference(last) < const Duration(days: 1);
  if ((lately && !again) || _checking || updateReady.value != null) return;
  final appImage = Platform.environment['APPIMAGE'];
  final name = assetFor(
    linux: Platform.isLinux,
    windows: Platform.isWindows,
    macos: Platform.isMacOS && _macApp.endsWith('.app'),
    appImage: appImage,
  );
  if (name == null) {
    updateStatus.value = UpdateStatus.notInstalled;
    return;
  }
  if (Platform.isMacOS && !canReplace(_macApp)) {
    log("[update] can't replace $_macApp");
    updateStatus.value = UpdateStatus.wrongPlace;
    return;
  }
  _checking = true;
  updateStatus.value = UpdateStatus.checking;
  final testing = _followsTests && honuVersion.contains('-');
  final (status, update) = await findUpdate(
    from: Uri.parse(testing ? '$_releases?per_page=10' : _latest),
    current: honuVersion,
    name: name,
    // Linux: next to the AppImage, so the swap is a rename on one disk.
    to: appImage != null
        ? File('$appImage.new')
        : File('${Directory.systemTemp.path}/$name'),
  );
  if (status != UpdateStatus.failed) _checked = DateTime.now();
  _checking = false;
  updateReady.value = update;
  updateStatus.value = status;
}

/// Checks now, then keeps an eye on it: a TV box that only ever sleeps would
/// otherwise never hear of an update.
Future<void> keepUpToDate() async {
  if (storeBuild) return;
  await checkForUpdate();
  if (updateStatus.value == UpdateStatus.notInstalled) return; // and phones
  Timer.periodic(const Duration(hours: 1), (_) => checkForUpdate());
}

/// How long GitHub may say nothing before Honu gives up.
const _wait = Duration(seconds: 30);

/// The release notes of [version] (this build's, for What's new), or null
/// when GitHub has none (a development build) or can't be reached.
Future<String?> releaseNotes(String version) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await http.getUrl(Uri.parse('$_releases/tags/v$version'));
    req.headers.set('Accept', 'application/vnd.github+json');
    final res = await req.close().timeout(_wait);
    if (res.statusCode != 200) return null;
    final release =
        jsonDecode(await utf8.decodeStream(res.timeout(_wait))) as Map;
    final notes = (release['body'] as String? ?? '').trim();
    return notes.isEmpty ? null : notes;
  } on Object {
    return null;
  } finally {
    http.close();
  }
}

/// Applies the downloaded update and starts the new Honu.
Future<void> restartToUpdate() async {
  if (storeBuild) return;
  final update = updateReady.value;
  if (update == null) return;
  final file = update.file.path;
  log('[update] restarting into ${update.version}');
  if (Platform.isLinux) {
    final appImage = Platform.environment['APPIMAGE']!;
    await Process.run('chmod', ['+x', file]);
    await File(file).rename(appImage);
    exit(restartCode);
  }
  if (Platform.isWindows) {
    await Process.start(file, [
      '/VERYSILENT',
      '/SUPPRESSMSGBOXES',
      '/NORESTART',
    ], mode: ProcessStartMode.detached);
    exit(0);
  }
  if (Platform.isMacOS) {
    // Run after Honu quits: swap the app, then open the new one.
    final script =
        'while kill -0 $pid 2>/dev/null; do sleep 0.2; done; '
        r'M=$(mktemp -d) && hdiutil attach -nobrowse -quiet -mountpoint "$M" "$1" && '
        // Copied beside it first, so a failed copy leaves the old one working.
        r'ditto "$M/Honu.app" "$2.new" && rm -rf "$2" && mv "$2.new" "$2"; '
        r'hdiutil detach -quiet "$M"; rm -f "$1"; open "$2"';
    await Process.start('/bin/sh', [
      '-c',
      script,
      'honu-update',
      file,
      _macApp,
    ], mode: ProcessStartMode.detached);
    exit(0);
  }
}
