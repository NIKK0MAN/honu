// Profiles on this device: who is signed in to which server.
// The profile list lives in ~/.config/honu/profiles.json. Access tokens live
// in the OS secure store on Windows and phones, and in a user-only file on
// Linux and macOS. Passwords are never stored.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../jellyfin/jellyfin_client.dart';
import '../files.dart';
import '../home_dir.dart';
import '../log.dart';

class Profile {
  Profile({
    required this.serverUrl,
    required this.serverName,
    required this.userId,
    required this.userName,
    this.serverId,
    this.imageTag,
    List<String>? addresses,
    String? key,
  }) : addresses = addresses ?? [serverUrl],
       key = key ?? '$serverUrl|$userId';

  /// The address it was first signed in on.
  final String serverUrl;
  final String serverName;
  final String userId;
  final String userName;

  /// The server's own id (the same at every address); null for profiles
  /// saved before it was kept.
  final String? serverId;

  /// The profile picture's version when last heard (null: none, or not yet
  /// asked), so Who's watching shows a changed picture.
  final String? imageTag;

  /// Every address the server was signed in on (home, Tailscale…), the
  /// preferred one first.
  final List<String> addresses;

  /// Where its token is kept (fixed once saved).
  final String key;

  Map<String, dynamic> toJson() => {
    'serverUrl': serverUrl,
    'serverName': serverName,
    'userId': userId,
    'userName': userName,
    'serverId': serverId,
    'imageTag': imageTag,
    'addresses': addresses,
    'key': key,
  };

  static Profile fromJson(Map<String, dynamic> j) => Profile(
    serverUrl: j['serverUrl'] as String,
    serverName: j['serverName'] as String,
    userId: j['userId'] as String,
    userName: j['userName'] as String,
    serverId: j['serverId'] as String?,
    imageTag: j['imageTag'] as String?,
    addresses: (j['addresses'] as List?)?.cast<String>(),
    key: j['key'] as String?,
  );

  /// Its picture on Who's watching, [width] pixels wide, from [at] (the
  /// address that answered, [ProfileStore.answered]) or the preferred one.
  /// Profile pictures are public on Jellyfin: no sign-in.
  String picture(int width, {String? at}) =>
      '${at ?? addresses.first}/Users/$userId/Images/Primary?maxWidth=$width&quality=80'
      '${imageTag == null ? '' : '&tag=$imageTag'}';

  /// Whether [url] is this profile's server ([id]: that server's own id).
  bool isServer(String url, {String? id}) =>
      (id != null && id == serverId) || addresses.contains(url);
}

/// A home-network address (preferred over remote ones, like Tailscale's,
/// when both answer): private IPv4 ranges and .local names.
bool isHomeAddress(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  if (host.endsWith('.local')) return true;
  final p = host.split('.').map(int.tryParse).toList();
  if (p.length != 4 || p.contains(null)) return false;
  final a = p[0]!, b = p[1]!;
  return a == 10 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31);
}

/// Where tokens are kept. The real one uses the OS secure store; tests use
/// an in-memory one.
abstract class TokenVault {
  Future<String?> read(String key);
  Future<void> write(String key, String token);
  Future<void> delete(String key);
}

/// OS secure store on Windows (Credential Manager) and phones, a user-only
/// file on Linux and macOS. SteamOS Gaming Mode has no unlocked keyring, and the Secret Service
/// plugin crashes the app natively (uncatchable) when KWallet can't prompt,
/// so Linux never calls it. A store that fails elsewhere means signing in
/// again: never a file others could read.
class SecureTokenVault implements TokenVault {
  SecureTokenVault(this._dir);

  final Directory _dir;
  final _secure = const FlutterSecureStorage();
  static const _timeout = Duration(seconds: 4);
  // Mac uses the file too: without a paid Apple signing identity the Keychain
  // treats every update as a new app, so it signed people out and asked for
  // their Mac password. The file is readable only by this user (chmod 600).
  static final _useFile = Platform.isLinux || Platform.isMacOS;

  File get _file => File('${_dir.path}/tokens.json');

  Future<T?> _inStore<T>(Future<T?> Function() op) async {
    try {
      return await op().timeout(_timeout);
    } catch (e) {
      log('[session] secure store unavailable: $e');
      return null;
    }
  }

  void _writeFile(Map<String, dynamic> map) {
    privateFolder(_dir);
    writeWhole(_file, jsonEncode(map), private: true);
  }

  @override
  Future<String?> read(String key) async => _useFile
      ? readJson(_file)[key] as String?
      : await _inStore(() => _secure.read(key: key));

  @override
  Future<void> write(String key, String token) async => _useFile
      ? _writeFile({...readJson(_file), key: token})
      : await _inStore(() => _secure.write(key: key, value: token));

