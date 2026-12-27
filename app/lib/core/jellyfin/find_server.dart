// The server at an address someone typed.
import '../session/profiles.dart' show isHomeAddress;
import 'jellyfin_client.dart';

/// Finds the server at [typed]. Without "http://" or "https://", both are
/// tried and the encrypted one wins. Throws [JellyfinException] when
/// neither answers.
Future<({Jellyfin jf, ServerInfo info})> findServer(
  String typed, {
  required String deviceId,
}) async {
  Future<({Jellyfin jf, ServerInfo info})> at(String address) async {
    final jf = Jellyfin(address, deviceId: deviceId);
    return (jf: jf, info: await jf.publicInfo());
  }

  final String plain;
  try {
    plain = normalizeServerAddress(typed).toString();
  } on FormatException catch (e) {
    throw JellyfinException(JellyfinError.unreachable, e.message);
  }
  if (typed.contains('://')) return at(plain);
  final secure = normalizeServerAddress('https://${typed.trim()}').toString();
  JellyfinException? refused;
  final both = [
    for (final url in [secure, plain])
      at(url).then<({Jellyfin jf, ServerInfo info})?>(
        (found) => found.info.id.isEmpty ? null : found,
        onError: (Object e) {
          if (e is JellyfinException && e.badCertificate) refused = e;
          return null;
        },
      ),
  ];
  return await both[0] ??
      await both[1] ??
      (throw refused ??
          JellyfinException(JellyfinError.unreachable, 'no server there'));
}

/// Whether what's sent to [url] could be read on its way: plain http to
/// somewhere that's neither the home network nor Tailscale (which encrypts).
bool isExposed(String url) {
  final uri = Uri.parse(url);
  final host = uri.host;
  if (uri.scheme != 'http' || isHomeAddress(url)) return false;
  if (!host.contains('.') && !host.contains(':')) return false; // "nas"
  if (RegExp(r'^(127\.|169\.254\.)').hasMatch(host)) return false;
  if (RegExp(r'^(::1$|f[cd]|fe80:)').hasMatch(host)) return false;
  if (host.endsWith('.ts.net') ||
      RegExp(r'\.(lan|home|home\.arpa|internal)$').hasMatch(host)) {
    return false;
  }
  final p = host.split('.').map(int.tryParse).toList();
  return !(p.length == 4 && p[0] == 100 && (p[1] ?? 0) >= 64 && p[1]! <= 127);
}

/// Said before a password goes to such a server.
const exposedWarning =
    'This connection isn’t encrypted. Others on the network could read your '
    'password.';

/// A certificate Honu refused: switching to http would give the key away.
const badCertificateText =
    'This server’s certificate can’t be trusted, so Honu didn’t connect. Ask '
    'the person who runs the server to renew it.';
