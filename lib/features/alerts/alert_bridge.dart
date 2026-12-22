/// Lets an alert button, handled in a background isolate, tell the open
/// app that data changed. Nothing to do in the browser.
library;

export 'alert_bridge_stub.dart' if (dart.library.io) 'alert_bridge_io.dart';
