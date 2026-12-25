// Finds Jellyfin servers on the local network. Jellyfin answers a UDP
// broadcast of "Who is JellyfinServer?" on port 7359 with its address,
// id and name.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// One reply to the discovery broadcast.
typedef DiscoveredServer = ({String address, String id, String name});

/// Parses a discovery reply; null if it isn't one.
DiscoveredServer? parseDiscoveryReply(String text) {
  try {
    final j = jsonDecode(text) as Map<String, dynamic>;
    final address = j['Address'] as String?;
    if (address == null) return null;
    return (
      address: address,
      id: j['Id'] as String? ?? '',
      name: j['Name'] as String? ?? 'Jellyfin',
    );
  } catch (_) {
    return null;
  }
}

/// Broadcasts and collects replies for [listenFor], one per server id.
Stream<DiscoveredServer> discoverServers({
  Duration listenFor = const Duration(seconds: 3),
}) async* {
  RawDatagramSocket socket;
  try {
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  } on SocketException {
    return; // no network: nothing to find
  }
  socket.broadcastEnabled = true;
  final seen = <String>{};
  final out = StreamController<DiscoveredServer>();
  final sub = socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    final dg = socket.receive();
    if (dg == null) return;
    final s = parseDiscoveryReply(utf8.decode(dg.data, allowMalformed: true));
    if (s != null && seen.add(s.id.isEmpty ? s.address : s.id)) out.add(s);
  });
  socket.send(
    utf8.encode('Who is JellyfinServer?'),
    InternetAddress('255.255.255.255'),
    7359,
  );
  Timer(listenFor, () {
    sub.cancel();
    socket.close();
    out.close();
  });
  yield* out.stream;
}
