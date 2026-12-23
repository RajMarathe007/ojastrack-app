import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Hides the app’s screen in Recent apps (a blank card there) and blocks
/// screenshots, with Android’s FLAG_SECURE on the app’s window
/// (SecureChannel.kt). Elsewhere it does nothing.
class SecureWindow {
  const SecureWindow();

  static const channel = MethodChannel('com.ojastrack.app/secure');

  /// Turns the window’s privacy on or off.
  Future<void> setSecure(bool on) async {
    if (kIsWeb) return;
    try {
      await channel.invokeMethod<void>('setSecure', {'on': on});
    } on MissingPluginException {
      // Not the Android app (tests, other platforms): nothing to hide.
    } on PlatformException catch (e) {
      debugPrint('Could not change screen privacy: $e');
    }
  }
}
