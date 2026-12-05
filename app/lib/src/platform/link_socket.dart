/// The WebSocket to the companion: dart:io on devices, the browser's own
/// WebSocket on the web.
library;

export 'link_socket_io.dart' if (dart.library.js_interop) 'link_socket_web.dart';
