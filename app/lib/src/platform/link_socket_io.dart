import 'dart:async';
import 'dart:io';

/// A text WebSocket to the companion.
class LinkSocket {
  LinkSocket._(this._ws);
  final WebSocket _ws;

  static Future<LinkSocket> connect(String url, {required Duration timeout}) async {
    final ws = await WebSocket.connect(url).timeout(timeout);
    ws.pingInterval = const Duration(seconds: 15);
    return LinkSocket._(ws);
  }

  /// [onDone] is called once, when the socket closes or fails.
  void listen(void Function(Object? data) onData, {required void Function() onDone}) {
    _ws.listen(onData, onDone: onDone, onError: (_) => onDone(), cancelOnError: true);
  }

  void add(String text) => _ws.add(text);

  void close() => _ws.close();
}

/// A name for this device until the player types one.
String defaultDeviceName() => Platform.isAndroid ? 'Tablet' : Platform.localHostname;
