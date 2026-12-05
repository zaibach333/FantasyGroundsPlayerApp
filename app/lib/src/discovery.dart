/// Finding the host's companion: a UDP broadcast on devices; on the web,
/// the companion that served the page (browsers can't broadcast).
library;

export 'platform/found_server.dart';
export 'platform/discovery_io.dart' if (dart.library.js_interop) 'platform/discovery_web.dart';