  @override
  Future<void> delete(String key) async => _useFile
      ? _writeFile(readJson(_file)..remove(key))
      : await _inStore(() => _secure.delete(key: key));
}

/// The profile list plus this install's device id.
class ProfileStore {
  ProfileStore(this.dir, this.vault);

  /// Default location: ~/.config/honu with the OS secure store.
  factory ProfileStore.standard() {
    final dir = Directory('$homeDir/.config/honu');
    privateFolder(dir);
    return ProfileStore(dir, SecureTokenVault(dir));
  }

  final Directory dir;
  final TokenVault vault;

  File get _file => File('${dir.path}/profiles.json');

  Map<String, dynamic> _read() => readJson(_file);

  void _write(Map<String, dynamic> j) =>
      writeWhole(_file, const JsonEncoder.withIndent('  ').convert(j));

  /// Stable per-install id that Jellyfin uses to tell devices apart.
  String get deviceId {
    final j = _read();
    final existing = j['deviceId'] as String?;
    if (existing != null) return existing;
    final r = Random.secure();
    final id = List.generate(
      16,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    _write(j..['deviceId'] = id);
    return id;
  }

  /// Each with every address its server is known at here: one person signed
  /// in only at home opens away from home where another's address answers.
  List<Profile> get profiles {
    final all = [
      for (final p in (_read()['profiles'] as List? ?? const []))
        Profile.fromJson(p as Map<String, dynamic>),
    ];
    return [
      for (final p in all)
        Profile.fromJson({
          ...p.toJson(),
          'addresses': <String>{
            ...p.addresses,
            if (p.serverId case final id? when id.isNotEmpty)
              for (final q in all)
                if (q.serverId == id) ...q.addresses,
          }.toList(),
        }),
    ];
  }

  /// Saves a signed-in client as a profile. The same user on the same
  /// server ([serverId], at this or another address) is one profile: this
  /// address joins its list (home ones first) and its token is renewed.
  Future<Profile> save(
    Jellyfin jf, {
    required String serverName,
    String? serverId,
  }) async {
    final same = profiles
        .where(
          (p) => p.userId == jf.userId && p.isServer(jf.baseUrl, id: serverId),
        )
        .firstOrNull;
    final addresses = [
      ...?same?.addresses,
      if (!(same?.addresses.contains(jf.baseUrl) ?? false)) jf.baseUrl,
    ];
    final profile = Profile(
      serverUrl: same?.serverUrl ?? jf.baseUrl,
      serverName: serverName,
      userId: jf.userId!,
      userName: jf.userName ?? 'You',
      serverId: serverId ?? same?.serverId,
      imageTag: same?.imageTag,
      addresses: [
        ...addresses.where(isHomeAddress),
        ...addresses.where((a) => !isHomeAddress(a)),
      ],
      key: same?.key,
    );
    await vault.write(profile.key, jf.token!);
    _remember(profile);
    final j = _read();
    final list = [
      for (final p in profiles)
        if (p.key != profile.key) p.toJson(),
      profile.toJson(),
    ];
    _write(j..['profiles'] = list);
    final saved = profiles.firstWhere((p) => p.key == profile.key);
    jf
      ..serverId = saved.serverId
      ..addresses = saved.addresses;
    return saved;
  }

  /// Takes the name and picture [jf]'s user has on the server now (renamed
  /// in Jellyfin's dashboard, a new picture) into their saved profile.
  /// Quietly does nothing when the server doesn't answer.
  Future<void> refresh(Jellyfin jf) async {
    final Map<String, dynamic> me;
    try {
      me = await jf.me();
    } on Object {
      return;
    }
    final j = _read();
    _write(
      j
        ..['profiles'] = [
          for (final p in profiles)
            p.userId == jf.userId && p.isServer(jf.baseUrl)
                ? (p.toJson()
                    ..['userName'] = me['Name'] as String? ?? p.userName
                    ..['imageTag'] = me['PrimaryImageTag'])
                : p.toJson(),
        ],
    );
  }

  /// Refreshes every profile that can be opened ([refresh]), all at once.
  /// [onEach]: one is done (the rest may wait on a server that's off).
  Future<void> refreshAll({void Function()? onEach}) => Future.wait([
    for (final p in profiles)
      open(p)
          .then((jf) => jf == null ? null : refresh(jf), onError: (_) {})
          .whenComplete(() => onEach?.call()),
  ]);

  /// A client for [profile], or null when its token is gone (sign in again).
  /// With several addresses, the first that answers ([at] picks one).
  Future<Jellyfin?> open(Profile profile, {String? at}) async {
    final token = await vault.read(profile.key);
    if (token == null) return null;
    final url = at ?? await firstReachable(profile) ?? profile.addresses.first;
    return Jellyfin(
        url,
        deviceId: deviceId,
        token: token,
        userId: profile.userId,
      )
      ..userName = profile.userName
      ..addresses = profile.addresses
      ..serverId = profile.serverId;
  }

  /// The address that answered first for each profile ([Profile.key]):
  /// away from home, the home address doesn't answer and its picture
  /// wouldn't load.
  final answered = <String, String>{};

  /// Whether [url] answers now as [profile]'s server.
  Future<bool> _answers(Profile profile, String url) =>
      Jellyfin(url, deviceId: deviceId)
          .publicInfo()
          .timeout(const Duration(seconds: 3))
          .then<bool>(
            (info) => profile.serverId == null || info.id == profile.serverId,
            onError: (Object _) => false,
          );

  /// [profile]'s first address to answer (home's, at home), without
  /// waiting for the others to time out (home's, away). Null: none did.
  Future<String?> firstReachable(Profile profile) {
    if (profile.addresses.length < 2) {
      return Future.value(profile.addresses.firstOrNull);
    }
    final found = Completer<String?>();
    var left = profile.addresses.length;
    for (final url in profile.addresses) {
      _answers(profile, url).then((ok) {
        if (ok && !found.isCompleted) {
          answered[profile.key] = url;
          found.complete(url);
        }
        if (--left == 0 && !found.isCompleted) found.complete(null);
      });
    }
    return found.future;
  }

  /// [profile]'s addresses that answer now, as its server, in its order.
  /// One address is taken as is (nothing to choose between).
  Future<List<String>> reachable(Profile profile) async {
    if (profile.addresses.length < 2) return profile.addresses;
    final answers = await Future.wait([
      for (final url in profile.addresses) _answers(profile, url),
    ]);
    return [
      for (final (i, url) in profile.addresses.indexed)
        if (answers[i]) url,
    ];
  }

  /// Makes [url] [profile]'s preferred address (Settings' server picker).
  void prefer(Profile profile, String url) {
    final j = _read();
    _write(
      j
        ..['profiles'] = [
          for (final p in profiles)
            p.key == profile.key
                ? (Profile.fromJson(p.toJson()).toJson()
                    ..['addresses'] = [
                      url,
                      ...p.addresses.where((a) => a != url),
                    ])
                : p.toJson(),
        ],
    );
  }

  /// The last few searches of [userId], newest first (Search's "Recent").
  List<String> recentSearches(String userId) => [
    ...?((_read()['recentSearches'] as Map?)?[userId] as List?)?.cast<String>(),
  ];

  void addRecentSearch(String userId, String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    final j = _read();
    final all = Map<String, dynamic>.from(j['recentSearches'] as Map? ?? {});
    all[userId] = [
      q,
      for (final r in recentSearches(userId))
        if (r != q) r,
    ].take(5).toList();
    _write(j..['recentSearches'] = all);
  }

  /// Servers signed in to on this device (even after their profiles are
  /// removed), so the server page lists them without typing: their id,
  /// name and addresses.
  List<({String? id, String name, List<String> addresses})> get servers => [
    for (final s in (_read()['servers'] as List? ?? const []).cast<Map>())
      (
        id: s['id'] as String?,
        name: s['name'] as String? ?? '',
        addresses: (s['addresses'] as List? ?? const []).cast<String>(),
      ),
    // Profiles saved before servers were remembered.
    for (final p in profiles)
      (id: p.serverId, name: p.serverName, addresses: p.addresses),
  ];

  void _remember(Profile p) {
    final j = _read();
    final list = [
      for (final s in (j['servers'] as List? ?? const []).cast<Map>())
        if (!((p.serverId != null && s['id'] == p.serverId) ||
            (s['addresses'] as List? ?? const []).any(p.addresses.contains)))
          s,
    ];
    final old = (j['servers'] as List? ?? const []).cast<Map>().where(
      (s) =>
          (p.serverId != null && s['id'] == p.serverId) ||
          (s['addresses'] as List? ?? const []).any(p.addresses.contains),
    );
    final addresses = {
      ...p.addresses,
      for (final s in old) ...(s['addresses'] as List).cast<String>(),
    };
    list.add({
      'id': p.serverId,
      'name': p.serverName,
      'addresses': addresses.toList(),
    });
    _write(j..['servers'] = list);
  }

  /// Signs [profile] out on this device: its token goes, the profile stays
  /// (picking it asks for the password again).
  Future<void> signOut(Profile profile) => vault.delete(profile.key);

  /// Takes [profile] off this device (its server stays remembered).
  Future<void> remove(Profile profile) async {
    await vault.delete(profile.key);
    final j = _read();
    _write(
      j
        ..['profiles'] = [
          for (final p in profiles)
            if (p.key != profile.key) p.toJson(),
        ],
    );
  }
}
