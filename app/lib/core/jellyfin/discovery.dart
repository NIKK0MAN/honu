// Finds Jellyfin servers on the local network. Jellyfin answers a UDP
// broadcast of "Who is JellyfinServer?" on port 7359 with its address,
// id and name.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../session/profiles.dart';
import 'jellyfin_client.dart' show normalizeServerAddress;

/// One reply to the discovery broadcast.
typedef DiscoveredServer = ({String address, String id, String name});

/// Parses a discovery reply; null if it isn't one.
DiscoveredServer? parseDiscoveryReply(String text) {
  try {
    final j = jsonDecode(text) as Map<String, dynamic>;
    final address = j['Address'] as String?;
    if (address == null) return null;
    normalizeServerAddress(address); // throws: not an address
    return (
      address: address,
      id: j['Id'] as String? ?? '',
      name: j['Name'] as String? ?? 'Jellyfin',
    );
  } catch (_) {
    return null;
  }
}

/// The everyone-on-this-network address for each home one in [addresses].
/// shortcut: takes the first three numbers as the network, as home routers
/// do; ask the system for the real size if a bigger network needs it.
Set<String> homeBroadcasts(Iterable<String> addresses) => {
  for (final a in addresses)
    if (isHomeAddress('http://$a')) '${a.substring(0, a.lastIndexOf('.'))}.255',
};

/// Sends [text] to everyone on the local network. With a VPN on, a Mac
/// refuses the usual address: then to each home network by its own.
Future<void> broadcast(RawDatagramSocket socket, String text, int port) async {
  const everyone = '255.255.255.255';
  final to = await _allowed(everyone)
      ? [everyone]
      : homeBroadcasts([
          for (final n in await NetworkInterface.list(
            type: InternetAddressType.IPv4,
          ))
            for (final a in n.addresses) a.address,
        ]);
  for (final address in to) {
    if (address == everyone || await _allowed(address)) {
      socket.send(utf8.encode(text), InternetAddress(address), port);
    }
  }
}

/// Whether the system lets us send to [address]. Asked on a socket of its
/// own (a byte to the "discard" port): a refused send closes the socket.
Future<bool> _allowed(String address) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  socket.broadcastEnabled = true;
  socket.listen((_) {}, onError: (Object _) {});
  final sent = socket.send([0], InternetAddress(address), 9);
  await Future<void>.delayed(Duration.zero); // the refusal comes just after
  socket.close();
  return sent > 0;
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
  final from = <String, int>{};
  final out = StreamController<DiscoveredServer>();
  final sub = socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    final dg = socket.receive();
    if (dg == null) return;
    final s = parseDiscoveryReply(utf8.decode(dg.data, allowMalformed: true));
    // Anyone on the network can answer, as often as they like: a few each, so
    // one machine can't fill the list.
    if (s == null || seen.length >= 200) return;
    final sender = dg.address.address;
    if ((from[sender] = (from[sender] ?? 0) + 1) > 5) return;
    if (seen.add(s.id.isEmpty ? s.address : s.id)) out.add(s);
  });
  try {
    await broadcast(socket, 'Who is JellyfinServer?', 7359);
  } on SocketException {
    // This network won't: whoever answered already still counts.
  }
  Timer(listenFor, () {
    sub.cancel();
    socket.close();
    out.close();
  });
  yield* out.stream;
}
