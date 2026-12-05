import 'dart:async';
import 'dart:js_interop';

@JS('WebSocket')
extension type _WebSocket._(JSObject _) implements JSObject {
  external factory _WebSocket(String url);
  external void send(String data);
  external void close();
  external set onopen(JSFunction? f);
  external set onmessage(JSFunction? f);
  external set onclose(JSFunction? f);
  external set onerror(JSFunction? f);
}

extension type _MessageEvent._(JSObject _) implements JSObject {
  external JSAny? get data;
}

/// A text WebSocket to the companion, using the browser's WebSocket (no
/// plugin). The browser answers the companion's pings by itself.
class LinkSocket {
  LinkSocket._(this._ws);
  final _WebSocket _ws;

  static Future<LinkSocket> connect(String url, {required Duration timeout}) async {
    final ws = _WebSocket(url);
    final opened = Completer<LinkSocket>();
    void fail() {
      if (!opened.isCompleted) opened.completeError(StateError('Could not open $url'));
    }
    ws.onopen = ((JSAny? _) {
      if (!opened.isCompleted) opened.complete(LinkSocket._(ws));
    }).toJS;
    ws.onerror = ((JSAny? _) => fail()).toJS;
    ws.onclose = ((JSAny? _) => fail()).toJS;
    try {
      return await opened.future.timeout(timeout);
    } catch (_) {
      ws.onopen = null;
      ws.onerror = null;
      ws.onclose = null;
      ws.close();
      rethrow;
    }
  }

  /// [onDone] is called once, when the socket closes or fails.
  void listen(void Function(Object? data) onData, {required void Function() onDone}) {
    var done = false;
    void finish() {
      if (done) return;
      done = true;
      onDone();
    }
    _ws.onmessage = ((_MessageEvent e) {
      final d = e.data;
      if (d != null && d.typeofEquals('string')) onData((d as JSString).toDart);
    }).toJS;
    _ws.onclose = ((JSAny? _) => finish()).toJS;
    _ws.onerror = ((JSAny? _) => finish()).toJS;
  }

  void add(String text) => _ws.send(text);

  void close() {
    _ws.onmessage = null;
    _ws.onclose = null;
    _ws.onerror = null;
    _ws.close();
  }
}

/// A name for this device until the player types one.
String defaultDeviceName() => 'Browser';
