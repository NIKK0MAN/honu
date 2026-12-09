// Honu's own updates (PRD "Distribution, updates"): on launch Honu asks
// GitHub for the latest release. When it's newer than this build, it
// downloads this system's package quietly in the background, and Home shows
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
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'jellyfin/jellyfin_client.dart' show honuVersion;
import 'log.dart';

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
enum UpdateStatus { checking, upToDate, ready, failed, notInstalled }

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

bool _checked = false, _checking = false;

/// Looks for an update once per launch ([again]: when asked in Settings),
/// and downloads it when there is one. Quiet on any failure (offline, GitHub
/// down): Settings shows it, and it tries again next launch.
Future<void> checkForUpdate({bool again = false}) async {
  if ((_checked && !again) || _checking || updateReady.value != null) return;
  _checked = _checking = true;
  updateStatus.value = UpdateStatus.checking;
  var status = UpdateStatus.failed;
  final appImage = Platform.environment['APPIMAGE'];
  final name = assetFor(
    linux: Platform.isLinux,
    windows: Platform.isWindows,
    macos: Platform.isMacOS && _macApp.endsWith('.app'),
    appImage: appImage,
  );
  if (name == null) {
    _checking = false;
    updateStatus.value = UpdateStatus.notInstalled;
    return;
  }
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final testing = _followsTests && honuVersion.contains('-');
    final req = await http.getUrl(
      Uri.parse(testing ? '$_releases?per_page=10' : _latest),
    );
    req.headers.set('Accept', 'application/vnd.github+json');
    final res = await req.close();
    if (res.statusCode != 200) return;
    final body = jsonDecode(await res.transform(utf8.decoder).join());
    // Testing: the newest vX.Y.Z release of any kind (not the rolling dev).
    final release = testing
        ? (body as List).cast<Map>().firstWhere(
            (r) => '${r['tag_name']}'.startsWith(RegExp(r'v\d')),
          )
        : body as Map;
    final tag = release['tag_name'] as String;
    if (!isNewer(tag, honuVersion)) {
      status = UpdateStatus.upToDate;
      return;
    }
    final asset = (release['assets'] as List).cast<Map>().where(
      (a) => a['name'] == name,
    );
    if (asset.isEmpty) return;
    // Linux: next to the AppImage, so the swap is a rename on one disk.
    final file = appImage != null
        ? File('$appImage.new')
        : File('${Directory.systemTemp.path}/$name');
    log('[update] downloading $tag');
    final dl = await (await http.getUrl(
      Uri.parse(asset.first['browser_download_url'] as String),
    )).close();
    if (dl.statusCode != 200) return;
    await dl.pipe(file.openWrite());
    if (await file.length() != asset.first['size']) return;
    updateReady.value = ReadyUpdate(
      tag.replaceFirst('v', ''),
      (release['body'] as String? ?? '').trim(),
      file,
    );
    status = UpdateStatus.ready;
    log('[update] $tag ready');
  } on Object catch (e) {
    log('[update] check failed: $e');
  } finally {
    http.close();
    _checking = false;
    updateStatus.value = status;
  }
}

/// The release notes of [version] (this build's, for What's new), or null
/// when GitHub has none (a development build) or can't be reached.
Future<String?> releaseNotes(String version) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await http.getUrl(Uri.parse('$_releases/tags/v$version'));
    req.headers.set('Accept', 'application/vnd.github+json');
    final res = await req.close();
    if (res.statusCode != 200) return null;
    final release = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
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
