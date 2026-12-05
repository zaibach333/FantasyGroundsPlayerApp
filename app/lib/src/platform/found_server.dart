/// A companion found on the LAN.
class FoundServer {
  FoundServer(this.name, this.host, this.port);
  final String name;
  final String host;
  final int port;

  String get address => '$host:$port';
}
