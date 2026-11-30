import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A companion found on the LAN.
class FoundServer {
  FoundServer(this.name, this.host, this.port);
  final String name;
  final String host;
  final int port;

  String get address => '$host:$port';
}

const discoveryPort = 47821;

/// Broadcasts "TABLELINK?" and collects answers. Plain UDP, no plugins, so
/// it works on old Android versions too. Some networks (guest Wi-Fi, client
/// isolation) block broadcasts; the user can then type the address instead.
Future<List<FoundServer>> discoverServers(
    {Duration timeout = const Duration(seconds: 2)}) async {
  final found = <String, FoundServer>{};
  RawDatagramSocket? socket;
  try {
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;
    final query = utf8.encode('TABLELINK?');
    final targets = <InternetAddress>{InternetAddress('255.255.255.255')};
    // Directed broadcasts for each local /24, for networks that drop the global one.
    try {
      for (final iface in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in iface.addresses) {
          final p = a.address.split('.');
          if (p.length == 4 && !a.isLoopback) {
            targets.add(InternetAddress('${p[0]}.${p[1]}.${p[2]}.255'));
          }
        }
      }
    } catch (_) {}
    final done = Completer<void>();
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = socket!.receive();
      if (dg == null) return;
      try {
        final msg = jsonDecode(utf8.decode(dg.data));
        if (msg is Map && msg['tablelink'] == 1) {
          final s = FoundServer('${msg['name'] ?? dg.address.address}',
              dg.address.address, (msg['port'] as num?)?.toInt() ?? 8765);
          found[s.address] = s;
        }
      } catch (_) {}
    });
    for (var i = 0; i < 3 && !done.isCompleted; i++) {
      for (final t in targets) {
        try {
          socket.send(query, t, discoveryPort);
        } catch (_) {}
      }
      await Future.delayed(timeout ~/ 3);
    }
  } catch (_) {
    // No network permission / no interface: return what we have.
  } finally {
    socket?.close();
  }
  return found.values.toList()..sort((a, b) => a.name.compareTo(b.name));
}
