/// Plays the OjasTrack tones in the browser preview, from web/tones. On the
/// phone, the engine plays them (local_alert_engine.dart).
library;

export 'tone_preview_stub.dart' if (dart.library.js_interop) 'tone_preview_web.dart';
