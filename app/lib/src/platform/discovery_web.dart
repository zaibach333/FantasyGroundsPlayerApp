import 'found_server.dart';

/// In a browser the app is served by the GM's companion (the web-hosting
/// build), so the game is wherever this page came from. Browsers can't send
/// the UDP broadcast the device apps use.
Future<List<FoundServer>> discoverServers({Duration timeout = const Duration(seconds: 2)}) async {
  final page = Uri.base;
  if ((page.scheme != 'http' && page.scheme != 'https') || page.host.isEmpty) return [];
  return [FoundServer("GM's computer", page.host, page.port)];
}
